part of 'research_desk.dart';

/// Index existing history rows, never copies of their text, feedback or notes.
/// Stored in model_cache so forgetting an agent, source or key also clears it.
class _ReportCache {
  _ReportCache(this.agent, this.language, this.prompts);

  final ResearchAgent agent;
  int headlineLimit(bool transient) =>
      agent.webResearch &&
          !transient &&
          agent.reading.articles > ResearchLimits.storiesPerSource
      ? agent.reading.articles
      : ResearchLimits.storiesPerSource;

  // Deep research needs all relevant IDs before the local publication-time cut.
  int screeningLimit(int limit, int count) => agent.webResearch && count > limit
      ? ResearchLimits.screeningBatch
      : limit;

  ModelRequest request(
    Journal journal,
    List<PublicEvidence> packet,
    ArticleIndex index, {
    required bool online,
    String? origin,
    ReportReview? review,
    String? topic,
    DateTime? boundary,
    ReportSynthesis? synthesis,
  }) {
    final snapshot = agent;
    final memory = synthesis != null || (origin == null && review == null)
        ? const ReportMemory()
        : journal.memoryFor(
            snapshot,
            sourceId: origin,
            trendTopic: review == null ? null : topic ?? '',
            samples: review == null ? const [] : packet,
          );
    return ModelRequest(
      snapshot.profile,
      packet,
      language,
      boundary,
      trend: review != null,
      trendDays: review?.days,
      memory: memory,
      summarySignature: ArticleCache.signature(index, packet),
      webResearch: online,
      reading: snapshot.reading,
      stocks: snapshot.plan.stocks,
      prompts: prompts,
      synthesis: synthesis,
    );
  }

  final String language;
  final AgentPrompts prompts;
  final _reports = <String, ResearchReport>{};

  final _selected = <(String, String), ResearchReport>{};
  ResearchReport? matchingSelection(String origin, ModelRequest request) {
    final report = _selected[(origin, request.fingerprint)];
    return report != null && listEquals(report.events, request.events)
        ? report
        : null;
  }

  final _empty = <String>{};
  bool noMatches(String key) => _empty.contains(key);

  // An empty result means screening succeeded with no relevant headlines.
  static void store(Database d, String id, String key, ResearchReport? report) {
    final time = (report?.time ?? DateTime.now()).millisecondsSinceEpoch;
    // Do not accumulate obsolete empty selections for a frequently updated feed.
    if (key.startsWith('report:source:')) {
      final prefix = key.substring(0, key.lastIndexOf(':') + 1);
      d.execute(
        "DELETE FROM model_cache WHERE agent=? AND fingerprint GLOB ? AND result=''",
        [id, '$prefix*'],
      );
    }
    // Keep one candidate-set fingerprint per saved source report.
    if (report?.sourceId != null) {
      d.execute(
        "DELETE FROM model_cache WHERE agent=? AND fingerprint GLOB 'report:source:*' AND result=?",
        [id, report!.key.toString()],
      );
    }
    d.execute('INSERT OR REPLACE INTO model_cache VALUES(?,?,?,?)', [
      id,
      key,
      time,
      report?.key.toString() ?? '',
    ]);
  }

  Future<void> load(ResearchDesk desk, Journal journal) async {
    if (desk.transient) return;
    final rows = await desk.archive.reportIndex(agent.id);
    final byId = <String, String>{};
    for (final entry in rows.entries) {
      if (entry.value.isEmpty) {
        _empty.add(entry.key);
      } else {
        byId[entry.value] = entry.key;
      }
    }
    // Only indexed reports are eligible, so clearing memory revokes reuse.
    for (final r in journal.reports) {
      if (byId.isEmpty) break;
      final key = byId.remove(r.key.toString());
      if (key == null || r.locale != language || r.claims.isEmpty) {
        continue;
      }
      _reports[key] = r;
      if (r.sourceId != null && r.requestKey != null) {
        _selected.putIfAbsent((r.sourceId!, r.requestKey!), () => r);
      }
    }
  }

  ResearchReport? operator [](String key) => _reports[key];

