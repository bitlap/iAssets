part of 'explore_page.dart';

class _MemoryPage extends StatefulWidget {
  const _MemoryPage(this.agent, this.desk, this.notebook);
  final _ReportNotebook notebook;
  final ResearchAgent agent;
  final ResearchDesk desk;
  @override
  State<_MemoryPage> createState() => _MemoryPageState();
}

class _MemoryPageState extends State<_MemoryPage>
    with
        _ReportReader<_MemoryPage>,
        _Reporting<_MemoryPage>,
        _EvidenceDetails<_MemoryPage> {
  @override
  _ReportNotebook get notebook => widget.notebook;
  @override
  ResearchAgent get agent => notebook.read();
  @override
  ResearchDesk get desk => widget.desk;
  final search = TextEditingController();
  int range = ResearchLimits.defaultTrendDays, limit = 30;
  String term = '';
  Timer? debounce;
  late Future<MemoryReview> result = _query();
  bool _searching = false;

  ReportLinkFilter linkFilter = ReportLinkFilter.all;
  late Map<String, int> counts;
  Future<MemoryReview> _query() {
    counts = journal.citationCounts();
    return desk.archive.review(
      agent,
      query: term,
      days: range,
      limit: limit,
      filterBy: linkFilter,
    );
  }

  @override
  void initState() {
    super.initState();
    if (task case final job? when job.kind == ReportKind.trend) {
      search.text = term = job.topic ?? '';
      range = job.days;
    }
    desk.addListener(_deskChanged);
  }

  @override
  void dispose() {
    desk.removeListener(_deskChanged);
    search.dispose();
    debounce?.cancel();
    super.dispose();
  }

  void _deskChanged() {
    if (desk.busy(agent.id) || generating) {
      setState(() {}); // Task updates must not start another archive query.
    } else {
      _refresh();
    }
  }

  void _refresh({bool searching = false}) {
    if (!mounted) return;
    final next = _query();
    setState(() {
      _searching = searching;
      result = next;
    });
  }

  void _filter(String value) {
    debounce?.cancel();
    term = value.trim();
    if (search.text.trim() != term) search.text = term;
    limit = 30;
    _refresh(searching: true);
  }

  Future<void> _follow(int? cursor) async {
    try {
      await desk.archive.follow(agent.id, term, cursor);
      _refresh();
    } catch (_) {
      if (mounted) CenterToast.error(context, L10n.t('operationStorageError'));
    }
  }

  bool _clearing = false;
  bool get _canClear => !_clearing && !generating && !desk.busy(agent.id);

  Future<void> _stopSharing() async {
    if (!_canClear ||
        !await ConfirmDeleteDialog.show(
          context,
          title: L10n.t('stopSharing'),
          content: L10n.t('stopSharingHint'),
        )) {
      return;
    }
    if (!mounted || !_canClear) return;
    setState(() => _clearing = true);
    try {
      await notebook.stopSharing();
    } catch (_) {
      if (mounted) CenterToast.error(context, L10n.t('operationStorageError'));
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  Future<void> _clear() async {
    if (!_canClear) return;
    if (!await ConfirmDeleteDialog.show(
      context,
      title: L10n.t('memoryClear'),
      content: L10n.t('memoryClearHint'),
    )) {
      return;
    }
    if (!mounted || !_canClear) return;
    setState(() => _clearing = true);
    try {
      await desk.clearMemory(agent.id);
      if (mounted) _filter('');
    } catch (_) {
      if (mounted) CenterToast.error(context, L10n.t('operationStorageError'));
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  String _period(int days) => days == 0
      ? L10n.t('activityAllTime')
      : L10n.t('incomeReviewDays').replaceAll('{days}', _count(days));
  Widget _header(MemoryReview v) {
    final peak = v.bins.fold(1, (int a, int b) => a > b ? a : b);
    Widget metric(String label, int value, TextAlign alignment) => Expanded(
      child: Column(
        spacing: AppLayout.listItemGap,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('$value', textAlign: alignment, style: TextStyles.headline),
          Text(L10n.t(label), textAlign: alignment, style: _ExploreText.detail),
        ],
      ),
    );

    return DetailPanel(
      children: [
        _sectionHeading(
          Icons.smart_toy_outlined,
          agent.name,
          trailing: Text(_period(v.days), style: _ExploreText.detail),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            metric('memoryCurrent', v.current, TextAlign.start),
            if (v.days > 0)
              metric('memoryPrevious', v.previous, TextAlign.center),
            metric('memoryCorrections', v.revisions, TextAlign.end),
          ],
        ),
        if (v.days > 0) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final n in v.bins)
                Expanded(
                  child: Container(
                    height: 3 + 36 * n / peak,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      color: n == 0
                          ? AppColors.border
                          : AppColors.accent.withValues(
                              alpha: 0.55 + 0.45 * n / peak,
                            ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppFormSpacing.label),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final date in [
                v.boundary,
                v.boundary.add(Duration(days: v.days)),
              ])
                Text(AppDateTime.date(date), style: _ExploreText.detail),
            ],
          ),
        ],
        if (v.sinceReport != null) ...[
          const AppDivider(),
          Text(
            '${L10n.t("memorySince")}   +${v.sinceReport}',
            style: TextStyles.body13Bold.copyWith(color: AppColors.accent),
          ),
        ],
      ],
    );
  }

  Widget _body(MemoryReview v) {
    final selected = v.tracking
        .where((w) => w.term.toLowerCase() == term.toLowerCase())
        .firstOrNull;
    final last = journal.reports
        .where(
          (r) =>
              r.review?.days == v.days &&
              r.claims.isNotEmpty &&
              r.topic == term.toLowerCase(),
        )
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (term.isNotEmpty || v.tracking.isNotEmpty)
          Wrap(
            spacing: AppLayout.sectionGap,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (term.isNotEmpty)
                TextButton.icon(
                  onPressed: () => _follow(selected == null ? v.cursor : null),
                  icon: Icon(
                    selected == null
                        ? Icons.bookmark_add_outlined
                        : Icons.bookmark_remove_outlined,
                    size: 18,
                  ),
                  label: Text(
                    L10n.t(selected == null ? 'memoryTrack' : 'memoryStop'),
                  ),
                ),
              for (final watch in v.tracking)
                appChoiceChip(
                  label: Text(
                    '${watch.term}${watch.unread == 0 ? "" : "  +${watch.unread}"}',
                    overflow: TextOverflow.ellipsis,
                  ),
                  selected: watch == selected,
                  onSelected: (on) => _filter(on ? watch.term : ''),
                ),
              if (selected != null && selected.unread > 0)
                TextButton(
                  onPressed: () => _follow(v.cursor),
                  child: Text(L10n.t('memoryRead')),
                ),
            ],
          ),
        _gap,
        _header(v),
        if (agent.notes.any((n) => n.remember) ||
            journal.reports.any((r) => r.feedback?.shared == true))
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: _canClear ? _stopSharing : null,
              icon: const Icon(Icons.lock_outline, size: 16),
              label: Text(L10n.t('stopSharing')),
            ),
          ),

        _gap,
        if (last != null) ...[
          _options([
            appOptionTile(
              leading: Icon(
                Icons.description_outlined,
                color: AppColors.accent,
              ),
              title: Text(L10n.t('memoryLast'), style: _ExploreText.title),
              subtitle: _tileDetail(
                Text(
                  (last.locale == L10n.currentLocale.toLanguageTag()
                          ? last.claims.firstOrNull?.text
                          : null) ??
                      _summary(last),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              trailing: _disclosure,
              onTap: () => _report(last),
            ),
          ]),
          _gap,
        ],
        if (task case final job?
            when job.kind == ReportKind.trend &&
                (!job.running ||
                    v.packet.isEmpty ||
                    agent.profile.service == ModelService.rules))
          _taskStatus(job),
        if ((!generating || task?.kind == ReportKind.trend) &&
            v.packet.isNotEmpty &&
            agent.profile.service != ModelService.rules)
          DetailPanel(
            children: [
              _ReportButton(
                action: _ReportAction.review,
                progress: task?.kind == ReportKind.trend && task!.running
                    ? _taskStatus(task!)
                    : null,
                inputs: _ReportInputs(
                  agent: agent,
                  journal: journal,
                  items: v.packet,
                  view: v,
                  desk: desk,
                  open: (r) => _report(r, reused: true),
                  topic: term,
                  days: v.days,
                ),
                retryAt: task?.kind == ReportKind.trend
                    ? task?.failure?.retryAt
                    : null,
                history: _historyAction(_ReportType.trend),
                onPressed: () => _generate(
                  v.packet,
                  review: ReportReview(v),
                  topic: term,
                  boundary: v.days == 0 ? null : v.boundary,
                ),
              ),
            ],
          ),
        _gap,
        _sectionHeading(
          Icons.timeline_rounded,
          L10n.t('memoryTimeline'),
          trailing: _sectionAction(
            Icons.delete_outline,
            L10n.t('memoryClear'),
            _canClear ? _clear : null,
            key: const ValueKey('clear-research-memory'),
            color: AppColors.danger,
            size: _sectionIconSize,
          ),
        ),
        _gap,
        _ReportLinkTabs(
          value: linkFilter,
          total: v.current,
          linked: v.linked,
          onChanged: (value) {
            linkFilter = value;
            limit = 30;
            _refresh();
          },
        ),
        if (v.entries.isNotEmpty) ...[
          _gap,
          _options([
            for (final row in v.entries)
              appOptionTile(
                title: Text(
                  row.event.fact,
                  style: _ExploreText.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: _tileDetail(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppLayout.listItemGap,
                    children: [
                      Text(
                        [
                          if (selected != null &&
                              row.sequence > selected.cursor)
                            '●',
                          row.event.source.host,
                          ?_relatedReports(counts[row.event.id]),
                          if (row.corrected) L10n.t('exploreRevised'),
                        ].join(' · '),
                        style: _ExploreText.detail,
                      ),
                      _publishedAt(row.event),
                    ],
                  ),
                ),
                trailing: _disclosure,
                onTap: () => _showEvidence(row.event),
              ),
          ]),
        ],
        if (linkFilter.count(v.current, v.linked) > v.entries.length)
          TextButton(
            onPressed: () {
              limit += 30;
              _refresh();
            },
            child: Text(L10n.t('profitExpand')),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => _frame(
    context,
    L10n.t('memoryTitle'),
    FutureBuilder<MemoryReview>(
      future: result,
      builder: (_, snap) {
        final loading =
            snap.connectionState != ConnectionState.done &&
            (!snap.hasData || _searching);
        final empty = snap.data?.entries.isEmpty ?? true;
        return CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: empty || loading
                  ? _pagePadding.copyWith(bottom: 0)
                  : _pagePadding,
              sliver: SliverList.list(
                children: [
                  TextField(
                    style: TextStyles.inputText,
                    controller: search,
                    textInputAction: TextInputAction.search,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: _searchDecoration(
                      context,
                      L10n.t('memorySearch'),
                      search.text.isEmpty ? null : () => _filter(''),
                    ),
                    maxLength: 120,
                    buildCounter: (
                      context, {
                      required currentLength,
                      required isFocused,
                      required maxLength,
                    }) => null,
                    onChanged: (s) {
                      debounce?.cancel();
                      debounce = Timer(
                        const Duration(milliseconds: 280),
                        () => _filter(s),
                      );
                      setState(() {});
                    },
                    onSubmitted: _filter,
                  ),
                  _gap,
                  _ExploreFilterTabs<int>(
                    prefix: 'memory-range',
                    options: const [
                      0,
                      7,
                      30,
                      ResearchLimits.defaultTrendDays,
                      365,
                    ],
                    value: range,
                    label: (n) => n == 0
                        ? L10n.t('activityAll')
                        : L10n.currentLang.startsWith('zh')
                        ? '${_count(n)}天'
                        : '${_count(n)}d',
                    onChanged: (n) {
                      range = n;
                      limit = 30;
                      _refresh();
                    },
                  ),
                  if (!loading && snap.hasData)
                    // Keep the list in place while SQLite updates the selection.
                    IgnorePointer(
                      ignoring: snap.connectionState != ConnectionState.done,
                      child: _body(snap.requireData),
                    ),
                ],
              ),
            ),
            if (loading)
              const SliverEmptyState(child: SearchLoadingIndicator())
            else if (snap.hasError)
              SliverEmptyState(
                child: TextButton(
                  onPressed: _refresh,
                  child: Text(L10n.t('activityRetry')),
                ),
              )
            else if (empty)
              SliverEmptyState(
                child: EmptyStateWidget(
                  icon: Icons.article_outlined,
                  title: L10n.t('exploreEmptyFeed'),
                ),
              ),
          ],
        );
      },
    ),
  );
}
