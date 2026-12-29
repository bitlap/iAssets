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

/// A multi-stock agent can cover unrelated companies. Only attribute a
/// report to stocks named in a finding or an actually cited headline.
Set<String> _stockScope(
  List<ResearchStock> stocks,
  List<PublicEvidence> events,
  List<ResearchClaim> claims,
) {
  if (stocks.length < 2) return {for (final s in stocks) s.id};
  final used = claims.expand((c) => c.evidenceIds).toSet();
  return _mentioned(stocks, [
    for (final c in claims) c.text,
    for (final e in events)
      if (used.contains(e.id)) e.fact,
  ]);
}

// Match literal terms, including tickers like BRK.B. ASCII word boundaries
// avoid matching AI in "paid" while allowing adjacent Chinese characters.
final _word = RegExp('[a-zA-Z0-9]');
RegExp _literal(String term, {bool ticker = false}) {
  final start = _word.hasMatch(term[0]) ? r'(?<![a-zA-Z0-9])' : '';
  final end = _word.hasMatch(term[term.length - 1]) ? r'(?![a-zA-Z0-9])' : '';
  return RegExp(
    '$start${RegExp.escape(term)}$end',
    caseSensitive: ticker && term.length <= 2,
  );
}

Set<String> _mentioned(List<ResearchStock> stocks, List<String> texts) => {
  for (final stock in stocks)
    if ({stock.code.trim(), stock.name.trim(), stock.alias.trim()}.any(
      (term) =>
          term.isNotEmpty &&
          texts.any(_literal(term, ticker: term == stock.code).hasMatch),
    ))
      stock.id,
};

class _TrendScope {
  _TrendScope(
    this.topic,
    List<ResearchStock> stocks,
    List<PublicEvidence> samples,
  ) : events = samples.map((e) => e.id).toSet(),
      terms = topic.isEmpty
          ? []
          : topic.split(RegExp(r'\s+')).map(_literal).toList() {
    final named = topic.isEmpty
        ? <String>{}
        : _mentioned(stocks, [topic.toUpperCase()]);
    stockIds = named.isNotEmpty
        ? named
        : stocks.length > 1 && topic.isNotEmpty
        ? _mentioned(stocks, [for (final e in samples) e.fact])
        : {for (final stock in stocks) stock.id};
  }

  final String topic;
  final Set<String> events;
  final List<RegExp> terms;
  late final Set<String> stockIds;
  final _matches = <int, bool>{};

  bool _containsTopic(String text) =>
      terms.isNotEmpty && terms.every((term) => term.hasMatch(text));

  // A matching note or comment qualifies only itself, never its siblings.
  bool matches(ResearchReport report, String text) =>
      _matches.putIfAbsent(report.key, () {
        final previous = (report.topic ?? '').trim().toLowerCase();
        return (report.review != null && previous == topic) ||
            report.citations.any((e) => events.contains(e.id)) ||
            report.stockIds.any(stockIds.contains) ||
            _containsTopic(previous) ||
            report.claims.any((c) => _containsTopic(c.text)) ||
            report.citations.any((e) => _containsTopic(e.fact));
      }) ||
      _containsTopic(text);
}

extension ReportMemorySelection on Journal {
  ReportMemory memoryFor(
    ResearchAgent agent, {
    String? sourceId,
    String? trendTopic,
    List<PublicEvidence> samples = const [],
  }) {
    assert(sourceId == null || trendTopic == null);
    final trend = trendTopic == null
        ? null
        : _TrendScope(
            trendTopic.trim().toLowerCase(),
            agent.plan.stocks,
            samples,
          );
    bool matches(ResearchReport r, String text) => sourceId != null
        ? r.sourceId == sourceId
        : trend?.matches(r, text) ?? true;

    // Older reports could have separate choices. Never share a partially opted-out report.
    final disabled = <int>{
      for (final n in agent.notes)
        if (!n.remember && n.origin != null) n.origin!,
      for (final r in reports)
        if (r._memoryOff || r.feedback?.sharedWith(agent.profile) == false)
          r.key,
    };
    final shared = const ResearchRuntime()
        .reportNotes(agent)
        .where((n) => !disabled.contains(n.origin))
        .toList();
    final combined = sourceId == null && trend == null;
    final origins = {for (final n in shared) n.origin};
    final originals = <int, ResearchReport>{
      if (!combined && origins.isNotEmpty)
        for (final r in reports)
          if (origins.contains(r.key)) r.key: r,
    };
    return ReportMemory(
      notes: combined
          ? shared
          : [
              for (final note in shared)
                if (originals[note.origin] case final r?
                    when matches(r, note.text))
                  note,
            ],
      feedback: feedbackFor(
        agent.profile,
        matches: (r) =>
            !disabled.contains(r.key) && matches(r, r.feedback!.comment),
      ),
    );
  }
}
