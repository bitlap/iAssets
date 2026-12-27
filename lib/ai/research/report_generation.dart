part of 'research_desk.dart';

/// Shared pipeline. The caller owns cancellation, UI and scheduling policy.
extension ReportGeneration on ResearchDesk {
  Future<ResearchReport?> generateReport(
    ResearchAgent snapshot,
    List<PublicEvidence> events, {
    required bool Function() isActive,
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
    Stopwatch? started,
    List<ResearchNote> notes = const [],
    List<Json> feedback = const [],
  }) async {
    final desk = this;
    final prompts = snapshot.prompts.resolved();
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
    final calls = ModelCalls(
      desk.archive.db,
      snapshot.id,
      budget: ResearchCredential(snapshot).budget,
    );
    String? token;
    bool active() =>
        isActive() && language == L10n.currentLocale.toLanguageTag();
    final journal = desk.journal(snapshot.id);
    final format = NumberFormat.decimalPattern(L10n.intlLocale);
    String count(int n) => format.format(n);
    void stage(String key, String detail) => progress?.call(key, detail);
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

    Future<bool> prepare(List<PublicEvidence> packet) async {
      if (!await valid(packet)) return false;
      if (service != ModelService.apple && token == null) {
        final usage = remote ? await calls.usage() : null;
        if (usage?.exhausted == true) throw const LimitReached();
        if (!remote || !active()) return false;
        token = await ResearchCredential(snapshot).forReport(calls.db);
        if (token == null && active()) {
          throw const ResearchFailure('selectTestedModel');
        }
        if (token == null || !active()) return false;
      }
      return active();
    }

    final clock = started ?? (Stopwatch()..start());
    var source = '';
    var sourceStart = Duration.zero;
    String stories(String n) => '${L10n.t("reportNews")} $n';
    final headlineLimit =
        snapshot.webResearch &&
            !desk.transient &&
            snapshot.reading.articles > ResearchLimits.storiesPerSource
        ? snapshot.reading.articles
        : ResearchLimits.storiesPerSource;
    Future<List<int>> screen(List<PublicEvidence> batch) async {
      Future<List<int>> send() => BriefProvider(
        service,
        token: token ?? '',
        onTokens: remote ? calls.recordTokens : null,
        onCapabilities: recordFeatures,
        stocks: snapshot.plan.stocks,
        prompts: prompts,
      ).screen(config, batch, limit: headlineLimit);
      if (desk.transient) {
        if (!await prepare(batch)) throw StateError('Screening cancelled');
        return send();
      }
      return calls.screen(
        config,
        batch,
        snapshot.plan.stocks,
        send,
        limit: headlineLimit,
        authorize: () => prepare(batch),
        prompts: prompts,
      );
    }

    Future<ResearchReport?> analyze(
      List<PublicEvidence> packet, {
      String? origin,
      ReportSynthesis? synthesis,
    }) async {
      if (!await valid(packet)) return null;
      final writing = synthesis != null
          ? 'reportCombining'
          : review != null
          ? 'reportTrending'
          : 'reportWriting';
      String description([int? originals]) => [
        if (source.isNotEmpty) source,
        if (synthesis != null)
          '${L10n.t("exploreFeed")} ${count(synthesis.inputs.length)}',
        stories(count(packet.length)),
        if (originals != null) '${L10n.t("originalsRead")} ${count(originals)}',
      ].join(' · ');
      stage(writing, description());
      final online =
          snapshot.webResearch &&
          origin != null &&
          synthesis == null &&
          review == null &&
          !desk.transient;
      final request = ModelRequest(
        config,
        packet,
        language,
        boundary,
        trend: review != null,
        webResearch: online,
        reading: snapshot.reading,
        stocks: snapshot.plan.stocks,
        prompts: prompts,
        synthesis: synthesis,
      );
      final versions = ResearchNote.versions(synthesis?.notes ?? const []);
      final sourceKeys = synthesis?.sourceReportKeys ?? const <int>[];
      final previous = journal.reports
          .where(
            (r) =>
                listEquals(r.sourceReportKeys, sourceKeys) &&
                mapEquals(r.noteVersions, versions) &&
                r.requestKey == request.fingerprint &&
                r.sourceId == origin &&
                r.topic == topic &&
                r.locale == language &&
                r.claims.isNotEmpty &&
                jsonEncode(r.review?.toJson()) == jsonEncode(review?.toJson()),
          )
          .firstOrNull;
      final age = previous == null
          ? null
          : DateTime.now().difference(previous.time);
      if (!remote &&
          previous != null &&
          age != null &&
          !age.isNegative &&
          age < ResearchLimits.cacheLifetime) {
        return previous;
      }
      final cached = remote ? await calls.cached(request) : null;
      if (!active()) return null;
      int? originalCount = previous?.originalCount;
      List<ResearchClaim> claims;
      if (cached != null) {
        claims = cached;
      } else {
        if (!await prepare(packet)) return null;
        var articles = <int, ArticleContext>{};
        Future<void> enrich() async {
          stage('reportReading', description());
          articles = await WebResearch().gather(
            config,
            packet,
            active: active,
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
                          ).search(config, items),
                        ) ??
                        {};
                  }
                : null,
          );
          if (!await valid(packet)) return;
          originalCount = articles.values
              .where((e) => e.kind != ArticleKind.citation)
              .length;
          stage(writing, description(originalCount));
        }

