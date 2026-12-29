part of 'explore_page.dart';

enum _ReportAction {
  combined('generateCombined', 'combinedFee'),
  source('generateSource', 'sourceReportFee'),
  review('memoryCompare', 'reviewFee');

  const _ReportAction(this.label, this.hint);
  final String label, hint;
}

/// Preview the same local packet and memory scope as the request. Keep this
/// outside the countdown builder and defer it for collapsed source groups.
class _ReportInputs extends StatelessWidget {
  const _ReportInputs({
    required this.agent,
    required this.journal,
    required this.items,
    this.sourceId,
    this.topic,
    this.days,
    this.view,
    this.overrideLabel,
    required this.desk,
    required this.open,
  });
  final ResearchAgent agent;
  final Journal journal;
  final List<PublicEvidence> items;
  final String? sourceId, topic;
  final MemoryReview? view;
  final ResearchDesk desk;
  final void Function(ResearchReport) open;
  final String? overrideLabel;
  final int? days;

  @override
  Widget build(BuildContext context) {
    final trend = topic != null;
    final combined = !trend && sourceId == null;
    final packets = combined
        ? sourcePackets(agent, items, journal.origins)
        : null;
    final size = packets == null
        ? items.length
        : packets.values.fold<int>(0, (n, batch) => n + batch.length);
    final memory = journal.memoryFor(
      agent,
      sourceId: sourceId,
      trendTopic: topic,
      samples: trend ? items : const [],
    );
    final fields = [
      if (packets != null && packets.isNotEmpty)
        _countLabel('exploreFeed', packets.length),
      if (days case final period?)
        period == 0
            ? L10n.t('activityAllTime')
            : L10n.t('incomeReviewDays').replaceAll('{days}', _count(period)),
      if (view case final v? when v.days > 0) ...[
        _countLabel('memoryCurrent', v.current),
        _countLabel('memoryPrevious', v.previous),
      ],
      _countLabel(trend ? 'reportSample' : 'reportCandidates', size),
      if (memory.notes.isNotEmpty)
        _countLabel('exploreNotes', memory.notes.length),
      if (memory.feedback.isNotEmpty)
        _countLabel('reportFeedback', memory.feedback.length),
    ];
    return Column(
      key: const ValueKey('report-input-preview'),
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppLayout.listItemGap,
      children: [
        if (view case final v?
            when v.days > 0 &&
                (v.previous == 0 ||
                    v.current == 0 ||
                    !items.any((e) => e.publishedAt.isBefore(v.boundary)) ||
                    !items.any((e) => !e.publishedAt.isBefore(v.boundary))))
          Text(
            L10n.t('noComparison'),
            style: _ExploreText.detail.copyWith(color: AppColors.warningText),
          ),
        Wrap(
          spacing: AppLayout.sectionGap * 2,
          runSpacing: AppLayout.listItemGap,
          children: [
            for (final field in fields) Text(field, style: _ExploreText.detail),
          ],
        ),
        Text(
          combined
              ? packets != null && packets.length > agent.combinedSourceLimit
                    ? L10n.t(
                        'combinedSourceHint',
                      ).replaceAll('{count}', _count(agent.combinedSourceLimit))
                    : L10n.t('combinedInput')
              : L10n.t(
                  agent.webResearch ? 'reportDeepData' : 'reportBasicData',
                ),
          style: _ExploreText.detail,
        ),
      ],
    );
  }
}

class _ReportButton extends StatefulWidget {
  const _ReportButton({
    required this.onPressed,
    this.previous,
    this.retryAt,
    this.history,
    required this.action,
    required this.inputs,
    this.progress,
  });
  final VoidCallback? onPressed;
  final _ReportAction action;
  final _ReportInputs inputs;
  final Widget? progress;
  final ResearchReport? previous;
  final DateTime? retryAt;
  final Widget? history;

  @override
  State<_ReportButton> createState() => _ReportButtonState();
}

