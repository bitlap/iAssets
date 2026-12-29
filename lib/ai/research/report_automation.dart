part of 'research_desk.dart';

/// A scheduled task can only use local inputs. It never refreshes feeds itself.
class ReportInput {
  ReportInput.news(String id, this.events)
    : kind = ReportKind.news,
      scope = id,
      existing = null,
      review = null;
  ReportInput.combined(List<ResearchReport> reports)
    : kind = ReportKind.combined,
      scope = '',
      existing = reports,
      review = null,
      events = reports.expand((r) => r.events).toList();
  ReportInput.trend(String term, MemoryReview view)
    : kind = ReportKind.trend,
      scope = term.toLowerCase(),
      review = view,
      existing = null,
      events = view.packet;
  final ReportKind kind;
  final String scope;
  final List<PublicEvidence> events;
  final List<ResearchReport>? existing;
  final MemoryReview? review;

  String get fingerprint => researchId(
    jsonEncode(
      existing?.map((r) => r.key).toList() ??
          [
            if (review case final v?) ...[
              v.days,
              v.current,
              v.previous,
              v.revisions,
              for (final host in v.sources.keys.toList()..sort())
                [host, v.sources[host]],
            ],
            ...(events
                .map(
                  (e) => jsonEncode([
                    e.id,
                    e.version,
                    e.publishedAt.millisecondsSinceEpoch,
                    e.fact,
                    e.source.toString(),
                    if (review != null && review!.days > 0)
                      e.publishedAt.isBefore(review!.boundary),
                  ]),
                )
                .toList()
              ..sort()),
          ],
    ),
  );
}

typedef GenerateScheduled = Future<ResearchReport?> Function(ReportInput input);

extension ReportAutomation on ResearchDesk {
  Future<void> runReportBatch(
    Iterable<ResearchAgent> agents, {
    required bool Function() eligible,
    DateTime? now,
    DateTime? deadline,
    GenerateScheduled? generate,
  }) async {
    final batch = _AlertBatch();
    try {
      for (final agent in agents) {
        if (!eligible()) break;
        await _runDueReports(
          batch,
          agent,
          eligible: eligible,
          now: now,
          deadline: deadline,
          generate: generate,
        );
      }
    } finally {
      if (eligible()) await _sendReports(batch);
    }
  }

  Stream<ReportInput> _inputs(
    ResearchAgent agent,
    ReportKind kind,
    DateTime now,
  ) async* {
    final j = journal(agent.id);
    switch (kind) {
      case ReportKind.news:
        final packets = sourcePackets(
          agent,
          j.visible(agent, bySource: true),
          j.origins,
        );
        for (final entry in packets.entries) {
          yield ReportInput.news(entry.key, entry.value);
        }
      case ReportKind.combined:
        final allowed = {
          for (final f in agent.plan.sources)
            FeedSource(f.address, f.branch).id,
        };
        final remaining = {...allowed};
        final expectedRole = agent.analysisPrompts[PromptKind.role];
        final latest = <String, ResearchReport>{};
        for (final r in j.reports) {
          if (r.sourceId == null ||
              r.claims.isEmpty ||
              !remaining.remove(r.sourceId)) {
            continue;
          }
          // A scheduled synthesis must not revive a previous research goal.
          if (r.prompts case final p? when p.role != expectedRole) continue;
          if (await archive.current(agent.id, r.events)) {
            latest[r.sourceId!] = r;
          }
          if (remaining.isEmpty) break;
        }
        if (latest.isNotEmpty) {
          final ranking = CombinedSources.forAgent(agent);
          for (final id in allowed) {
            if (latest[id] case final r?) ranking.add(id, r.events);
          }
          final inputs = [for (final id in ranking.selected) latest[id]!];
          if (inputs.isNotEmpty) yield ReportInput.combined(inputs);
        }
      case ReportKind.trend:
        final full = await archive.review(agent, now: now);
        if (full.tracking.isEmpty) {
          if (full.packet.isNotEmpty) yield ReportInput.trend('', full);
        } else {
          for (final term in full.tracking.map((v) => v.term).toSet()) {
            final view = await archive.review(agent, query: term, now: now);
            if (view.packet.isNotEmpty) yield ReportInput.trend(term, view);
          }
        }
    }
  }

  /// SQLite serializes foreground and worker claims. A slot is attempted once.
  /// Only the last successful input fingerprint is retained for each scope.
  Future<void> runDueReports(
    ResearchAgent agent, {
    required bool Function() eligible,
    DateTime? now,
    DateTime? deadline,
    GenerateScheduled? generate,
  }) => runReportBatch(
    [agent],
    eligible: eligible,
    now: now,
    deadline: deadline,
    generate: generate,
  );

