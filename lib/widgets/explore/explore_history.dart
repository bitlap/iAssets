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
  final Future<void> Function(ResearchReport) open;
  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  final search = TextEditingController();
  bool reviewed = false;
  late _ReportType filter = widget.initialFilter;
  @override
  void dispose() {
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
                  (!reviewed || r.feedback != null) &&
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
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      style: TextStyles.inputText,
                      key: const ValueKey('history-search'),
                      controller: search,
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: TextInputAction.search,
                      onChanged: (_) => setState(() {}),
                      decoration: _searchDecoration(
                        context,
                        L10n.t('historySearch'),
                        search.text.isEmpty
                            ? null
                            : () => setState(search.clear),
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('history-reviewed'),
                    tooltip: L10n.t('reportFeedback'),
                    isSelected: reviewed,
                    selectedIcon: Icon(Icons.star, color: AppColors.accent),
                    icon: Icon(
                      Icons.star_outline,
                      color: AppColors.textSecondary,
                    ),
                    onPressed: () => setState(() => reviewed = !reviewed),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: _pageInset),
              child: _reportTypeFilter(
                selected: filter,
                reports: matches,
                onChanged: (value) => setState(() => filter = value),
              ),
            ),
            Expanded(
              child: !widget.journal.reports.any((r) => r.claims.isNotEmpty)
                  ? _emptyResults(
                      icon: Icons.history,
                      title: L10n.t('profitNoData'),
                    )
                  : rows.isEmpty
                  ? _noMatches()
                  : ListView.separated(
                      primary: !widget.embedded,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: _pagePadding,
                      key: ValueKey((filter, reviewed, search.text)),
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => _gap,
                      itemBuilder: (_, index) {
                        final r = rows[index];
                        final feedback = r.feedback;
                        final count = r.linkedNotes(current).length;
                        return _options([
                          appOptionTile(
                            title: Text(
                              r.claims.first.text,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: _ExploreText.title,
                            ),
                            subtitle: _tileDetail(
                              Column(
                                spacing: AppLayout.listItemGap,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    [
                                      if (_ReportType.of(r) == _ReportType.news)
                                        L10n.t('reportNews'),
                                      widget.scope(r),
                                      if (count > 0)
                                        "${L10n.t('exploreNotes')} × $count",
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
                              await widget.open(r);
                              if (mounted) setState(() {});
                            },
                          ),
                        ]);
                      },
                    ),
            ),
          ],
        );
      },
    );
    if (!widget.embedded) return _frame(context, title, body);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: _searchPadding,
          child: _sectionHeading(Icons.history, title),
        ),
        Expanded(child: body),
      ],
    );
  }
}

class _FeedbackPanel extends StatefulWidget {
  const _FeedbackPanel(this.desk, this.agent, this.report);
  final ResearchDesk desk;
  final ResearchAgent agent;
  final ResearchReport report;
  @override
  State<_FeedbackPanel> createState() => _FeedbackPanelState();
}

class _FeedbackPanelState extends State<_FeedbackPanel>
    with AutomaticKeepAliveClientMixin {
  ReportFeedback? get saved => widget.report.feedback;
  late final comment = TextEditingController(text: saved?.comment);
  late int rating = saved?.rating ?? 0;
  late bool remember = saved?.sharedWith(widget.agent.profile) ?? false;
  bool busy = false;
  @override
  bool get wantKeepAlive => true;
  @override
  void dispose() {
    comment.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy) return;
    setState(() => busy = true);
    final text = comment.text.trim();
    final value = rating == 0 && text.isEmpty
        ? null
        : ReportFeedback(
            rating: rating,
            comment: text,
            updated: DateTime.now(),
            rememberFor: remember ? widget.agent.profile : null,
          );
    try {
      await widget.desk.setFeedback(widget.agent.id, widget.report, value);
      if (mounted) {
        FocusScope.of(context).unfocus();
        if (value == null) remember = false;
        CenterToast.success(context, L10n.t('operationCompleted'));
      }
    } catch (_) {
      if (mounted) {
        CenterToast.warning(context, L10n.t('operationStorageError'));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final profile = widget.agent.profile;
    final empty = rating == 0 && comment.text.trim().isEmpty;
    final dirty =
        rating != (saved?.rating ?? 0) ||
        comment.text.trim() != (saved?.comment ?? '') ||
        (!empty && remember != (saved?.sharedWith(profile) ?? false));
    return DetailPanel(
      children: [
        _sectionHeading(
          Icons.rate_review_outlined,
          L10n.t('reportFeedback'),
          trailing: TextButton(
            key: const ValueKey('save-feedback'),
            onPressed: busy || !dirty ? null : save,
            child: Text(
              L10n.t(empty && saved != null ? 'clearInstitution' : 'btnSave'),
            ),
          ),
        ),
        Wrap(
          children: [
            for (int i = 1; i <= 5; i++)
              IconButton(
                key: ValueKey('rating-$i'),
                tooltip: '$i / 5',
                onPressed: busy
                    ? null
                    : () => setState(() => rating = rating == i ? 0 : i),
                color: i <= rating ? AppColors.warningText : AppColors.accent,
                icon: Icon(
                  i <= rating ? Icons.star_rounded : Icons.star_outline_rounded,
                  size: 29,
                ),
              ),
          ],
        ),
        TextField(
          style: TextStyles.inputText,
          key: const ValueKey('report-comment'),
          controller: comment,
          enabled: !busy,
          enableSuggestions: false,
          autocorrect: false,
          maxLength: 500,
          minLines: 2,
          maxLines: 5,
          decoration: appInputDecoration().copyWith(
            hintText: L10n.t('reportComment'),
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (profile.service != ModelService.rules)
          Row(
            children: [
              Expanded(
                child: Text(
                  L10n.t('rememberFeedback'),
                  style: _ExploreText.detail,
                ),
              ),
              Switch.adaptive(
                key: const ValueKey('remember-feedback'),
                value: remember && !empty,
                onChanged: busy || empty
                    ? null
                    : (v) => setState(() => remember = v),
              ),
            ],
          ),
      ],
    );
  }
}
