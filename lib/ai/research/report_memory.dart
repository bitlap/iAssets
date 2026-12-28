part of 'research_journal.dart';

/// Only the originating report determines scope. Reports that later used a note
/// must not propagate it into unrelated sources or topics.
class ReportMemory {
  const ReportMemory({this.notes = const [], this.feedback = const []});
  final List<ResearchNote> notes;
  final List<Json> feedback;

  // Local identity and revision are never included in the model prompt.
  String get digest => notes.isEmpty && feedback.isEmpty
      ? ''
      : researchId(
          jsonEncode([
            for (final n in notes) [n.id, n.revision, n.text.trim()],
            feedback,
          ]),
        );
}

extension ReportMemorySelection on Journal {
  ReportMemory memoryFor(
    ResearchAgent agent, {
    String? sourceId,
    String? trendTopic,
    List<PublicEvidence> samples = const [],
  }) {
    assert(sourceId == null || trendTopic == null);
    final topic = trendTopic?.trim().toLowerCase();
    final eventIds = samples.map((e) => e.id).toSet();
    bool matches(ResearchReport r) {
      if (sourceId != null) return r.sourceId == sourceId;
      if (topic == null) return true;
      return (r.review != null &&
              (r.topic ?? '').trim().toLowerCase() == topic) ||
          r.citations.any((e) => eventIds.contains(e.id));
    }

    final shared = const ResearchRuntime().reportNotes(agent);
    final combined = sourceId == null && topic == null;
    final origins = {for (final n in shared) n.origin};
    final allowed = <int>{
      if (!combined && origins.isNotEmpty)
        for (final r in reports)
          if (origins.contains(r.key) && matches(r)) r.key,
    };
    return ReportMemory(
      notes: combined
          ? shared
          : shared.where((n) => allowed.contains(n.origin)).toList(),
      feedback: feedbackFor(agent.profile, matches: matches),
    );
  }
}