class _ReportButtonState extends State<_ReportButton> {
  Future<ResearchReport?>? lookup;
  Future<({int added, int corrected})>? updates;
  Object? signature;
  @override
  Widget build(BuildContext context) {
    final x = widget.inputs;
    final j = x.journal;
    final v = x.view;
    final prior = widget.previous;
    final next = (
      prior,
      x.agent,
      x.sourceId,
      x.topic,
      x.days,
      v?.current,
      v?.previous,
      v?.revisions,
      Object.hashAll(x.items),
      j.reports.firstOrNull,
      j.reports.length,
      Object.hashAll(j.reports.map((r) => r.feedback)),
      L10n.currentLocale.toLanguageTag(),
      widget.onPressed != null,
      widget.progress != null,
      x.overrideLabel,
    );
    if (next != signature) {
      signature = next;
      updates = prior == null || x.desk.transient || x.items.isEmpty
          ? null
          : x.desk.archive.updatedCandidates(x.agent.id, x.items, prior.time);
      lookup =
          widget.onPressed == null ||
              widget.progress != null ||
              x.overrideLabel != null
          ? null
          : x.desk.cachedReport(
              x.agent,
              x.items,
              sourceId: x.sourceId,
              trend: v,
              topic: x.topic,
            );
    }
    return FutureBuilder<ResearchReport?>(
      future: lookup,
      builder: (context, snapshot) {
        final hit = snapshot.connectionState == ConnectionState.done
            ? snapshot.data
            : null;
        final checking =
            lookup != null && snapshot.connectionState != ConnectionState.done;
        final label =
            x.overrideLabel ??
            (hit != null
                ? 'viewCached'
                : prior != null
                ? 'updateReport'
                : widget.action.label);
        return _RetryWindow(
          until: hit == null ? widget.retryAt : null,
          builder: (until) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppLayout.listItemGap,
            children: [
              if (prior != null && hit == null)
                TextButton.icon(
                  key: const ValueKey('view-original'),
                  icon: const Icon(Icons.description_outlined, size: 18),
                  onPressed: () => x.open(prior),
                  label: Wrap(
                    spacing: AppLayout.sectionGap,
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(L10n.t('viewCached')),
                      Text(
                        AppDateTime.timestamp(prior.time),
                        style: _ExploreText.detail,
                      ),
                    ],
                  ),
                ),
              x,
              if (hit == null && updates != null)
                FutureBuilder(
                  future: updates,
                  builder: (_, result) {
                    final changes = result.data;
                    if (result.connectionState != ConnectionState.done ||
                        changes == null ||
                        changes.added + changes.corrected == 0) {
                      return const SizedBox.shrink();
                    }
                    return Text(
                      [
                        L10n.t('memorySince'),
                        if (changes.added > 0)
                          '${L10n.t("reportNews")} +${_count(changes.added)}',
                        if (changes.corrected > 0)
                          '${L10n.t("memoryCorrections")} ${_count(changes.corrected)}',
                      ].join(' · '),
                      style: TextStyles.body13Bold.copyWith(
                        color: AppColors.accent,
                      ),
                    );
                  },
                ),
              const SizedBox(height: AppLayout.listItemGap),
              if (widget.progress case final running?)
                running
              else
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('get-report'),
                        style: AppButtonStyle.filled(),
                        onPressed: until != null || checking
                            ? null
                            : hit != null
                            ? () => x.open(hit)
                            : widget.onPressed,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          spacing: AppLayout.sectionGap,
                          children: [
                            Icon(
                              until != null
                                  ? Icons.schedule
                                  : hit != null
                                  ? Icons.description_outlined
                                  : prior != null
                                  ? Icons.refresh
                                  : Icons.auto_awesome,
                              size: 18,
                            ),
                            Flexible(
                              child: Text(
                                until == null
                                    ? L10n.t(label)
                                    : _retryLabel(until, persistent: false),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    ?widget.history,
                  ],
                ),
              if (x.overrideLabel != 'selectModelAction')
                Text(
                  hit != null
                      ? '${AppDateTime.timestamp(hit.time)} · ${L10n.t("cacheFree")}'
                      : L10n.t(
                          x.overrideLabel != null
                              ? 'newsRefreshHint'
                              : widget.action.hint,
                        ),
                  textAlign: TextAlign.center,
                  style: _ExploreText.detail,
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Only rebuild the visible action during a cooldown, never its article list.
class _RetryWindow extends StatefulWidget {
  const _RetryWindow({required this.until, required this.builder});
  final DateTime? until;
  final Widget Function(DateTime?) builder;
  @override
  State<_RetryWindow> createState() => _RetryWindowState();
}

class _RetryWindowState extends State<_RetryWindow> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(_RetryWindow oldWidget) {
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
    final until = widget.until;
    return widget.builder(
      until != null && until.isAfter(DateTime.now()) ? until : null,
    );
  }
}

class _SourceRetry extends StatelessWidget {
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
  Widget build(BuildContext context) => _RetryWindow(
    until: until,
    builder: (deadline) {
      final waiting = deadline != null;
      return TextButton.icon(
        key: ValueKey('retry-$id'),
        onPressed: waiting || running ? null : onPressed,
        icon: running
            ? SizedBox.square(
                key: ValueKey('retry-progress-$id'),
                dimension: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.accent,
                ),
              )
            : Icon(waiting ? Icons.schedule : Icons.refresh, size: 18),
        label: Text(
          waiting
              ? _retryLabel(deadline, persistent: false)
              : L10n.t('analysisRetry'),
        ),
      );
    },
  );
}

class ExploreUnreadDot extends StatelessWidget {
  const ExploreUnreadDot({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    label: L10n.t('exploreUpdate'),
    child: const SizedBox.square(
      dimension: 8,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.danger,
          shape: BoxShape.circle,
        ),
      ),
    ),
  );
}

void _openNews(
  BuildContext context, {
  required ResearchAgent agent,
  required ResearchDesk desk,
  required _ReportNotebook notebook,
  required bool needsModel,
  required VoidCallback edit,
  String? initialSource,
}) {
  Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => _HeadlinePage(
        desk,
        L10n.t('exploreNews'),
        _News(
          agent: agent,
          desk: desk,
          detail: true,
          initialSource: initialSource,
          notebook: notebook,
          needsModel: needsModel,
          edit: () {
            Navigator.pop(context);
            edit();
          },
        ),
      ),
    ),
  );
}

class _News extends StatefulWidget {
  const _News({
    super.key,
    required this.agent,
    required this.desk,
    required this.needsModel,
    required this.edit,
    required this.notebook,
    this.initialSource,
    this.detail = false,
    this.showHistory = true,
  });
  final VoidCallback edit;
  final _ReportNotebook notebook;
  final String? initialSource;
  final bool detail, showHistory, needsModel;
  final ResearchAgent agent;
  final ResearchDesk desk;
  @override
  State<_News> createState() => _NewsState();
}

String _summary(ResearchReport r) {
  final v = r.review;
  if (v == null) {
    if (r.citations.isEmpty) return L10n.t('exploreEmptyFeed');
    var first = r.citations.first.publishedAt;
    var last = first;
    for (final event in r.citations.skip(1)) {
      if (event.publishedAt.isBefore(first)) first = event.publishedAt;
      if (event.publishedAt.isAfter(last)) last = event.publishedAt;
    }
    final dates = {
      AppDateTime.date(first.toLocal()),
      AppDateTime.date(last.toLocal()),
    };
    return L10n.t('reportCoverage')
        .replaceAll('{count}', _count(r.citations.length))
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
  ].join('\n');
}

String _modelName(ResearchReport report, {bool reused = false}) => [
  report.model,
  if (reused || report.cached) L10n.t('exchangeRateCached'),
].join(' · ');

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
    // The report button already counts down to the next attempt.
    if (failure.retryAt != null) {
      return [
        L10n.t(failure.key),
        if (job.source.isNotEmpty) job.source,
      ].join(' · ');
    }
    return [
      _problem(failure, model: true, persistent: true),
      '${L10n.t("reportElapsed")} ${reportDuration(job.elapsed)}',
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
        label: Text(
          [
            scopeName(result),
            if (job.reused || result.cached) L10n.t('exchangeRateCached'),
            AppDateTime.timestamp(result.time),
          ].join(' · '),
          textAlign: TextAlign.center,
        ),
        onPressed: () => _openResult(job, result),
      );
    }
    return Row(
      children: [
        Expanded(
          child: Text(
            job.notice == null ? _failure(job) : L10n.t(job.notice!),
            style: job.notice == null
                ? _ExploreText.detail.copyWith(color: AppColors.warningText)
                : _ExploreText.detail,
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

  Future<void> _openResult(ManualReportTask job, ResearchReport result) {
    final owner = agent.id;
    return _report(
      result,
      reused: job.reused,
      onOpened: () => desk.acknowledgeReport(owner, job),
    );
  }

  Future<void> _generate(
    List<PublicEvidence> events, {
    String? sourceId,
    ReportReview? review,
    String? topic,
    DateTime? boundary,
  }) async {
    final snapshot = agent;
    final owner = snapshot.id;
    final job = await desk.requestReport(
      snapshot,
      events,
      requestSharing: () async =>
          mounted &&
          agent.id == owner &&
          agent.profile.matches(snapshot.profile) &&
          await _requestModelSharing(context, desk, snapshot.profile),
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
      await _openResult(job, result);
    }
    // Errors remain next to the request until dismissed or retried.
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

  void _list() => _openNews(
    context,
    agent: agent,
    desk: desk,
    notebook: notebook,
    needsModel: widget.needsModel,
    edit: widget.edit,
  );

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
        fraction.isEmpty
            ? _countLabel('exploreFeed', agent.plan.sources.length)
            : fraction
      else if (error)
        _failures()
      else if (progress != null) ...[
        L10n.t('aiUpdated'),
        fraction,
      ] else
        _countLabel('exploreFeed', agent.plan.sources.length),
      if (!busy && !error && journal.checked.isNotEmpty)
        AppDateTime.timestamp(
          DateTime.fromMillisecondsSinceEpoch(
            journal.checked.values.reduce((a, b) => a > b ? a : b),
          ),
        ),
      if (!busy && progress != null && (!error || progress.added > 0))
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
                            preview
                                ? '${_modelName(latest)}\n${AppDateTime.timestamp(latest.time)}'
                                : _modelName(latest),
                            style: _ExploreText.detail,
                          ),
                        ),
                        _disclosure,
                      ],
                    ),
                  ],
                ),
              ),
            if (task case final job?
                when job.kind == ReportKind.combined && !job.running)
              _taskStatus(job),
            if (!preview) ...[
              const AppDivider(height: 1),
              _ReportButton(
                inputs: _ReportInputs(
                  agent: agent,
                  journal: journal,
                  items: events,
                  desk: desk,
                  open: (r) => _report(r, reused: true),
                  overrideLabel: widget.needsModel
                      ? 'selectModelAction'
                      : agent.plan.sources.isEmpty
                      ? 'researchSources'
                      : events.isEmpty
                      ? 'cryptoRefresh'
                      : null,
                ),
                action: _ReportAction.combined,
                progress: task?.kind == ReportKind.combined && task!.running
                    ? _taskStatus(task!)
                    : null,
                retryAt: task?.kind == ReportKind.combined
                    ? task?.failure?.retryAt
                    : null,
                onPressed: busy || generating
                    ? null
                    : events.isEmpty &&
                          !widget.needsModel &&
                          agent.plan.sources.isNotEmpty
                    ? () => _refresh()
                    : () => _request(events),
                previous: latest,
              ),
            ],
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
            trailing: _disclosure,
          ),
          if (!desk.transient)
            appOptionTile(
              key: const ValueKey('research-memory'),
              leading: Icon(
                Icons.trending_up,
                size: 20,
                color: AppColors.accent,
              ),
              title: Text(L10n.t('memoryTitle'), style: _ExploreText.title),
              subtitle: _tileDetail(
                Text(L10n.t('memoryHint'), style: _ExploreText.detail),
              ),
              trailing: _disclosure,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => _MemoryPage(agent, desk, notebook),
                ),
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
  late final String? _resumedSource = widget.initialSource ?? task?.sourceId;
  @override
  void initState() {
    super.initState();
    if (widget.detail) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
        final id = _resumedSource;
        if (id != null) _read(id);
      });
    }
  }

  void _read(String id) {
    final stamp = journal.unread[id];
    if (stamp != null) unawaited(desk.markSourceRead(agent.id, id, stamp));
  }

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
          onExpansionChanged: (open) {
            if (open) _read(id);
          },
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 12),
          shape: const Border(),
          collapsedShape: const Border(),
          title: _sectionHeading(
            Icons.rss_feed_rounded,
            title,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                if (journal.unread.containsKey(id)) const ExploreUnreadDot(),
                Text(
                  _count(items.length),
                  style: TextStyles.body13Bold.copyWith(
                    color: AppColors.accent,
                  ),
                ),
              ],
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
                    if (CompanySources.publisher(uri) case final type?)
                      L10n.t(type),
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
            if (task case final job?
                when job.sourceId == id && (!job.running || items.isEmpty))
              _taskStatus(job),
            if (items.isEmpty && issue == null && task?.sourceId != id)
              EmptyStateWidget(
                icon: Icons.article_outlined,
                title: L10n.t('exploreEmptyFeed'),
              ),
            if (sourceItems.isNotEmpty) ...[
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
              else ...[
                const AppDivider(height: 1),
                _gap,
                _ReportButton(
                  progress: task?.sourceId == id && task!.running
                      ? _taskStatus(task!)
                      : null,
                  action: _ReportAction.source,
                  previous: journal.reports
                      .where(
                        (r) =>
                            r.sourceId == id &&
                            r.review == null &&
                            r.claims.isNotEmpty &&
                            r.locale == L10n.currentLocale.toLanguageTag(),
                      )
                      .firstOrNull,
                  inputs: _ReportInputs(
                    agent: agent,
                    journal: journal,
                    items: sourceItems,
                    desk: desk,
                    open: (r) => _report(r, reused: true),
                    overrideLabel: widget.needsModel
                        ? 'selectModelAction'
                        : null,
                    sourceId: id,
                  ),
                  retryAt: task?.sourceId == id ? task?.failure?.retryAt : null,
                  history: _historyAction(_ReportType.news),
                  onPressed: busy || generating
                      ? null
                      : () => _request(sourceItems, sourceId: id),
                ),
              ],
              const AppDivider(),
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
                : _sectionAction(
                    Icons.refresh,
                    L10n.t('cryptoRefresh'),
                    busy || desk.transient || generating || feeds.isEmpty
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
              onPressed: widget.edit,
              icon: const Icon(Icons.add),
              label: Text(L10n.t('researchSources')),
            ),
        ],
      );
      return PageLoadOverlay(
        phase: busy && !feeds.any((feed) => desk.retrying(agent.id, feed.$1))
            ? DataLoadPhase.refreshing
            : null,
        child: RefreshIndicator.noSpinner(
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
        ),
      );
    },
  );
}
