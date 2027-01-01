part of 'explore_page.dart';

String _selectionCount(int count, int maximum) {
  final format = NumberFormat.decimalPattern(L10n.intlLocale);
  return '${format.format(count)} / ${format.format(maximum)}';
}

class _FeedPicker extends StatefulWidget {
  const _FeedPicker(this.saved, {required this.inLibrary, this.linked});
  final Set<String> inLibrary;
  final List<String>? linked;
  final Map<String, FeedSpec> saved;
  @override
  State<_FeedPicker> createState() => _FeedPickerState();
}

class _FeedPickerState extends State<_FeedPicker> {
  final catalog = CatalogFeed.load();
  final selected = <FeedSpec>{};
  String query = '', market = '';
  ResearchBranch? group;
  (String, String)? filter;
  List<CatalogFeed> matches = const [];
  final counts = <ResearchBranch, int>{};

  @override
  Widget build(BuildContext context) => _frame(
    context,
    L10n.t('sourceCatalog'),
    FutureBuilder<List<CatalogFeed>>(
      future: catalog,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return EmptyStateWidget(
            icon: Icons.error_outline,
            title: L10n.t('exploreFailure'),
          );
        }
        if (!snapshot.hasData) {
          return const SearchLoadingIndicator();
        }
        if (filter != (market, query)) {
          filter = (market, query);
          final terms = query.toLowerCase().split(RegExp(r'\s+'));
          matches = snapshot.requireData
              .where((f) => f.matches(market, terms))
              .toList();
          counts.clear();
          for (final item in matches) {
            counts.update(item.source.branch, (n) => n + 1, ifAbsent: () => 1);
          }
        }
        final results = matches
            .where((f) => group == null || f.source.branch == group)
            .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: _searchPadding,
              child: Column(
                spacing: AppLayout.sectionGap,
                children: [
                  _SearchInput(
                    MaterialLocalizations.of(context).searchFieldLabel,
                    (s) => setState(() => query = s.trim()),
                    fieldKey: const ValueKey('feed-search'),
                  ),
                  Row(
                    spacing: AppLayout.sectionGap,
                    children: [
                      Expanded(
                        child: AppFilterDropdown<String>(
                          key: const ValueKey('feed-market'),
                          value: market,
                          items: [
                            for (final m in ['', ...MarketUtil.searchMarkets])
                              DropdownMenuItem(
                                value: m,
                                child: Text(
                                  m.isEmpty
                                      ? L10n.t('dividendAllMarkets')
                                      : MarketUtil.marketLabel(m),
                                ),
                              ),
                          ],
                          onChanged: (m) => setState(() => market = m ?? ''),
                        ),
                      ),
                      Expanded(
                        child: AppFilterDropdown<ResearchBranch>(
                          key: const ValueKey('feed-category'),
                          value: group,
                          items: [
                            for (final category in <ResearchBranch?>[
                              null,
                              ...ResearchBranch.values,
                            ])
                              DropdownMenuItem<ResearchBranch>(
                                value: category,
                                child: Text(
                                  '${L10n.t(category?.label ?? "activityAll")} · ${_count(category == null ? matches.length : counts[category] ?? 0)}',
                                ),
                              ),
                          ],
                          onChanged: (value) => setState(() => group = value),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: results.isEmpty
                  ? _noMatches()
                  : ListView.builder(
                      key: ValueKey((group, market, query)),
                      itemCount: results.length,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemBuilder: (_, i) {
                        final item = results[i];
                        final url = ResearchPlan.canonicalFeedUrl(
                          item.source.address,
                        );
                        final saved = widget.saved[url];
                        final f = widget.linked == null
                            ? item.source
                            : saved ?? item.source;
                        final inLibrary = widget.inLibrary.contains(url);
                        final full =
                            widget.linked != null &&
                            widget.linked!.length + selected.length >=
                                ResearchLimits.maxSources &&
                            !selected.contains(f);
                        final disabled =
                            widget.linked?.contains(url) ?? saved != null;
                        return appOptionTile(
                          key: ValueKey(f.address),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                          ),
                          title: Text(
                            StatisticLabels.source(
                              f.purpose.isEmpty
                                  ? item.source.purpose
                                  : f.purpose,
                              L10n.currentLang,
                            ),
                            style: _ExploreText.title,
                          ),
                          subtitle: _tileDetail(
                            Text(
                              [
                                if (widget.linked != null)
                                  L10n.t(
                                    inLibrary
                                        ? 'sourceInLibrary'
                                        : 'sourceNotInLibrary',
                                  ),
                                L10n.t(f.branch.label),
                                if (CompanySources.publisher(
                                      Uri.parse(f.address),
                                    )
                                    case final type?)
                                  L10n.t(type),
                                Uri.parse(f.address).host,
                              ].join(' · '),
                              style: _ExploreText.detail,
                            ),
                          ),
                          trailing:
                              disabled && widget.linked == null && !inLibrary
                              ? Icon(
                                  Icons.check_circle,
                                  color: AppColors.textSecondary,
                                )
                              : disabled
                              ? Text(
                                  L10n.t(
                                    widget.linked == null
                                        ? 'sourceInLibrary'
                                        : 'reportsLinked',
                                  ),
                                  style: _ExploreText.detail,
                                )
                              : Icon(
                                  selected.contains(f)
                                      ? Icons.check_circle
                                      : Icons.add_circle_outline,
                                  color: full
                                      ? AppColors.textSecondary
                                      : AppColors.accent,
                                ),
                          onTap: disabled || full
                              ? null
                              : () => setState(() {
                                  if (!selected.remove(f) &&
                                      (widget.linked == null ||
                                          widget.linked!.length +
                                                  selected.length <
                                              ResearchLimits.maxSources)) {
                                    selected.add(f);
                                  }
                                }),
                        );
                      },
                    ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: _pagePadding,
                child: AppActionButton(
                  key: const ValueKey('add-directory-feeds'),
                  text:
                      "${L10n.t('btnAdd')} · ${widget.linked == null ? selected.length : _selectionCount(widget.linked!.length + selected.length, ResearchLimits.maxSources)}",
                  onTap: selected.isEmpty
                      ? null
                      : () => Navigator.pop(context, selected),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