        Future<List<ResearchClaim>> send() async {
          final runtime = PublicResearch(
            providers: [
              BriefProvider(
                service,
                token: token ?? '',
                onTokens: remote ? calls.recordTokens : null,
                onCapabilities: recordFeatures,
                stocks: snapshot.plan.stocks,
                prompts: prompts,
                language: language,
                articles: articles,
                boundary: boundary,
                trend: review != null,
                synthesis: synthesis,
              ),
            ],
          );
          return runtime.summarize(
            profile: config,
            events: packet,
            authorize: (_, items) => valid(items),
          );
        }

        if (remote) {
          claims = await calls.run(
            request,
            send,
            authorize: () => valid(packet),
            beforeSend: online ? enrich : null,
          );
        } else {
          if (online) await enrich();
          if (!await valid(packet)) return null;
          claims = await send();
        }
      }
      if (!await valid(packet)) return null;
      if (claims.isEmpty) {
        throw const ResearchFailure('aiReportEmpty');
      }
      if (cached != null &&
          previous != null &&
          listEquals(previous.events, packet) &&
          previous.claims.length == claims.length &&
          claims.indexed.every((entry) {
            final old = previous.claims[entry.$1];
            return old.text == entry.$2.text &&
                setEquals(old.evidenceIds, entry.$2.evidenceIds);
          })) {
        return previous;
      }
      stage('reportSaving', description(originalCount));
      final result = ResearchReport(
        DateTime.now(),
        title,
        packet,
        claims,
        feedbackCount: synthesis?.feedback.length ?? 0,
        noteVersions: versions,
        sourceReportKeys: sourceKeys,
        sourceId: origin,
        originalCount: originalCount,
        generationTime:
            clock.elapsed - (origin == null ? Duration.zero : sourceStart),
        requestKey: request.fingerprint,
        prompts: request.promptSnapshot,
        locale: language,
        cached: cached != null,
        review: review,
        topic: topic,
      );
      await desk.report(snapshot.id, result);
      return result;
    }

    ResearchReport? result;
    if (existing != null) {
      final synthesis = ReportSynthesis(
        existing,
        notes: notes,
        feedback: feedback,
      );
      result = await analyze(synthesis.events, synthesis: synthesis);
    } else if (sources == null) {
      result = await analyze(
        events.take(ResearchLimits.storiesPerSource).toList(),
      );
    } else {
      final reports = <ResearchReport>[];
      final labels = {
        for (final f in snapshot.plan.sources)
          FeedSource(f.address, f.branch).id: f.purpose.trim().isEmpty
              ? Uri.parse(f.address).host
              : f.purpose.trim(),
      };
      for (final (i, entry) in sources.entries.indexed) {
        if (!active()) return null;
        sourceStart = combine ? clock.elapsed : Duration.zero;
        source = [
          if (sources.length > 1)
            '${L10n.t("reportProcessed")} ${count(i)}/${count(sources.length)}',
          labels[entry.key] ?? entry.value.first.source.host,
        ].join(' · ');
        onSource?.call(source);
        if (!await valid(entry.value)) return null;
        final List<PublicEvidence> selected;
        try {
          selected = await screenHeadlines(
            entry.value,
            screen,
            limit: headlineLimit,
            onBatch: (first, last, total) {
              final range = total == 1
                  ? count(total)
                  : '${count(first)}–${count(last)}/${count(total)}';
              stage('reportScreening', '$source · ${stories(range)}');
            },
          );
        } on FormatException {
          throw const ResearchFailure('aiSelectionInvalid');
        }
        if (!await valid(entry.value)) return null;
        if (selected.isEmpty) continue;
        final report = await analyze(selected, origin: entry.key);
        if (report == null || !active()) return null;
        reports.add(report);
      }
      if (reports.isEmpty) {
        onEmpty?.call();
        return null;
      }
      if (!combine && reports.length == 1) {
        result = reports.single;
      } else {
        if (!await valid(reports.expand((r) => r.events).toList())) return null;
        if (!active()) return null;
        source = '';
        final synthesis = ReportSynthesis(
          reports,
          notes: notes,
          feedback: feedback,
        );
        result = await analyze(synthesis.events, synthesis: synthesis);
      }
    }

    return result;
  }
}
