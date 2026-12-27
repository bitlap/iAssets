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
    this.history,
    required this.action,
  });
  final VoidCallback? onPressed;
  final _ReportAction action;
  final bool refresh;
  final Widget? history;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppLayout.listItemGap,
    children: [
      Row(
        children: [
          Expanded(
            child: FilledButton(
              key: const ValueKey('get-report'),
              style: AppButtonStyle.filled(),
              onPressed: onPressed,
              child: Row(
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
          ),
          ?history,
        ],
      ),
      Text(
        L10n.t(action.hint),
        textAlign: TextAlign.center,
        style: _ExploreText.detail,
      ),
    ],
  );
}

/// Tick only the expanded retry button, never the article list.
class _SourceRetry extends StatefulWidget {
  const _SourceRetry({
    required this.id,
    required this.until,
    required this.running,
    required this.onPressed,
  });

  final String id;
  final DateTime? until;
  final bool running;
  final VoidCallback? onPressed;

  @override
  State<_SourceRetry> createState() => _SourceRetryState();
}

class _SourceRetryState extends State<_SourceRetry> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(_SourceRetry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.until != oldWidget.until) _schedule();
  }

  void _schedule() {
    _tick?.cancel();
    final left = widget.until?.difference(DateTime.now());
    if (left == null || left <= Duration.zero) return;
    const second = Duration(seconds: 1);
    _tick = Timer(left < second ? left : second, () {
      setState(_schedule);
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final running = widget.running;
    final until = widget.until;
    final waiting = until != null && until.isAfter(DateTime.now());
    return TextButton.icon(
      key: ValueKey('retry-${widget.id}'),
      onPressed: waiting || running ? null : widget.onPressed,
      icon: running
          ? SizedBox.square(
              key: ValueKey('retry-progress-${widget.id}'),
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.accent,
              ),
            )
          : Icon(waiting ? Icons.schedule : Icons.refresh, size: 18),
      label: Text(
        running
            ? L10n.t('dataRefreshing')
            : waiting
            ? _retryLabel(until, persistent: false)
            : L10n.t('analysisRetry'),
      ),
    );
  }
}

