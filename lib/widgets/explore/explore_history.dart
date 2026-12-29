part of 'explore_page.dart';

enum _ReportType {
  all('activityAll'),
  combined('reportCombined'),
  news('reportNews'),
  trend('reportTrend');

  const _ReportType(this.label);
  final String label;

  static _ReportType of(ResearchReport report) => report.review != null
      ? trend
      : report.isCombined
      ? combined
      : news;

  bool matches(ResearchReport report) => this == all || this == of(report);
}

Widget _reportTypeFilter({
  required _ReportType selected,
  required Iterable<ResearchReport> reports,
  required ValueChanged<_ReportType> onChanged,
}) {
  final counts = <_ReportType, int>{};
  for (final report in reports) {
    counts.update(_ReportType.of(report), (n) => n + 1, ifAbsent: () => 1);
  }
  counts[_ReportType.all] = counts.values.fold(0, (sum, n) => sum + n);
  return _ExploreFilterTabs(
    prefix: 'report-type',
    options: _ReportType.values,
    value: selected,
    label: (type) => L10n.t(type.label),
    count: (type) => counts[type] ?? 0,
    onChanged: onChanged,
  );
}

class _History extends StatefulWidget {
  const _History(
    this.desk,
    this.journal,
    this.scope,
    this.open,
    this.notebook, {
    super.key,
    this.embedded = false,
    this.initialFilter = _ReportType.all,
  });
  final bool embedded;
  final _ReportType initialFilter;
  final _ReportNotebook notebook;
  final ResearchDesk desk;
  final Journal journal;
  final String Function(ResearchReport) scope;
  final Future<void> Function(ResearchReport, {BuildContext? origin}) open;
  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  final search = TextEditingController();
  late _ReportType filter = widget.initialFilter;
  final results = ScrollController(keepScrollOffset: false);

  void updateResults(VoidCallback change) {
    if (results.hasClients && results.offset != 0) results.jumpTo(0);
    setState(change);
  }

  @override
  void dispose() {
    results.dispose();
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = L10n.t('reportHistory');
    final body = ListenableBuilder(
      listenable: widget.desk,
      builder: (_, _) {
        final current = widget.notebook.read();
        final matches = widget.journal.reports
            .where(
              (r) =>
                  r.claims.isNotEmpty &&
                  (search.text.trim().isEmpty ||
                      r.matchesHistory(search.text, widget.scope(r)) ||
                      r
                          .linkedNotes(current)
                          .any(
                            (n) => n.text.toLowerCase().contains(
                              search.text.trim().toLowerCase(),
                            ),
                          )),
            )
            .toList();
        final rows = filter == _ReportType.all
            ? matches
            : matches.where(filter.matches).toList();
        return Column(
          children: [
            Padding(
              padding: _searchPadding.copyWith(
                top: widget.embedded ? 0 : AppLayout.sectionGap,
              ),
              child: TextField(
                style: TextStyles.inputText,
                key: const ValueKey('history-search'),
                controller: search,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.search,
                onChanged: (_) => updateResults(() {}),
                decoration: _searchDecoration(
                  context,
                  L10n.t('historySearch'),
                  search.text.isEmpty
                      ? null
                      : () => updateResults(search.clear),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: _pageInset),
              child: _reportTypeFilter(
                selected: filter,
                reports: matches,
                onChanged: (value) {
                  if (value != filter) updateResults(() => filter = value);
                },
              ),
            ),
            Expanded(
              child: CustomScrollView(
                controller: results,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  if (rows.isEmpty)
                    SliverEmptyState(
                      child: search.text.trim().isEmpty
                          ? EmptyStateWidget(
                              icon: Icons.history,
                              title: L10n.t('profitNoData'),
                            )
                          : EmptyStateWidget(
                              icon: Icons.search_off_outlined,
                              title: L10n.t('aiNoMatch'),
                            ),
                    )
                  else
                    SliverPadding(
                      padding: _pagePadding,
                      sliver: SliverList.separated(
                        key: ValueKey((filter, search.text)),
                        itemCount: rows.length,
                        separatorBuilder: (_, _) => _gap,
                        itemBuilder: (_, index) {
                          final r = rows[index];
                          final feedback = r.feedback;
                          final count = r.linkedNotes(current).length;
                          return _options([
                            appOptionTile(
                              title: _ReadingText(
                                widget.desk,
                                r.claims.first.text,
                                maxLines: 2,
                              ),
                              subtitle: _tileDetail(
                                Column(
                                  spacing: AppLayout.listItemGap,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      [
                                        if (_ReportType.of(r) ==
                                            _ReportType.news)
                                          L10n.t('reportNews'),
                                        widget.scope(r),
                                        if (count > 0)
                                          _countLabel('exploreNotes', count),
                                      ].join(' · '),
                                      style: _ExploreText.detail,
                                    ),
                                    Text(
                                      [
                                        r.model,
                                        if (r.locale !=
                                            L10n.currentLocale.toLanguageTag())
                                          r.locale,
                                      ].join(' · '),
                                      style: _ExploreText.detail,
                                    ),
                                    Text(
                                      AppDateTime.timestamp(r.time),
                                      style: _ExploreText.detail,
                                    ),
                                    if (feedback != null)
                                      Text(
                                        [
                                          if (feedback.rating > 0)
                                            '★' * feedback.rating,
                                          feedback.comment,
                                        ].join(' ').trim(),
                                        style: TextStyles.body13.copyWith(
                                          color: AppColors.accent,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                  ],
                                ),
                              ),
                              trailing: _disclosure,
                              onTap: () async {
                                FocusScope.of(context).unfocus();
                                await widget.open(r, origin: context);
                                if (mounted) setState(() {});
                              },
                            ),
                          ]);
                        },
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
    return _HeadlinePage(widget.desk, title, body, embedded: widget.embedded);
  }
}
