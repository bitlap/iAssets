part of 'research_models.dart';

/// Source analysis is context, never a new primary source. Renumber the
/// original citations once so the final report still opens the original URLs.
class ReportSynthesis {
  ReportSynthesis(
    List<ResearchReport> reports, {
    List<Json> feedback = const [],
    List<ResearchNote> notes = const [],
  }) : sourceReportKeys = List.unmodifiable(reports.map((r) => r.key)),
       feedback = List.unmodifiable(feedback),
       notes = List.unmodifiable(notes) {
    if (reports.isEmpty ||
        reports.map((r) => r.sourceId).toSet().length != reports.length) {
      throw const FormatException('Distinct source reports required');
    }
    for (final report in reports) {
      if (report.sourceId == null ||
          report.claims.isEmpty ||
          report.review != null) {
        throw const FormatException('Missing source analysis');
      }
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
      _sources.add(ids.keys.toSet());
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
  // Local provenance only. Never include database keys in model inputs.
  final List<int> sourceReportKeys;
  final List<Json> feedback;
  final List<ResearchNote> notes;
  final events = <PublicEvidence>[];
  final inputs = <Json>[];
  final _sources = <Set<String>>[];

  bool coversAll(List<ResearchClaim> claims) {
    final ids = claims.expand((c) => c.evidenceIds).toSet();
    return _sources.every((group) => group.any(ids.contains));
  }
}
