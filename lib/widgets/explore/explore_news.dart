part of 'explore_page.dart';

enum _ReportAction {
  combined('getReport', 'combinedFee'),
  source('getReport', 'sourceReportFee'),
  review('memoryCompare', 'reviewFee');

  const _ReportAction(this.label, this.hint);
  final String label, hint;
}

class _ReportButton extends StatelessWidget {
  const _ReportButton({
    required this.onPressed,
    this.refresh = false,
    this.loading = false,
    required this.action,
  });
  final VoidCallback? onPressed;
  final _ReportAction action;
  final bool refresh, loading;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppLayout.listItemGap,
    children: [
      FilledButton(
        key: const ValueKey('get-report'),
        style: AppButtonStyle.filled(busy: loading),
        onPressed: loading ? null : onPressed,
        child: loading
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.onAccent,
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: AppLayout.sectionGap,
                children: [
                  Icon(refresh ? Icons.refresh : Icons.auto_awesome, size: 18),
                  Flexible(
                    child: Text(
                      L10n.t(action.label),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
      ),
      Text(
        L10n.t(action.hint),
        textAlign: TextAlign.center,
        style: _ExploreText.detail,
      ),
    ],
  );
}

class _News extends StatefulWidget {
  const _News({
    super.key,
    required this.agent,
    required this.desk,
    required this.configure,
    required this.edit,
    required this.notebook,
    this.detail = false,
    this.showHistory = true,
  });
  final VoidCallback configure, edit;
  final _ReportNotebook notebook;
  final bool detail, showHistory;
  final ResearchAgent agent;
  final ResearchDesk desk;
  @override
  State<_News> createState() => _NewsState();
}

String _count(int count) =>
    NumberFormat.decimalPattern(L10n.intlLocale).format(count);

String _summary(ResearchReport r) {
  final v = r.review;
  if (v == null) {
    if (r.events.isEmpty) return L10n.t('exploreEmptyFeed');
    final times = r.events.map((event) => event.publishedAt.toLocal()).toList()
      ..sort();
    final dates = {AppDateTime.date(times.first), AppDateTime.date(times.last)};
    return L10n.t('reportCoverage')
        .replaceAll('{count}', _count(times.length))
        .replaceAll('{dates}', dates.join(' – '));
  }
  return [
    [
      if (r.topic?.isNotEmpty == true) r.topic!,
      v.days == 0
          ? L10n.t('activityAllTime')
          : L10n.t('incomeReviewDays').replaceAll('{days}', _count(v.days)),
      AppDateTime.date(v.end),
    ].join(' · '),
    if (v.days > 0)
      L10n.t('reportPeriods')
          .replaceAll('{current}', _count(v.current))
          .replaceAll('{previous}', _count(v.previous))
    else
      '${L10n.t("memoryCurrent")} ${_count(v.current)}',
    if (v.revisions > 0)
      '${L10n.t("memoryCorrections")} ${_count(v.revisions)}',
    if (v.sinceReport != null)
      '${L10n.t("memorySince")} +${_count(v.sinceReport!)}',
    for (final source in v.sources.entries)
      '${source.key}  ·  ${_count(source.value)}',
  ].join('\n');
}

String _modelName(ResearchReport report) =>
    [report.model, if (report.cached) L10n.t('exchangeRateCached')].join(' · ');

mixin _Reporting<T extends StatefulWidget> on State<T>, _ReportReader<T> {
  Stopwatch? _clock;
  bool get generating => _clock != null;
  bool cancelled = false;
  String _stage = '', _detail = '';

  void _begin(Stopwatch clock, String stage) => setState(() {
    _clock = clock..start();
    cancelled = false;
    _stage = stage;
    _detail = '';
  });

  void _finish() {
    _clock?.stop();
    if (mounted) setState(() => _clock = null);
  }

  void _showStage(String stage, String detail) {
    if (!mounted || cancelled || !generating) return;
    setState(() {
      _stage = stage;
      _detail = detail;
    });
  }

  Widget _progress() {
    final clock = _clock!;
    return ReportProgress(
      stage: L10n.t(cancelled ? 'btnProcessing' : _stage),
      detail: _detail,
      elapsed: () => clock.elapsed,
      onCancel: cancelled ? null : () => setState(() => cancelled = true),
    );
  }

  Future<void> _generate(
    List<PublicEvidence> events, {
    ReportReview? review,
    String? topic,
    DateTime? boundary,
    Map<String, List<PublicEvidence>>? sources,
    bool combine = false,
    Stopwatch? started,
    List<ResearchNote> notes = const [],
    List<Json> feedback = const [],
  }) async {
    if (generating || events.isEmpty) return;
    final snapshot = agent;
    final prompts = snapshot.prompts.resolved();
    final config = snapshot.profile;
    final service = config.service;
    if (service == ModelService.rules) return;
    final language = L10n.currentLocale.toLanguageTag();
    final title = [
      config.vendorLabel,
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
        mounted &&
        !cancelled &&
        agent == snapshot &&
        language == L10n.currentLocale.toLanguageTag() &&
        ModalRoute.of(context)?.isCurrent == true;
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
      return current && active();
    }

    Future<bool> prepare(List<PublicEvidence> packet) async {
      if (!await valid(packet)) return false;
      if (service != ModelService.apple && token == null) {
        final usage = remote ? await calls.usage() : null;
        if (usage?.exhausted == true) throw const LimitReached();
        if (!remote || !active()) return false;
        token = await ResearchCredential(snapshot).forReport(calls.db);
        if (token == null && active() && mounted) {
          CenterToast.warning(context, L10n.t('selectTestedModel'));
        }
        if (token == null || !active()) return false;
      }
      return active();
    }

    final clock = started ?? Stopwatch();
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
          '${L10n.t("exploreFeed")} ${_count(synthesis.inputs.length)}',
        stories(_count(packet.length)),
        if (originals != null)
          '${L10n.t("originalsRead")} ${_count(originals)}',
      ].join(' · ');
      _showStage(writing, description());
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
          _showStage('reportReading', description());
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
          _showStage(writing, description(originalCount));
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
      if (claims.isEmpty || synthesis?.coversAll(claims) == false) {
        throw const ResearchFailure('aiReportRejected');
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
      _showStage('reportSaving', description(originalCount));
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

    _begin(clock, 'aiGenerating');
    try {
      ResearchReport? result;
      if (sources == null) {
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
          if (!active()) return;
          sourceStart = combine ? clock.elapsed : Duration.zero;
          source = [
            if (sources.length > 1)
              '${L10n.t("reportProcessed")} ${_count(i)}/${_count(sources.length)}',
            labels[entry.key] ?? entry.value.first.source.host,
          ].join(' · ');
          if (!await valid(entry.value)) return;
          final List<PublicEvidence> selected;
          try {
            selected = await screenHeadlines(
              entry.value,
              screen,
              limit: headlineLimit,
              onBatch: (first, last, total) {
                final range = total == 1
                    ? _count(total)
                    : '${_count(first)}–${_count(last)}/${_count(total)}';
                _showStage('reportScreening', '$source · ${stories(range)}');
              },
            );
          } on FormatException {
            throw const ResearchFailure('aiSelectionInvalid');
          }
          if (!await valid(entry.value)) return;
          if (selected.isEmpty) continue;
          final report = await analyze(selected, origin: entry.key);
          if (report == null || !active()) return;
          reports.add(report);
        }
        if (reports.isEmpty) {
          if (mounted && active()) {
            CenterToast.warning(context, L10n.t('exploreEmptyFeed'));
          }
          return;
        }
        if (!combine && reports.length == 1) {
          result = reports.single;
        } else {
          if (!await valid(reports.expand((r) => r.events).toList())) return;
          if (!active()) return;
          source = '';
          final synthesis = ReportSynthesis(
            reports,
            notes: notes,
            feedback: feedback,
          );
          result = await analyze(synthesis.events, synthesis: synthesis);
        }
      }
      if (result != null && active()) {
        _finish();
        await _report(result);
      }
    } catch (error) {
      if (!mounted || !active()) return;
      CenterToast.warning(
        context,
        [
          L10n.t(_stage),
          reportDuration(clock.elapsed),
          _problem(error, model: true),
          if (source.isNotEmpty) source,
        ].join(' · '),
      );
    } finally {
      if (identical(_clock, clock)) _finish();
    }
  }
}

class _NewsState extends State<_News>
    with _ReportReader<_News>, _Reporting<_News>, _EvidenceDetails<_News> {
  @override
  _ReportNotebook get notebook => widget.notebook;
  @override
  ResearchAgent get agent => widget.agent;
  @override
  ResearchDesk get desk => widget.desk;

  void _list() {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _frame(
          context,
          L10n.t('exploreNews'),
          _News(
            agent: agent,
            desk: desk,
            detail: true,
            notebook: notebook,
            configure: widget.configure,
            edit: widget.edit,
          ),
        ),
      ),
    );
  }

  String _failures() {
    final count = desk.failures(agent.id).length;
    return '${L10n.t("aiRefreshFailed")} · $count / ${agent.plan.sources.length}';
  }

  Future<void> _refresh([String? id]) async {
    if (generating || desk.busy(agent.id)) return;
    final current = agent;
    try {
      await desk.refresh(current, manual: true, sourceId: id);
      if (!mounted ||
          agent != current ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final errors = desk.failures(agent.id);
      if (id != null && errors.containsKey(id)) {
        CenterToast.warning(context, _problem(errors[id]!));
      } else if (id == null && errors.isNotEmpty) {
        CenterToast.warning(
          context,
          errors.length == 1 ? _problem(errors.values.first) : _failures(),
        );
      } else {
        CenterToast.success(context, L10n.t('aiUpdated'));
      }
    } catch (error) {
      if (mounted) CenterToast.error(context, _problem(error));
    }
  }

  Future<void> _request(List<PublicEvidence> visible) async {
    if (generating || desk.busy(agent.id)) return;
    if (agent.profile.service == ModelService.rules ||
        agent.plan.sources.isEmpty) {
      if (widget.detail) Navigator.pop(context);
      if (agent.profile.service == ModelService.rules) {
        widget.configure();
      } else {
        widget.edit();
      }
      return;
    }
    final started = Stopwatch()..start();
    var items = visible;
    if (items.isEmpty &&
        !widget.detail &&
        !agent.plan.paused &&
        !desk.transient) {
      final current = agent;
      _begin(started, 'dataRefreshing');
      try {
        await desk.refresh(current, manual: true);
      } catch (error) {
        if (mounted && !cancelled) CenterToast.error(context, _problem(error));
        return;
      } finally {
        _finish();
      }
      if (!mounted ||
          cancelled ||
          current != agent ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      items = journal.visible(current, bySource: true);
    }
    if (items.isEmpty) {
      CenterToast.warning(
        context,
        desk.failed.contains(agent.id)
            ? _failures()
            : L10n.t('exploreEmptyFeed'),
      );
      return;
    }
    final packets = sourcePackets(agent, items, journal.origins);
    if (packets.isEmpty) {
      CenterToast.warning(context, L10n.t('exploreEmptyFeed'));
      return;
    }
    await _generate(
      items,
      sources: packets,
      combine: !widget.detail,
      started: started,
      feedback: widget.detail ? const [] : journal.feedbackFor(agent.profile),
      notes: widget.detail
          ? const []
          : const ResearchRuntime().reportNotes(agent),
    );
  }

  Widget _top(List<PublicEvidence> events, bool busy) {
    final reports = journal.reports.where((r) => r.claims.isNotEmpty).toList();
    final visibleNotes = const ResearchRuntime().reportNotes(agent);
    final feedback = journal.feedbackFor(agent.profile);

    final latest = reports
        .where(
          (r) => r.isCombined && r.locale == L10n.currentLocale.toLanguageTag(),
        )
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DetailPanel(
          children: [
            _sectionHeading(Icons.auto_awesome, L10n.t('combinedReport')),
            if (generating)
              _progress()
            else if (latest == null)
              Text(
                agent.plan.description.isEmpty
                    ? agent.name
                    : agent.plan.description,
                style: _ExploreText.detail,
              )
            else
              GestureDetector(
                key: const ValueKey('latest-report'),
                behavior: HitTestBehavior.opaque,
                onTap: () => _report(latest),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppLayout.sectionGap,
                  children: [
                    Text(
                      latest.claims.first.text,
                      style: _ExploreText.body,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${latest.model}\n${AppDateTime.timestamp(latest.time)}',
                            style: _ExploreText.detail,
                          ),
                        ),
                        _disclosure,
                      ],
                    ),
                  ],
                ),
              ),
            if (feedback.isNotEmpty || visibleNotes.isNotEmpty)
              Text(
                [
                  if (feedback.isNotEmpty)
                    "${L10n.t('reportFeedback')} × ${feedback.length}",
                  if (visibleNotes.isNotEmpty)
                    "${L10n.t('noteMemory')} · ${L10n.t('exploreNotes')} × ${visibleNotes.length}",
                ].join(' · '),
                style: _ExploreText.detail,
              ),
            if (!generating && !preview)
              _ReportButton(
                action: _ReportAction.combined,
                onPressed: busy ? null : () => _request(events),
                refresh: latest != null,
              ),
          ],
        ),
        _gap,
        _options([
          appOptionTile(
            key: const ValueKey('open-news'),
            leading: Icon(
              Icons.dynamic_feed_outlined,
              size: 20,
              color: AppColors.accent,
            ),
            title: Text(
              '${L10n.t("exploreNews")} · ${_count(events.length)}',
              style: _ExploreText.title,
            ),
            subtitle: _tileDetail(
              Text(
                desk.failed.contains(agent.id)
                    ? _failures()
                    : '${L10n.t("exploreFeed")} · ${agent.plan.sources.length}',
                style: _ExploreText.detail,
              ),
            ),
            onTap: generating ? null : _list,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (busy)
                  const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else if (!preview)
                  IconButton(
                    color: AppColors.accent,
                    icon: const Icon(Icons.refresh),
                    tooltip: L10n.t('cryptoRefresh'),
                    onPressed:
                        agent.plan.paused ||
                            desk.transient ||
                            generating ||
                            agent.plan.sources.isEmpty
                        ? null
                        : () => _refresh(),
                  ),
                _disclosure,
              ],
            ),
          ),
          if (widget.showHistory)
            appOptionTile(
              key: const ValueKey('report-history'),
              leading: Icon(
                Icons.description_outlined,
                size: 20,
                color: AppColors.accent,
              ),
              title: Text(
                reports.isEmpty
                    ? L10n.t('reportHistory')
                    : '${L10n.t("reportHistory")} · ${_count(reports.length)}',
                style: _ExploreText.title,
              ),
              trailing: _disclosure,
              onTap: generating ? null : _history,
            ),
        ]),
      ],
    );
  }

  String? requestingSource;
  final limits = <String, int>{};
  int days = 0;
  ReportLinkFilter linkFilter = ReportLinkFilter.all;

  Widget _sourceGroup(
    String id,
    FeedSpec feed,
    List<PublicEvidence> sourceItems,
    Map<String, int> counts,
    bool busy,
    ResearchFailure? issue,
  ) {
    final uri = Uri.parse(feed.address);
    final stamp = journal.checked[id];
    final items = sourceItems
        .where((item) => linkFilter.matches(counts.containsKey(item.id)))
        .toList();
    final limit = limits[id] ?? 6;
    final title = feed.purpose.isEmpty ? uri.host : feed.purpose;
    return DetailPanel.list(
      key: ValueKey('source-$id'),
      child: Material(
        type: MaterialType.transparency,
        child: ExpansionTile(
          key: PageStorageKey(id),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 12),
          shape: const Border(),
          collapsedShape: const Border(),
          title: _sectionHeading(
            Icons.rss_feed_rounded,
            title,
            trailing: Text(
              _count(items.length),
              style: TextStyles.body13Bold.copyWith(color: AppColors.accent),
            ),
          ),
          subtitle: _tileDetail(
            Column(
              spacing: AppLayout.listItemGap,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    L10n.t(feed.branch.label),
                    if (!preview)
                      title.toLowerCase() == uri.host ? uri.path : uri.host,
                  ].join(' · '),
                  style: _ExploreText.detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (issue != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppLayout.listItemGap),
                    child: Text(
                      _problem(issue, persistent: true),
                      style: TextStyles.body13.copyWith(
                        color: AppColors.warningText,
                      ),
                    ),
                  ),
                if (stamp != null)
                  Text(
                    L10n.t('homeSubtitleRefresh').replaceAll(
                      '{time}',
                      AppDateTime.timestamp(
                        DateTime.fromMillisecondsSinceEpoch(stamp),
                      ),
                    ),
                    style: _ExploreText.detail,
                  ),
              ],
            ),
          ),
          children: [
            if (issue != null && !agent.plan.paused && !desk.transient)
              TextButton.icon(
                key: ValueKey('retry-$id'),
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(L10n.t('analysisRetry')),
                onPressed: busy || generating ? null : () => _refresh(id),
              ),
            if (items.isEmpty && issue == null)
              Text(L10n.t('exploreEmptyFeed'), style: _ExploreText.detail),
            if (items.isNotEmpty) ...[
              if (preview)
                TextButton.icon(
                  icon: const Icon(Icons.article_outlined),
                  label: Text(L10n.t('exploreReport')),
                  onPressed: () {
                    final report = journal.reports
                        .where((r) => r.sourceId == id)
                        .firstOrNull;
                    if (report != null) _report(report);
                  },
                )
              else
                _ReportButton(
                  action: _ReportAction.source,
                  loading: generating && requestingSource == id,
                  onPressed: busy || generating
                      ? null
                      : () {
                          requestingSource = id;
                          _request(sourceItems);
                        },
                ),
              _gap,
              AppOptionList(
                children: [
                  for (final item in items.take(limit))
                    _row(
                      item,
                      group: (host: uri.host, branch: feed.branch),
                      reportCount: counts[item.id],
                      onTap: () => _showEvidence(item),
                    ),
                ],
              ),
              if (items.length > limit)
                TextButton(
                  onPressed: () => setState(() => limits[id] = limit + 12),
                  child: Text(L10n.t('profitExpand')),
                ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: desk,
    builder: (context, _) {
      final now = DateTime.now();

      final events = journal
          .visible(agent, bySource: true)
          .where(
            (e) =>
                days == 0 ||
                now.difference(e.publishedAt) < Duration(days: days),
          )
          .toList();
      final busy = desk.busy(agent.id);
      if (!widget.detail) return _top(events, busy);
      final counts = journal.citationCounts();
      final issues = desk.failures(agent.id);
      final feeds = [
        for (final f in agent.plan.sources)
          (FeedSource(f.address, f.branch).id, f),
      ];
      final grouped = <String, List<PublicEvidence>>{};
      for (final event in events) {
        final id = journal.origins[event.id];
        if (id != null) (grouped[id] ??= []).add(event);
      }
      final cited = events.where((e) => counts.containsKey(e.id)).length;
      final shown = linkFilter == ReportLinkFilter.all
          ? feeds
          : feeds
                .where(
                  (feed) =>
                      issues.containsKey(feed.$1) ||
                      (grouped[feed.$1]?.any(
                            (e) => linkFilter.matches(counts.containsKey(e.id)),
                          ) ??
                          false),
                )
                .toList();
      final header = Column(
        spacing: AppLayout.sectionGap,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionHeading(
            Icons.dynamic_feed_outlined,
            '${L10n.t("exploreFeed")} · ${_count(shown.length)}',
            trailing: preview
                ? null
                : busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : _sectionAction(
                    Icons.refresh,
                    L10n.t('cryptoRefresh'),
                    agent.plan.paused ||
                            desk.transient ||
                            generating ||
                            feeds.isEmpty
                        ? null
                        : () => _refresh(),
                  ),
          ),
          if (!preview && feeds.isNotEmpty) _explanation('newsRefreshHint'),
          if (desk.alertFailures.contains(agent.id) && agent.plan.alerts)
            Text(
              '${L10n.t("exploreUpdate")} · ${L10n.t("reminderAllow")}',
              style: TextStyles.body13.copyWith(color: AppColors.warningText),
            ),
          if (desk.scheduleError != null &&
              agent.plan.hours > 0 &&
              !agent.plan.paused)
            Text(
              '${Platform.isAndroid ? 'Android' : 'iOS'} · ${L10n.t("cryptoRefresh")} · ${L10n.t("activityDisabled")} (${desk.scheduleError})',
              style: TextStyles.body13.copyWith(color: AppColors.warningText),
            ),

          if (issues.isNotEmpty)
            Text(
              _failures(),
              style: TextStyles.body13.copyWith(color: AppColors.warningText),
            ),
          _ExploreFilterTabs<int>(
            prefix: 'news-range',
            options: const [0, 1, 7],
            value: days,
            label: (d) => d == 1
                ? '24 h'
                : L10n.t(d == 0 ? 'activityAll' : 'profitRange7d'),
            onChanged: (d) => setState(() {
              days = d;
              limits.clear();
            }),
          ),
          if (feeds.isNotEmpty) ...[
            _ReportLinkTabs(
              value: linkFilter,
              total: events.length,
              linked: cited,
              onChanged: (value) => setState(() {
                linkFilter = value;
                limits.clear();
              }),
            ),
            if (shown.isEmpty)
              EmptyStateWidget(
                icon: Icons.article_outlined,
                title: L10n.t('exploreEmptyFeed'),
              ),
          ],
          if (feeds.isEmpty)
            TextButton.icon(
              onPressed: () {
                Navigator.pop(context);
                widget.edit();
              },
              icon: const Icon(Icons.add),
              label: Text(L10n.t('researchSources')),
            ),
        ],
      );
      final list = RefreshIndicator.adaptive(
        onRefresh: () async {
          if (!desk.busy(agent.id) &&
              !generating &&
              !agent.plan.paused &&
              !desk.transient &&
              feeds.isNotEmpty) {
            await _refresh();
          }
        },
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: _pagePadding,
          itemCount: shown.length + 1,
          itemBuilder: (_, index) {
            if (index == 0) return header;
            final (id, feed) = shown[index - 1];
            return Padding(
              padding: const EdgeInsets.only(top: AppLayout.sectionGap),
              key: ValueKey(id),
              child: _sourceGroup(
                id,
                feed,
                grouped[id] ?? const [],
                counts,
                busy,
                issues[id],
              ),
            );
          },
        ),
      );
      return LayoutBuilder(
        builder: (context, bounds) => Column(
          children: [
            if (generating)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: bounds.maxHeight * 0.55),
                child: SingleChildScrollView(
                  primary: false,
                  padding: _pagePadding,
                  child: _progress(),
                ),
              ),
            Expanded(child: list),
          ],
        ),
      );
    },
  );
}