class _News extends StatefulWidget {
  const _News({
    super.key,
    required this.agent,
    required this.desk,
    required this.needsModel,
    required this.edit,
    required this.notebook,
    this.detail = false,
    this.showHistory = true,
  });
  final VoidCallback edit;
  final _ReportNotebook notebook;
  final bool detail, showHistory, needsModel;
  final ResearchAgent agent;
  final ResearchDesk desk;
  @override
  State<_News> createState() => _NewsState();
}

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
  ManualReportTask? get task => desk.manualReport(agent.id);
  bool get generating => desk.generatingReport(agent.id);

  String _failures({bool persistent = true}) {
    final errors = desk.failures(agent.id);
    final summary =
        '${L10n.t("aiRefreshFailed")} · ${errors.length} / ${agent.plan.sources.length}';
    final now = DateTime.now();
    DateTime? first;
    for (final issue in errors.values) {
      final until = issue.retryAt;
      if (until != null &&
          until.isAfter(now) &&
          (first == null || until.isBefore(first))) {
        first = until;
      }
    }
    if (first == null) return summary;
    return '$summary · ${_retryLabel(first, persistent: persistent)}';
  }

  String _failure(ManualReportTask job) {
    final failure = job.failure!;
    if (failure.key == 'exploreEmptyFeed') return L10n.t(failure.key);
    if (failure.key == 'aiRefreshFailed') return _failures();
    return [
      L10n.t(job.stage),
      reportDuration(job.elapsed),
      _problem(failure, model: true, persistent: true),
      if (job.source.isNotEmpty) job.source,
    ].join(' · ');
  }

  Widget _taskStatus(ManualReportTask job) {
    if (job.running) {
      return ListenableBuilder(
        listenable: job,
        builder: (_, _) => ReportProgress(
          stage: L10n.t(job.cancelled ? 'btnProcessing' : job.stage),
          detail: job.detail,
          elapsed: () => job.elapsed,
          onCancel: job.cancelled ? null : job.cancel,
        ),
      );
    }
    final result = job.result;
    if (result != null) {
      return TextButton.icon(
        key: const ValueKey('completed-report'),
        icon: const Icon(Icons.description_outlined),
        label: Text('${scopeName(result)} · ${L10n.t("exploreReport")}'),
        onPressed: () {
          desk.acknowledgeReport(agent.id, job);
          _report(result);
        },
      );
    }
    return Row(
      children: [
        Expanded(
          child: Text(
            _failure(job),
            style: _ExploreText.detail.copyWith(color: AppColors.warningText),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.close),
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          onPressed: () => desk.acknowledgeReport(agent.id, job),
        ),
      ],
    );
  }

  Future<void> _generate(
    List<PublicEvidence> events, {
    String? sourceId,
    ReportReview? review,
    String? topic,
    DateTime? boundary,
  }) async {
    final owner = agent.id;
    final job = await desk.requestReport(
      agent,
      events,
      sourceId: sourceId,
      review: review,
      topic: topic,
      boundary: boundary,
    );
    // Route visibility only controls navigation, never the underlying request.
    if (!mounted ||
        agent.id != owner ||
        ModalRoute.of(context)?.isCurrent != true ||
        !TickerMode.valuesOf(context).enabled) {
      return;
    }
    if (job == null) {
      CenterToast.warning(context, L10n.t('aiGenerating'));
      return;
    }
    if (task != job || job.cancelled) return;
    if (job.result case final result?) {
      await _report(result, automatic: true);
      if (mounted) desk.acknowledgeReport(owner, job);
    } else if (job.failure != null) {
      CenterToast.warning(context, _failure(job));
      desk.acknowledgeReport(owner, job);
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
            needsModel: widget.needsModel,
            edit: widget.edit,
          ),
        ),
      ),
    );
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
          errors.length == 1
              ? _problem(errors.values.first)
              : _failures(persistent: false),
        );
      } else if (desk.refreshProgress(agent.id) == null) {
        CenterToast.info(context, L10n.t('newsRetryOnly'));
      } else {
        CenterToast.success(context, L10n.t('aiUpdated'));
      }
    } catch (error) {
      if (mounted) CenterToast.error(context, _problem(error));
    }
  }

  Future<void> _request(
    List<PublicEvidence> visible, {
    String? sourceId,
  }) async {
    if (generating || desk.busy(agent.id)) return;
    if (widget.needsModel ||
        agent.profile.service == ModelService.rules ||
        agent.plan.sources.isEmpty) {
      if (widget.detail) Navigator.pop(context);
      widget.edit();
      return;
    }
    await _generate(visible, sourceId: sourceId);
  }

  Widget _refreshStatus(bool busy) {
    final progress = desk.refreshProgress(agent.id);
    final error = !busy && desk.failed.contains(agent.id);
    final fraction = progress == null
        ? ''
        : '${_count(progress.completed)}/${_count(progress.total)}';
    final label = [
      if (busy)
        '${L10n.t("dataRefreshing")} $fraction'.trimRight()
      else if (error)
        _failures()
      else if (progress != null) ...[
        L10n.t('aiUpdated'),
        fraction,
      ] else
        _countLabel('exploreFeed', agent.plan.sources.length),
      if (!busy && progress != null)
        '${L10n.t("reportNews")} +${_count(progress.added)}',
    ].join(' · ');
    return Text(
      label,
      key: const ValueKey('news-refresh-status'),
      style: error
          ? _ExploreText.detail.copyWith(color: AppColors.warningText)
          : _ExploreText.detail,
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
            if (desk.automating(agent.id)) _explanation('aiGenerating'),
            for (final k in ReportKind.values)
              if (desk.automationErrors[(agent.id, k)]
                  case final ResearchFailure error)
                Text(
                  '${L10n.t(k.label)} · ${_problem(error, model: true, persistent: true)}',
                  style: TextStyles.body13.copyWith(
                    color: AppColors.warningText,
                  ),
                ),
            if (desk.alertFailures.contains(agent.id) && agent.plan.hasAlerts)
              _explanation('reminderAllow'),
            if (latest == null)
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
                    _countLabel('reportFeedback', feedback.length),
                  if (visibleNotes.isNotEmpty)
                    "${L10n.t('noteMemory')} · ${_countLabel('exploreNotes', visibleNotes.length)}",
                ].join(' · '),
                style: _ExploreText.detail,
              ),
            if (task case final job? when job.kind == ReportKind.combined)
              _taskStatus(job),
            if (!preview && !(generating && task?.kind == ReportKind.combined))
              _ReportButton(
                action: _ReportAction.combined,
                onPressed: busy || generating ? null : () => _request(events),
                refresh: latest != null,
              ),
          ],
        ),
        _gap,
        if (task case final job? when job.kind != ReportKind.combined) ...[
          DetailPanel(
            children: [
              _sectionHeading(
                Icons.description_outlined,
                L10n.t(
                  job.kind == ReportKind.trend
                      ? 'researchReview'
                      : 'reportNews',
                ),
              ),
              _taskStatus(job),
            ],
          ),
          _gap,
        ],
        _options([
          appOptionTile(
            key: const ValueKey('open-news'),
            leading: Icon(
              Icons.dynamic_feed_outlined,
              size: 20,
              color: AppColors.accent,
            ),
            title: Text(
              _countLabel('exploreNews', events.length),
              style: _ExploreText.title,
            ),
            subtitle: _tileDetail(_refreshStatus(busy)),
            onTap: _list,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (busy) ...[
                  const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: AppLayout.sectionGap),
                ],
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
                    : _countLabel('reportHistory', reports.length),
                style: _ExploreText.title,
              ),
              subtitle: _tileDetail(_explanation('historySearch')),
              trailing: _disclosure,
              onTap: _history,
            ),
        ]),
      ],
    );
  }

  // Only pin a resumed source when opening the list, never move a tapped row.
  late final String? _resumedSource = task?.sourceId;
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
    final retrying = desk.retrying(agent.id, id);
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
          initiallyExpanded: id == _resumedSource,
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
            if (issue != null && !desk.transient)
              _SourceRetry(
                id: id,
                until: issue.retryAt,
                running: retrying,
                onPressed: busy || generating ? null : () => _refresh(id),
              ),
            if (task case final job? when job.sourceId == id) _taskStatus(job),
            if (items.isEmpty && issue == null && task?.sourceId != id)
              EmptyStateWidget(
                icon: Icons.article_outlined,
                title: L10n.t('exploreEmptyFeed'),
              ),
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
              else if (!generating || task?.sourceId != id)
                _ReportButton(
                  action: _ReportAction.source,
                  history: _historyAction(_ReportType.news),
                  onPressed: busy || generating
                      ? null
                      : () => _request(sourceItems, sourceId: id),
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
      final resumed = feeds.indexWhere((f) => f.$1 == _resumedSource);
      if (resumed > 0) feeds.insert(0, feeds.removeAt(resumed));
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
                      task?.sourceId == feed.$1 ||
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
            _countLabel('exploreFeed', shown.length),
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
                    desk.transient || generating || feeds.isEmpty
                        ? null
                        : () => _refresh(),
                  ),
          ),
          if (!preview && feeds.isNotEmpty) _explanation('newsRefreshHint'),
          if (desk.alertFailures.contains(agent.id) && agent.plan.hasAlerts)
            Text(
              '${L10n.t("exploreUpdate")} · ${L10n.t("reminderAllow")}',
              style: TextStyles.body13.copyWith(color: AppColors.warningText),
            ),
          if (desk.scheduleError != null &&
              (agent.plan.hasReports ||
                  agent.plan.hours > 0 && !agent.plan.paused))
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
          _ReportLinkTabs(
            value: linkFilter,
            total: events.length,
            linked: cited,
            onChanged: (value) => setState(() {
              linkFilter = value;
              limits.clear();
            }),
          ),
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
      return RefreshIndicator.adaptive(
        onRefresh: () async {
          if (!desk.busy(agent.id) &&
              !generating &&
              !desk.transient &&
              feeds.isNotEmpty) {
            await _refresh();
          }
        },
        child: shown.isEmpty
            ? _emptyResults(
                icon: Icons.article_outlined,
                title: L10n.t('exploreEmptyFeed'),
                header: [header],
                physics: const AlwaysScrollableScrollPhysics(),
              )
            : ListView.builder(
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
    },
  );
}