  Future<void> _runDueReports(
    _AlertBatch batch,
    ResearchAgent agent, {
    required bool Function() eligible,
    DateTime? now,
    DateTime? deadline,
    GenerateScheduled? generate,
  }) async {
    final id = agent.id,
        epoch = _epoch,
        revision = _revision,
        memoryRevision = _memoryRevision[id],
        generation = _generation[id];
    final time = now ?? DateTime.now();
    bool active() =>
        eligible() &&
        _epoch == epoch &&
        _revision == revision &&
        _generation[id] == generation &&
        _memoryRevision[id] == memoryRevision &&
        (deadline == null || DateTime.now().isBefore(deadline));
    if (transient ||
        !agent.plan.hasReports ||
        !agent.profile.remote ||
        !active() ||
        busy(id) ||
        generatingReport(id) ||
        !ReportKind.values.any(
          (k) =>
              (agent.plan.schedule(k).due(time)?.millisecondsSinceEpoch ?? -1) >
              (_attempted[(id, k)] ?? -1),
        ) ||
        !_automating.add(id)) {
      return;
    }
    _reportStateChanged();
    final store = SqliteResearchStore(directory: directory);
    final original = jsonEncode(agent.toJson());
    Future<bool> authorized() async {
      if (!active()) return false;
      final stored = (await store.load()).where((a) => a.id == id).firstOrNull;
      return stored != null &&
          jsonEncode(stored.toJson()) == original &&
          active();
    }

    try {
      await load();
      for (final kind in ReportKind.values) {
        final slot = agent.plan
            .schedule(kind)
            .due(time)
            ?.millisecondsSinceEpoch;
        final key = (id, kind);
        if (slot == null || (_attempted[key] ?? -1) >= slot || !active()) {
          continue;
        }
        if (!await authorized()) return;
        if (!await ResearchCredential(agent).allowsReports(archive.db) ||
            (generate == null && !await store.isModelReady(agent.profile))) {
          return;
        }
        final ledger = AutomationLedger(archive.db, id, kind);
        final previous = await ledger.claim(slot);
        _attempted[key] = slot;
        if (previous == null) continue;
        final created = <int>{};
        var complete = true;
        automationErrors.remove(key);
        try {
          await for (final input in _inputs(agent, kind, time)) {
            if (!active()) {
              complete = false;
              break;
            }
            final scope = researchId(input.scope);
            final summaries = input.existing != null
                ? ''
                : ArticleCache.signature(
                    await archive.articleIndex(id, input.events),
                    input.events,
                  );
            final memory = journal(id)
                .memoryFor(
                  agent,
                  sourceId: kind == ReportKind.news ? input.scope : null,
                  trendTopic: kind == ReportKind.trend ? input.scope : null,
                  samples: kind == ReportKind.trend ? input.events : const [],
                )
                .digest;
            final prompts = agent.analysisPrompts;
            final digest = researchId(
              jsonEncode([
                input.fingerprint,
                if (kind == ReportKind.news) 'summary-screen-v1',
                summaries,
                memory,
                L10n.currentLocale.toLanguageTag(),
                agent.profile.toJson(),
                prompts[PromptKind.role],
                prompts[switch (kind) {
                  ReportKind.news => PromptKind.source,
                  ReportKind.trend => PromptKind.trend,
                  ReportKind.combined => PromptKind.combined,
                }],
                for (final s in agent.plan.stocks) [s.name, s.code],
                if (kind != ReportKind.combined) ...[
                  agent.webResearch,
                  if (agent.webResearch) ...[
                    agent.reading.articles,
                    agent.reading.characters,
                  ],
                ],
              ]),
            );
            if (previous[scope] == digest) continue;
            final view = input.review;
            final old = journal(id).reports.firstOrNull;
            try {
              final result = generate != null
                  ? await generate(input)
                  : await generateReport(
                      agent,
                      input.events,
                      isActive: active,
                      stillAuthorized: authorized,
                      sources: kind == ReportKind.news
                          ? {input.scope: input.events}
                          : null,
                      existing: input.existing,
                      review: view == null ? null : ReportReview(view),
                      topic: view == null ? null : input.scope,
                      boundary: view?.boundary,
                    );
              if (!active()) {
                complete = false;
                break;
              }
              if (result != null || kind == ReportKind.news) {
                await ledger.success(slot, scope, digest);
              }
              if (result != null &&
                  result != old &&
                  (generate != null ||
                      journal(id).reports.firstOrNull == result)) {
                created.add(result.key);
              }
            } on InsufficientEvidence {
              if (active()) await ledger.success(slot, scope, digest);
            } catch (error) {
              automationErrors[key] = error is LimitReached
                  ? const ResearchFailure('callsFull')
                  : ResearchFailure.from(error);
              if (error is LimitReached) break;
            }
          }
        } catch (error) {
          automationErrors[key] = error is LimitReached
              ? const ResearchFailure('callsFull')
              : ResearchFailure.from(error);
        } finally {
          if (!complete || !active()) {
            _attempted.remove(key);
            await ledger.release(slot);
          }
          if (created.isNotEmpty && await authorized()) {
            batch.addReports(agent, kind, created);
          }
        }
      }
    } finally {
      _automating.remove(id);
      _reportStateChanged();
    }
  }
}