  // Key before ranking: even a large combined run can reuse each whole source
  // after its individual screening batches have fallen out of the request cache.
  String source(
    String origin,
    List<PublicEvidence> events,
    int limit,
    String summarySignature,
  ) {
    final stocks = agent.plan.stocks;
    final request = ModelRequest(
      agent.profile,
      events,
      language,
      null,
      stocks: stocks,
      prompts: prompts,
      summarySignature: summarySignature,
      webResearch: agent.webResearch,
      reading: agent.reading,
    );
    final digest = researchId(
      jsonEncode([
        request.fingerprint,
        BriefProvider.screeningPrompt(
          events,
          stocks,
          limit: screeningLimit(limit, events.length),
        ),
        ResearchLimits.screeningBatch,
        ResearchLimits.screeningSummaryRunes,
      ]),
    );
    return 'report:source:$origin:$digest';
  }

  // Match the complete report before materializing any intermediate summaries.
  String combined(
    List<ResearchReport> reports,
    List<ResearchNote> notes,
    List<Json> feedback, {
    List<String> omitted = const [],
    List<String> insufficient = const [],
  }) => _key([
    'combined-v2',
    if (omitted.isNotEmpty) omitted,
    if (insufficient.isNotEmpty) {'insufficient': insufficient},
    language,
    agent.profile.toJson(),
    BriefProvider.instructions(prompts),
    prompts[PromptKind.combined],
    for (final stock in agent.plan.stocks) [stock.name, stock.code],
    reports.map((r) => r.key).toList(),
    ResearchNote.versions(notes),
    feedback,
  ]);

  static String analysis(
    ModelRequest request,
    ReportReview? review,
    String? topic,
  ) => _key([
    request.fingerprint,
    // The prompt already includes which period each event belongs to.
    // A moving clock or the last report's own timestamp is not new evidence.
    if (review != null) ...[
      topic,
      review.days,
      review.current,
      review.previous,
      review.revisions,
      for (final name in review.sources.keys.toList()..sort())
        [name, review.sources[name]],
    ],
  ]);

  static String _key(List<Object?> input) =>
      'report:${researchId(jsonEncode(input))}';
}

/// Read-only preflight. Never run a model, read articles or write a cache row.
/// A new candidate set may still reuse the analysis after screening, but we
/// cannot promise a free hit until all required selections are known.
extension ReportLookup on ResearchDesk {
  Future<ResearchReport?> cachedReport(
    ResearchAgent agent,
    List<PublicEvidence> events, {
    String? sourceId,
    MemoryReview? trend,
    String? topic,
  }) async {
    final j = journal(agent.id);
    if (transient ||
        !agent.reuseReports ||
        events.isEmpty ||
        j.reports.isEmpty ||
        agent.profile.service == ModelService.rules) {
      return null;
    }
    final cache = _ReportCache(
      agent,
      L10n.currentLocale.toLanguageTag(),
      agent.analysisPrompts,
    );
    await cache.load(this, j);
    if (cache._reports.isEmpty || !await archive.current(agent.id, events)) {
      return null;
    }
    final index = await archive.articleIndex(agent.id, events);
    if (trend != null) {
      final review = ReportReview(trend);
      final request = cache.request(
        j,
        events.take(agent.trendCount).toList(),
        index,
        online: agent.webResearch,
        review: review,
        topic: topic?.toLowerCase(),
        boundary: trend.days == 0 ? null : trend.boundary,
      );
      return cache[_ReportCache.analysis(
        request,
        review,
        topic?.toLowerCase(),
      )];
    }
    final reports = <ResearchReport>[];
    final packets = sourcePackets(agent, events, j.origins);
    if (sourceId != null) packets.removeWhere((id, _) => id != sourceId);
    final ranking = CombinedSources.forAgent(agent);
    final selections = <String, ResearchReport>{};
    for (final e in ranking.candidates(packets)) {
      final key = cache.source(
        e.key,
        e.value,
        cache.headlineLimit(false),
        ArticleCache.signature(index, e.value),
      );
      if (cache.noMatches(key)) continue;
      final selected = cache[key];
      if (selected == null) return null;
      ranking.add(e.key, selected.events);
      selections[e.key] = selected;
    }
    for (final id in ranking.selected) {
      final selected = selections[id]!;
      final request = cache.request(
        j,
        selected.events,
        index,
        origin: id,
        online: agent.webResearch,
      );
      final match = cache.matchingSelection(id, request);
      if (match == null) return null;
      reports.add(match);
    }
    if (reports.isEmpty) return null;
    if (sourceId != null) return reports.single;
    final memory = j.memoryFor(agent);
    return cache[cache.combined(reports, memory.notes, memory.feedback)];
  }
}
