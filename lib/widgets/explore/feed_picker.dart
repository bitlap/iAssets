part of 'explore_page.dart';

class _FeedPicker extends StatefulWidget {
  const _FeedPicker(
    this.saved, {
    required this.inLibrary,
    this.initialGroup,
    this.linked,
  });
  final Set<String> inLibrary;
  final ResearchBranch? initialGroup;
  final Set<String>? linked;
  final Map<String, FeedSpec> saved;
  @override
  State<_FeedPicker> createState() => _FeedPickerState();
}

class _FeedPickerState extends State<_FeedPicker> {
  final catalog = CatalogFeed.load();
  final selected = <FeedSpec>{};
  String query = '', market = '';
  late ResearchBranch? group = widget.initialGroup;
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
          return Center(child: Text(L10n.t('exploreFailure')));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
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
              padding: _searchPadding.copyWith(bottom: 0),
              child: Row(
                children: [
                  Expanded(
                    child: _SearchInput(
                      MaterialLocalizations.of(context).searchFieldLabel,
                      (s) => setState(() => query = s.trim()),
                      fieldKey: const ValueKey('feed-search'),
                    ),
                  ),
                  PopupMenuButton<String>(
                    key: const ValueKey('feed-market'),
                    initialValue: market,
                    onSelected: (s) => setState(() => market = s),
                    itemBuilder: (_) => [
                      for (final m in ['', ...MarketUtil.searchMarkets])
                        CheckedPopupMenuItem(
                          value: m,
                          checked: m == market,
                          child: Text(
                            m.isEmpty
                                ? L10n.t('dividendAllMarkets')
                                : MarketUtil.marketLabel(m),
                          ),
                        ),
                    ],
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: AppOptionSpacing.gap,
                        top: AppOptionSpacing.vertical,
                        bottom: AppOptionSpacing.vertical,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.public, size: 18),
                          const SizedBox(width: 4),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 95),
                            child: Text(
                              market.isEmpty
                                  ? L10n.t('dividendAllMarkets')
                                  : MarketUtil.marketLabel(market),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const Icon(Icons.expand_more, size: 16),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              key: const ValueKey('feed-category'),
              initialValue: group?.name ?? '',
              onSelected: (name) => setState(
                () => group = name.isEmpty
                    ? null
                    : ResearchBranch.values.byName(name),
              ),
              itemBuilder: (_) => [
                for (final category in <ResearchBranch?>[
                  null,
                  ...ResearchBranch.values,
                ])
                  CheckedPopupMenuItem(
                    value: category?.name ?? '',
                    checked: category == group,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(L10n.t(category?.label ?? 'activityAll')),
                        ),
                        Text(
                          '${category == null ? matches.length : counts[category] ?? 0}',
                          style: _ExploreText.detail,
                        ),
                      ],
                    ),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 13,
                ),
                child: Row(
                  children: [
                    const Icon(Icons.filter_list_rounded, size: 20),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        L10n.t(group?.label ?? 'activityAll'),
                        style: _ExploreText.title,
                      ),
                    ),
                    const Icon(Icons.expand_more, size: 18),
                    const SizedBox(width: 8),
                    Text('${results.length}', style: _ExploreText.detail),
                  ],
                ),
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
                        final saved = widget.saved[item.source.address];
                        final f = widget.linked == null
                            ? item.source
                            : saved ?? item.source;
                        final inLibrary = widget.inLibrary.contains(f.address);
                        final disabled =
                            widget.linked?.contains(f.address) ?? saved != null;
                        return appOptionTile(
                          key: ValueKey(f.address),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                          ),
                          title: Text(
                            f.purpose.isEmpty ? item.source.purpose : f.purpose,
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
                                  color: AppColors.accent,
                                ),
                          onTap: disabled
                              ? null
                              : () => setState(() {
                                  if (!selected.add(f)) selected.remove(f);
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
                  text: "${L10n.t('btnAdd')} · ${selected.length}",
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
