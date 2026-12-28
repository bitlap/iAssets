part of 'research_models.dart';

typedef _Findings = ({List<PublicEvidence> events, List<ResearchClaim> claims});

/// Source analysis is context, never a new primary source. Renumber the
/// original citations once so the final report still opens the original URLs.
class ReportSynthesis {
  ReportSynthesis(
    List<ResearchReport> reports, {
    List<Json> feedback = const [],
    List<ResearchNote> notes = const [],
  }) : this._(_sources(reports), reports.map((r) => r.key), feedback, notes);

  static List<_Findings> _sources(List<ResearchReport> reports) {
    if (reports.isEmpty ||
        reports.map((r) => r.sourceId).toSet().length != reports.length) {
      throw const FormatException('Distinct source reports required');
    }
    if (reports.any(
      (r) => r.sourceId == null || r.review != null || r.claims.isEmpty,
    )) {
      throw const FormatException('Missing source analysis');
    }
    return [for (final r in reports) (events: r.events, claims: r.claims)];
  }

  ReportSynthesis._(
    List<_Findings> parts,
    Iterable<int> keys,
    List<Json> feedback,
    List<ResearchNote> notes, {
    this.intermediate = false,
  }) : sourceReportKeys = List.unmodifiable(keys),
       feedback = List.unmodifiable(feedback),
       notes = List.unmodifiable(notes) {
    for (final report in parts) {
      final ids = <String, int>{};
      for (final e in report.events) {
        if (report.claims.any((c) => c.evidenceIds.contains(e.id))) {
          events.add(e);
          ids[e.id] = events.length;
        }
      }
      if (ids.isEmpty ||
          report.claims.any(
            (c) =>
                c.evidenceIds.isEmpty ||
                !ids.keys.toSet().containsAll(c.evidenceIds),
          )) {
        throw const FormatException('Missing primary evidence');
      }
      inputs.add({
        'report': inputs.length + 1,
        'findings': [
          for (final c in report.claims)
            {
              'text': c.text,
              'ids': [for (final id in c.evidenceIds) ids[id]],
            },
        ],
      });
    }
  }
  final bool intermediate;

  // Use fixed groups so a changed finding does not shift unrelated batches.
  // Bisect oversized groups independently. Always merge at least two inputs
  // to guarantee progress even if a provider returns unusually long prose.
  static List<List<_Findings>> _groups(List<_Findings> parts) {
    final groups = <List<_Findings>>[];
    void split(List<_Findings> chunk) {
      if (chunk.length > 2 &&
          jsonEncode(
                ReportSynthesis._(chunk, const [], const [], const []).inputs,
              ).length >
              ResearchLimits.synthesisCharacters) {
        final mid = chunk.length ~/ 2;
        split(chunk.sublist(0, mid));
        split(chunk.sublist(mid));
      } else {
        groups.add(chunk);
      }
    }

    for (var i = 0; i < parts.length; i += ResearchLimits.synthesisBatch) {
      split(
        parts.sublist(
          i,
          (i + ResearchLimits.synthesisBatch).clamp(0, parts.length),
        ),
      );
    }
    return groups;
  }

  static Future<ReportSynthesis?> reduce(
    List<ResearchReport> reports, {
    required Future<List<ResearchClaim>?> Function(
      ReportSynthesis batch,
      int level,
      int index,
      int total,
    )
    summarize,
    List<Json> feedback = const [],
    List<ResearchNote> notes = const [],
  }) async {
    var parts = _sources(reports);
    for (var level = 1; ; level++) {
      final groups = _groups(parts);
      if (groups.length == 1) {
        return ReportSynthesis._(
          parts,
          reports.map((r) => r.key),
          feedback,
          notes,
        );
      }
      final next = <_Findings>[];
      final total = groups.where((g) => g.length > 1).length;
      var index = 0;
      for (final group in groups) {
        if (group.length == 1) {
          next.add(group.single);
          continue;
        }
        final batch = ReportSynthesis._(
          group,
          const [],
          const [],
          const [],
          intermediate: true,
        );
        final claims = await summarize(batch, level, ++index, total);
        if (claims == null) return null;
        if (claims.isEmpty) throw const ResearchFailure('aiReportEmpty');
        next.add((events: batch.events, claims: claims));
      }
      parts = next;
    }
  }

  // Local provenance only. Never include database keys in model inputs.
  final List<int> sourceReportKeys;
  final List<Json> feedback;
  final List<ResearchNote> notes;
  final events = <PublicEvidence>[];
  final inputs = <Json>[];
}
