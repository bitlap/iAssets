part of 'research_desk.dart';

/// Shared pipeline. The caller owns cancellation, UI and scheduling policy.
extension ReportGeneration on ResearchDesk {
  Future<ResearchReport?> generateReport(
    ResearchAgent snapshot,
    List<PublicEvidence> events, {
    required bool Function() isActive,
    ManualReportSession? session,
    String? manualTaskId,
    Future<bool> Function()? stillAuthorized,
    void Function(String, String)? progress,
    void Function(String)? onSource,
    void Function()? onEmpty,
    List<ResearchReport>? existing,
    ReportReview? review,
    String? topic,
    DateTime? boundary,
    Map<String, List<PublicEvidence>>? sources,
    bool combine = false,
    bool regenerate = false,
    Stopwatch? started,
  }) async {
    final desk = this;
    final prompts = snapshot.analysisPrompts;
    final config = snapshot.profile;
    final service = config.service;
    if (service == ModelService.rules) return null;
    final language = L10n.currentLocale.toLanguageTag();
    final title = [
      config.service == ModelService.custom
          ? Uri.tryParse(config.endpoint)?.host ?? 'HTTPS'
          : service.label,
      config.model,
    ].where((s) => s.isNotEmpty).join(' · ');
    final remote = config.remote && !desk.transient;
    bool active() =>
        isActive() && language == L10n.currentLocale.toLanguageTag();
    final calls = ModelCalls(
      desk.archive.db,
      snapshot.id,
      budget: ResearchCredential(snapshot).budget,
    );
    String? token;
    final journal = desk.journal(snapshot.id);
    final articlesCache = ArticleCache(desk.archive.db);
    final cache = _ReportCache(snapshot, language, prompts);
    // Regeneration applies only to the requested report. Preserve source
    // analyses and intermediate summaries when rewriting a combined report.
    final reuseSources = !regenerate || combine;
    await cache.load(desk, journal);
    if (!active()) return null;
    final format = NumberFormat.decimalPattern(L10n.intlLocale);
    String count(int n) => format.format(n);
    var source = '';
    void stage(
      String key,
      String counts, {
      double? fraction,
      String? compactCounts,
    }) {
      if (!active()) return;
      session?.progress(
        key,
        fraction: fraction,
        counts: counts,
        compactCounts: compactCounts,
      );
      progress?.call(key, source.isEmpty ? counts : '$source · $counts');
    }

    final observed = <ModelFeature>{};
    Future<void> recordFeatures(Set<ModelFeature> features) async {
      final added = features.difference(observed);
      if (added.isEmpty || !remote || !active()) return;
      await ResearchCredential(snapshot).recordCapabilities(calls.db, added);
      observed.addAll(added);
    }

    Future<bool> valid(List<PublicEvidence> packet) async {
      if (!active()) return false;
      final current = desk.transient
          ? packet.every((e) => journal.events[e.id] == e)
          : await desk.archive.current(snapshot.id, packet);
      return current &&
          active() &&
          (stillAuthorized == null || await stillAuthorized());
    }

    final credential = ResearchCredential(snapshot);
    // Recheck before each external call, including after waiting in the queue.
    Future<bool> permitted(List<PublicEvidence> packet) async {
      if (!await valid(packet)) return false;
      if (remote && !await credential.allowsReports(calls.db)) {
        throw const ResearchFailure('modelSharing');
      }
      return active();
    }

    Future<bool> prepare(List<PublicEvidence> packet) async {
      if (!active()) return false;
      if (service == ModelService.apple || token != null) {
        return permitted(packet);
      }
      if (!remote) return false;
      if ((await calls.usage()).exhausted) throw const LimitReached();
      if (!await permitted(packet)) return false;
      token = await credential.forReport(calls.db);
      if (token == null && active()) {
        throw const ResearchFailure('selectTestedModel');
      }
      return token != null && active();
    }

    final clock = started ?? (Stopwatch()..start());
    var sourceStart = Duration.zero;
    String metric(String key, String value) =>
        L10n.t(key).replaceAll('{n}', value);
    String stories(String n) => '${L10n.t("reportNews")} $n';
    final headlineLimit = cache.headlineLimit(desk.transient);
    Future<List<int>> screen(
      List<PublicEvidence> batch,
      ArticleIndex metadata,
    ) async {
      final summaries = {
        for (final e in batch)
          if (metadata[e.id] case final meta?) e.id: meta.summary,
      };
      final batchLimit = desk.transient
          ? headlineLimit
          : cache.screeningLimit(headlineLimit, batch.length);
      Future<List<int>> send() => BriefProvider(
        service,
        token: token ?? '',
        onTokens: remote ? calls.recordTokens : null,
        onCapabilities: recordFeatures,
        modelDeadline: session?.waitForModel,
        isActive: active,
        stocks: snapshot.plan.stocks,
        prompts: prompts,
      ).screen(config, batch, limit: batchLimit, summaries: summaries);
      if (desk.transient) {
        if (!await prepare(batch)) throw StateError('Screening cancelled');
        return send();
      }
      return calls.screen(
        config,
        batch,
        snapshot.plan.stocks,
        send,
        limit: batchLimit,
        summaries: summaries,
        authorize: () => prepare(batch),
        prompts: prompts,
      );
    }

    Future<List<ResearchClaim>> send(
      List<PublicEvidence> packet,
      ReportSynthesis? synthesis,
      Map<int, ArticleContext> articles, [
      ReportMemory memory = const ReportMemory(),
    ]) async {
      final runtime = PublicResearch(
        providers: [
          BriefProvider(
            service,
            token: token ?? '',
            onTokens: remote ? calls.recordTokens : null,
            onCapabilities: recordFeatures,
            modelDeadline: session?.waitForModel,
            isActive: active,
            stocks: snapshot.plan.stocks,
            prompts: prompts,
            language: language,
            articles: articles,
            memory: memory,
            boundary: boundary,
            trend: review != null,
            trendDays: review?.days,
            synthesis: synthesis,
          ),
        ],
      );
      return runtime.summarize(
        profile: config,
        events: packet,
        authorize: (_, items) => permitted(items),
      );
    }

    Future<ResearchReport?> analyze(
      List<PublicEvidence> packet, {
      String? origin,
      ArticleIndex? metadata,
      List<ResearchReport>? inputs,
      List<String> omitted = const [],
      List<String> insufficient = const [],
      int? candidates,
      String? inputKey,
      ReportSynthesis? synthesis,
    }) async {
      if (!await valid(packet)) return null;
      final writing = synthesis != null
          ? 'reportCombining'
          : review != null
          ? 'reportTrending'
          : 'reportWriting';
      String description([int? originals]) => [
        if (synthesis != null)
          '${L10n.t("exploreFeed")} ${count(synthesis.sourceReportKeys.length)}',
        stories(count(packet.length)),
        if (originals != null) '${L10n.t("originalsRead")} ${count(originals)}',
      ].join(' · ');
      void reportStage(String key, [int? originals]) {
        stage(
          key,
          description(originals),
          compactCounts: [
            if (synthesis != null)
              metric(
                'progressSources',
                count(synthesis.sourceReportKeys.length),
              ),
            metric('progressNews', count(packet.length)),
            if (originals != null)
              metric('progressOriginals', count(originals)),
          ].join(' · '),
        );
      }

      final direct = synthesis == null && !desk.transient;
      final online =
          direct && snapshot.webResearch && (origin != null || review != null);
      final index =
          metadata ??
          (direct
              ? await desk.archive.articleIndex(snapshot.id, packet)
              : <String, ArticleMeta>{});
      final request = cache.request(
        journal,
        packet,
        index,
        online: online,
        origin: origin,
        review: review,
        topic: topic,
        boundary: boundary,
        synthesis: synthesis,
      );
      final memory = request.memory;
      final cacheKey =
          inputKey ?? _ReportCache.analysis(request, review, topic);
      final reuse = origin != null ? reuseSources : !regenerate;
      if (reuse && origin == null) {
        if (cache[cacheKey] case final hit?) return hit;
      }
      if (reuse && origin != null && inputKey != null) {
        final same = cache.matchingSelection(origin, request);
        if (same != null) {
          if (cache[inputKey] != same) {
            await desk.archive.indexSelection(snapshot.id, inputKey, same);
          }
          return active() ? same : null;
        }
      }
      final versions = ResearchNote.versions(synthesis?.notes ?? memory.notes);
      final sourceKeys = synthesis?.sourceReportKeys ?? const <int>[];
      final previous = journal.reports
          .where(
            (r) =>
                listEquals(r.sourceReportKeys, sourceKeys) &&
                listEquals(r.omittedSources, omitted) &&
                listEquals(r.insufficientSources, insufficient) &&
                mapEquals(r.noteVersions, versions) &&
                r.requestKey == request.fingerprint &&
                r.sourceId == origin &&
                r.topic == topic &&
                r.locale == language &&
                r.claims.isNotEmpty &&
                jsonEncode(r.review?.toJson()) == jsonEncode(review?.toJson()),
          )
          .firstOrNull;
      if (reuse && !remote && previous != null) return previous;
      final cached = reuse && remote ? await calls.cached(request) : null;
      if (!active()) return null;
      int? originalCount = previous?.originalCount;
      if (inputs != null) {
        request.coverage = ResearchReport.combinedCoverage(inputs, packet);
      }
      List<ResearchClaim> claims;
      if (cached != null) {
        claims = cached;
      } else {
        if (direct && online) {
          reportStage('reportReading');
        } else {
          reportStage(writing);
        }
        if (!await prepare(packet)) return null;
        var articles = <int, ArticleContext>{};
        Future<void> enrich() async {
          final originals = <int>{};
          void readOriginals(Iterable<int> indices) {
            final before = originals.length;
            originals.addAll(indices);
            if (originals.length != before) {
              reportStage('reportReading', originals.length);
            }
          }

          final onOriginals = progress == null ? null : readOriginals;
          articles = await articlesCache.context(
            packet,
            index,
            reading: snapshot.reading,
            trend: review != null,
            active: active,
            onOriginals: onOriginals,
            fetch: !online
                ? null
                : (unread) => WebResearch().gatherSelected(
                    config,
                    unread,
                    active: active,
                    onOriginals: onOriginals,
                    reading: snapshot.reading,
                    search: remote
                        ? (items) async {
                            if (!await valid(packet)) return {};
                            return await calls.lookup(
                                  () => BriefProvider(
                                    service,
                                    token: token!,
                                    onTokens: calls.recordTokens,
                                    onCapabilities: recordFeatures,
                                    modelDeadline: session?.waitForModel,
                                    isActive: active,
                                  ).search(config, items),
                                  authorize: () => permitted(packet),
                                ) ??
                                {};
                          }
                        : null,
                  ),
          );
          if (!await valid(packet)) return;
          final levels = List.generate(
            packet.length,
            (i) => switch (articles[i + 1]?.kind) {
              ArticleKind.page || ArticleKind.excerpt => 'O',
              ArticleKind.summary => 'S',
              _ => 'T',
            },
          ).join();
          request.coverage = levels;
          originalCount = 'O'.allMatches(levels).length;
          reportStage(writing, originalCount);
        }

        if (remote) {
          claims = await calls.run(
            request,
            () => send(packet, synthesis, articles, memory),
            authorize: () => permitted(packet),
            beforeSend: direct ? enrich : null,
            regenerate: !reuse,
          );
        } else {
          if (direct) await enrich();
          if (!await valid(packet)) return null;
          claims = await send(packet, synthesis, articles, memory);
        }
      }
      if (!await valid(packet)) return null;
      if (claims.isEmpty) {
        throw const ResearchFailure('aiReportEmpty');
      }
      if (cached != null &&
          previous != null &&
          listEquals(previous.events, packet) &&
          jsonEncode(previous.impacts) == jsonEncode(claims.stockImpacts) &&
          previous.claims.length == claims.length &&
          claims.indexed.every((entry) {
            final old = previous.claims[entry.$1];
            return old.text == entry.$2.text &&
                setEquals(old.evidenceIds, entry.$2.evidenceIds);
          })) {
        return previous;
      }
      reportStage('reportSaving', originalCount);
      final result = ResearchReport(
        DateTime.now(),
        title,
        packet,
        claims,
        stocks: snapshot.plan.stocks,
        feedbackCount: synthesis?.feedback.length ?? memory.feedback.length,
        noteVersions: versions,
        sourceReportKeys: sourceKeys,
        omittedSources: omitted,
        insufficientSources: insufficient,
        selection: inputs != null
            ? ResearchReport.combineSelections(inputs)
            : request.coverage == null
            ? null
            : (
                candidates:
                    candidates ??
                    (review == null
                        ? packet.length
                        : review.current + review.previous),
                selected: packet.length,
                originals: 'O'.allMatches(request.coverage!).length,
                summaries: 'S'.allMatches(request.coverage!).length,
              ),
        sourceId: origin,
        coverage: request.coverage ?? previous?.coverage,
        originalCount: request.coverage == null
            ? originalCount
            : 'O'.allMatches(request.coverage!).length,
        // Intermediate source reports must never inherit the combined task link.
        manualTaskId: combine && origin != null ? null : manualTaskId,
        generationTime:
            clock.elapsed - (origin == null ? Duration.zero : sourceStart),
        requestKey: request.fingerprint,
        prompts: request.promptSnapshot,
        locale: language,
        cached: cached != null,
        review: review,
        topic: topic,
      );
      await desk.report(snapshot.id, result, cacheKey: cacheKey);
      return result;
    }

    Future<ResearchReport?> summarizeReports(
      List<ResearchReport> reports, {
      List<String> omitted = const [],
      List<String> insufficient = const [],
    }) async {
      final evidence = reports.expand((r) => r.events).toList();
      if (!await valid(evidence)) return null;
      final memory = journal.memoryFor(snapshot);
      final notes = memory.notes, feedback = memory.feedback;
      final key = cache.combined(
        reports,
        notes,
        feedback,
        omitted: omitted,
        insufficient: insufficient,
      );
      if (!regenerate) {
        if (cache[key] case final hit?) return hit;
      }
      session?.segment(800, 1000);
      source = '';
      onSource?.call(source);
      final synthesis = await ReportSynthesis.reduce(
        reports,
        notes: notes,
        feedback: feedback,
        summarize: (batch, level, index, total) async {
          if (!active()) return null;
          session?.segment(800, 900, index: index - 1, total: total);
          stage(
            'reportCombining',
            '${count(index)}/${count(total)} · ${L10n.t("exploreFeed")} ${count(batch.inputs.length)} · ${stories(count(batch.events.length))}',
            compactCounts: [
              metric('progressSources', count(batch.inputs.length)),
              metric('progressNews', count(batch.events.length)),
            ].join(' · '),
          );
          final request = ModelRequest(
            config,
            batch.events,
            language,
            null,
            stocks: snapshot.plan.stocks,
            prompts: prompts,
            synthesis: batch,
          );
          final claims = await calls.run(
            request,
            () => send(batch.events, batch, const {}),
            authorize: () => prepare(batch.events),
          );
          if (!active() || !await valid(batch.events)) return null;
          return claims;
        },
      );
      if (synthesis == null || !await valid(evidence)) return null;
      session?.segment(900, 1000);
      return analyze(
        synthesis.events,
        synthesis: synthesis,
        inputKey: key,
        inputs: reports,
        omitted: omitted,
        insufficient: insufficient,
      );
    }

    ResearchReport? result;
    if (existing != null) {
      result = await summarizeReports(existing);
    } else if (sources == null) {
      result = await analyze(
        events
            .take(
              review == null
                  ? ResearchLimits.storiesPerSource
                  : snapshot.trendCount,
            )
            .toList(),
      );
    } else {
      final batch = SourceReportBatch();
      final labels = {
        for (final f in snapshot.plan.sources)
          FeedSource(f.address, f.branch).id: f.purpose.trim().isEmpty
              ? Uri.parse(f.address).host
              : f.purpose.trim(),
      };
      Future<bool> collect(
        String id,
        List<PublicEvidence> items,
        ArticleIndex metadata,
        String key,
      ) async {
        if (!active()) return false;
        final ok = await batch.collect(
          labels[id] ?? items.first.source.host,
          () => analyze(
            items,
            origin: id,
            metadata: metadata,
            inputKey: key,
            candidates: sources[id]!.length,
          ),
          combine: combine,
        );
        return ok && active();
      }

      final bounded = combine && sources.length > snapshot.combinedSourceLimit;
      final ranking = CombinedSources.forAgent(snapshot);
      final pending =
          <
            String,
            ({
              List<PublicEvidence> items,
              String key,
              Map<String, ArticleMeta> metadata,
            })
          >{};
      final candidates = bounded
          ? ranking.candidates(sources)
          : sources.entries;
      void startSource(String label, int index, int total) {
        sourceStart = combine ? clock.elapsed : Duration.zero;
        source = total > 1
            ? '${L10n.t("exploreFeed")} ${count(index + 1)}/${count(total)} · $label'
            : label;
        onSource?.call(
          total > 1
              ? '${L10n.t("reportProcessed")} ${count(index)}/${count(total)} · $label'
              : label,
        );
      }

      final candidateCount = candidates.length;
      for (final (i, entry) in candidates.indexed) {
        session?.segment(
          0,
          bounded
              ? 250
              : combine
              ? 800
              : 1000,
          index: i,
          total: candidateCount,
        );
        if (!active()) return null;
        startSource(
          labels[entry.key] ?? entry.value.first.source.host,
          i,
          candidateCount,
        );
        if (!await valid(entry.value)) return null;
        final metadata = desk.transient
            ? <String, ArticleMeta>{}
            : await desk.archive.articleIndex(snapshot.id, entry.value);
        final input = cache.source(
          entry.key,
          entry.value,
          headlineLimit,
          ArticleCache.signature(metadata, entry.value),
        );
        if (cache.noMatches(input)) continue;
        // Ranking is public-only. Keep the selected packet even when memory
        // changes or a manual request bypasses the final analysis cache.
        final List<PublicEvidence> selected;
        try {
          selected =
              cache[input]?.events ??
              await screenHeadlines(
                entry.value,
                (batch) => screen(batch, metadata),
                limit: headlineLimit,
                newestFirst: snapshot.webResearch && !desk.transient,
                onBatch: (first, last, total) {
                  final range = total == 1
                      ? count(total)
                      : '${count(first)}–${count(last)}/${count(total)}';
                  stage(
                    'reportScreening',
                    stories(range),
                    compactCounts: metric('progressNews', range),
                    fraction: (first - 1) / total * (bounded ? 1 : .3),
                  );
                },
              );
        } on FormatException {
          throw const ResearchFailure('aiSelectionInvalid');
        }
        if (!await valid(entry.value)) return null;
        if (selected.isEmpty) {
          if (!desk.transient) {
            await desk.archive.indexSelection(snapshot.id, input, null);
          }
          continue;
        }
        if (bounded) {
          ranking.add(entry.key, selected);
          pending[entry.key] = (
            items: selected,
            key: input,
            metadata: metadata,
          );
          continue;
        }
        if (!await collect(entry.key, selected, metadata, input)) return null;
      }
      if (bounded) {
        final winners = ranking.selected.toList();
        for (final (i, id) in winners.indexed) {
          session?.segment(250, 800, index: i, total: winners.length);
          final packet = pending[id]!;
          startSource(
            labels[id] ?? packet.items.first.source.host,
            i,
            winners.length,
          );
          if (!await collect(id, packet.items, packet.metadata, packet.key)) {
            return null;
          }
        }
      }
      if (batch.reports.isEmpty && batch.omitted.isNotEmpty) {
        onSource?.call(batch.omitted.join(' · '));
      }
      final reports = batch.finish();
      if (reports.isEmpty) {
        onEmpty?.call();
        return null;
      }
      if (!combine && reports.length == 1) {
        result = reports.single;
      } else {
        result = await summarizeReports(
          reports,
          omitted: batch.omitted,
          insufficient: batch.insufficient,
        );
      }
    }

    return result;
  }
}
