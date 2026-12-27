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
    with _ReportReader<_MemoryPage>, _Reporting<_MemoryPage> {
  @override
  _ReportNotebook get notebook => widget.notebook;
  @override
  ResearchAgent get agent => widget.agent;
  @override
  ResearchDesk get desk => widget.desk;
  final search = TextEditingController();
  int range = 90, limit = 30;
  String term = '';
  Timer? debounce;
  late Future<MemoryReview> result = _query();

  Future<MemoryReview> _query() =>
      desk.archive.review(agent, query: term, days: range, limit: limit);

  @override
  void initState() {
    super.initState();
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
    if (!desk.busy(agent.id)) _refresh();
  }

  void _refresh() {
    if (!mounted) return;
    final next = _query();
    setState(() {
      result = next;
    });
  }

  void _filter(String value) {
    debounce?.cancel();
    term = value.trim();
    if (search.text.trim() != term) search.text = term;
    limit = 30;
    _refresh();
  }

  Future<void> _follow(int? cursor) async {
    try {
      await desk.archive.follow(agent.id, term, cursor);
      _refresh();
    } catch (_) {
      if (mounted) CenterToast.error(context, L10n.t('operationStorageError'));
    }
  }

  Future<void> _clear() async {
    if (!await ConfirmDeleteDialog.show(
      context,
      title: L10n.t('memoryClear'),
      content: L10n.t('memoryClearHint'),
    )) {
      return;
    }
    try {
      await desk.clearMemory(agent.id);
      if (mounted) _filter('');
    } catch (_) {
      if (mounted) CenterToast.error(context, L10n.t('operationStorageError'));
    }
  }

  Future<void> _detail(MemoryEntry item) async {
    try {
      final rows = await desk.archive.versions(agent.id, item.event.id);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (ctx) => _frame(
            ctx,
            L10n.t('exploreNews'),
            ListenableBuilder(
              listenable: desk,
              builder: (_, _) => _evidenceDetails(item.event.id, rows),
            ),
          ),
        ),
      );
    } catch (_) {
      if (mounted) CenterToast.error(context, L10n.t('operationStorageError'));
    }
  }

  Widget _evidenceDetails(String id, List<MemoryEntry> versions) {
    final links = journal.citationsFor(id).toList();
    final revisions = {
      for (final (i, row) in versions.indexed) row.event: versions.length - i,
    };
    Widget article(MemoryEntry row) => DetailPanel(
      children: [
        Text(
          [
            if (versions.length > 1) 'v${revisions[row.event]}',
            AppDateTime.timestamp(row.event.publishedAt),
            L10n.t(row.event.branch.label),
          ].join(' · '),
          style: TextStyles.body13Grey,
        ),
        _sectionHeading(Icons.article_outlined, row.event.fact),
        if (row.body.isNotEmpty)
          SelectableText(row.body, style: TextStyles.bodyRegular),
        TextButton.icon(
          onPressed: () => _open(row.event),
          icon: const Icon(Icons.open_in_new, size: 17),
          label: Text(row.event.source.host),
        ),
      ],
    );
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: _pagePadding,
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverList.list(
                children: [
                  if (versions.isNotEmpty) ...[article(versions.first), _gap],
                  _sectionHeading(
                    Icons.link,
                    '${L10n.t("relatedReports")} · ${_count(links.length)}',
                  ),
                  _gap,
                  if (links.isEmpty)
                    Text(L10n.t('profitNoData'), style: TextStyles.body13Grey),
                ],
              ),
              SliverList.builder(
                itemCount: links.length,
                itemBuilder: (_, index) {
                  final link = links[index];
                  final report = link.report;
                  final revision = revisions[link.event];
                  return Padding(
                    padding: const EdgeInsets.only(
                      bottom: AppLayout.listItemGap,
                    ),
                    child: _options([
                      appOptionTile(
                        key: ValueKey('evidence-report-${report.key}'),
                        title: Text(
                          link.finding,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyles.bodyMedium,
                        ),
                        subtitle: Text(
                          [
                            if (report.sourceId != null) L10n.t('reportNews'),
                            scopeName(report),
                            AppDateTime.timestamp(report.time),
                            if (revision == null)
                              L10n.t('exploreRevised')
                            else if (versions.length > 1)
                              'v$revision',
                          ].join(' · '),
                          style: TextStyles.body13Grey,
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _report(report),
                      ),
                    ]),
                  );
                },
              ),
              SliverList.builder(
                itemCount: versions.skip(1).length,
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.only(top: AppLayout.sectionGap),
                  child: article(versions[i + 1]),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _period(int days) => days == 0
      ? L10n.t('activityAllTime')
      : L10n.t('incomeReviewDays').replaceAll('{days}', _count(days));
  Widget _header(MemoryReview v) {
    final peak = v.bins.fold(1, (int a, int b) => a > b ? a : b);
    final labels = {
      L10n.t('memoryCurrent'): v.current,
      if (v.days > 0) L10n.t('memoryPrevious'): v.previous,
      L10n.t('memoryCorrections'): v.revisions,
    };
    return DetailPanel(
      children: [
        _sectionHeading(
          Icons.smart_toy_outlined,
          agent.name,
          trailing: Text(_period(v.days), style: TextStyles.body13Grey),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final p in labels.entries)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${p.value}', style: TextStyles.headline),
                    Text(p.key, style: TextStyles.body13Grey),
                  ],
                ),
              ),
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
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final date in [
                v.boundary,
                v.boundary.add(Duration(days: v.days)),
              ])
                Text(AppDateTime.date(date), style: TextStyles.body13Grey),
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
        .where((r) => r.claims.isNotEmpty && r.topic == term.toLowerCase())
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
        _gap,
        if (last != null) ...[
          _options([
            appOptionTile(
              leading: Icon(
                Icons.description_outlined,
                color: AppColors.accent,
              ),
              title: Text(L10n.t('memoryLast')),
              subtitle: Text(
                (last.locale == L10n.currentLocale.toLanguageTag()
                        ? last.claims.firstOrNull?.text
                        : null) ??
                    _summary(last),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _report(last),
            ),
          ]),
          _gap,
        ],
        if (generating)
          _progress()
        else if (v.packet.isNotEmpty &&
            agent.profile.service != ModelService.rules)
          _ReportButton(
            review: true,
            loading: generating,
            onPressed: generating
                ? null
                : () => _generate(
                    v.packet,
                    review: ReportReview(v),
                    topic: term.toLowerCase(),
                    boundary: v.days == 0 ? null : v.boundary,
                  ),
          ),
        _gap,
        _sectionHeading(Icons.timeline_rounded, L10n.t('memoryTimeline')),
        _gap,
        if (v.entries.isEmpty)
          DetailPanel(
            children: [
              Text(L10n.t('exploreEmptyFeed'), style: TextStyles.bodyRegular),
            ],
          )
        else
          _options([
            for (final row in v.entries)
              appOptionTile(
                title: Text(
                  row.event.fact,
                  style: TextStyles.bodyMedium,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    if (selected != null && row.sequence > selected.cursor) '●',
                    AppDateTime.date(row.event.publishedAt),
                    row.event.source.host,
                    if (row.corrected) L10n.t('exploreRevised'),
                  ].join(' · '),
                  style: TextStyles.body13Grey,
                ),
                trailing: const Icon(Icons.chevron_right, size: 18),
                onTap: () => _detail(row),
              ),
          ]),
        if (v.current > v.entries.length)
          TextButton(
            onPressed: () {
              limit += 30;
              _refresh();
            },
            child: Text(L10n.t('profitExpand')),
          ),
        _gap,
        TextButton(
          onPressed: desk.busy(agent.id) ? null : _clear,
          child: Text(
            L10n.t('memoryClear'),
            style: TextStyle(color: AppColors.destructiveButton),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => _frame(
    context,
    L10n.t('memoryTitle'),
    ListView(
      padding: _pagePadding,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        TextField(
          controller: search,
          textInputAction: TextInputAction.search,
          enableSuggestions: false,
          autocorrect: false,
          decoration: appInputDecoration().copyWith(
            prefixIcon: const Icon(Icons.search),
            hintText: L10n.t('memorySearch'),
            suffixIcon: search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: MaterialLocalizations.of(context)
                        .clearButtonTooltip,
                    onPressed: () => _filter(''),
                    icon: const Icon(Icons.close),
                  ),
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
        const SizedBox(height: 6),
        Wrap(
          spacing: AppLayout.sectionGap,
          children: [
            for (final n in [7, 30, 90, 365, 0])
              appChoiceChip(
                label: Text(
                  n == 0
                      ? L10n.t('activityAll')
                      : L10n.currentLang.startsWith('zh')
                      ? '$n天'
                      : '${n}d',
                ),
                selected: range == n,
                onSelected: (_) {
                  range = n;
                  limit = 30;
                  _refresh();
                },
              ),
          ],
        ),
        FutureBuilder<MemoryReview>(
          future: result,
          builder: (_, snap) {
            if (snap.hasError) {
              return TextButton(
                onPressed: _refresh,
                child: Text(L10n.t('activityRetry')),
              );
            }
            if (!snap.hasData || snap.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.all(28),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return _body(snap.requireData);
          },
        ),
      ],
    ),
  );
}
