part of 'explore_page.dart';

/// The counts describe the bundled directory, never active subscriptions.
class _CatalogChoices extends StatefulWidget {
  const _CatalogChoices(this.open);
  final void Function([ResearchBranch? category]) open;
  @override
  State<_CatalogChoices> createState() => _CatalogChoicesState();
}

class _CatalogChoicesState extends State<_CatalogChoices> {
  final categories = CatalogFeed.load().then((feeds) {
    final counts = <ResearchBranch, int>{};
    for (final item in feeds) {
      counts.update(item.source.branch, (n) => n + 1, ifAbsent: () => 1);
    }
    return counts;
  });
  @override
  Widget build(BuildContext context) => FutureBuilder<Map<ResearchBranch, int>>(
    future: categories,
    builder: (context, snapshot) {
      final counts = snapshot.data;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          appOptionTile(
            key: const ValueKey('feed-catalog'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.search, color: AppColors.accent),
            title: Text(L10n.t('sourceCatalog'), style: TextStyles.bodyMedium),
            trailing: TextButton(
              onPressed: () => widget.open(),
              child: Text(
                [
                  L10n.t('activityAll'),
                  if (counts != null)
                    _count(counts.values.fold<int>(0, (a, b) => a + b)),
                ].join(' · '),
              ),
            ),
            onTap: () => widget.open(),
          ),
          if (counts != null)
            Wrap(
              spacing: AppLayout.sectionGap,
              runSpacing: AppLayout.listItemGap,
              children: [
                for (final b in ResearchBranch.values)
                  if (counts.containsKey(b))
                    appChoiceChip(
                      embedded: true,
                      key: ValueKey('catalog-${b.name}'),
                      label: Text(
                        '${L10n.t(b.label)} · ${_count(counts[b]!)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                      selected: false,
                      onSelected: (_) => widget.open(b),
                    ),
              ],
            ),
        ],
      );
    },
  );
}

class _FeedPicker extends StatefulWidget {
  const _FeedPicker(this.existing, {this.category});
  final ResearchBranch? category;
  final Set<String> existing;
  @override
  State<_FeedPicker> createState() => _FeedPickerState();
}

class _FeedPickerState extends State<_FeedPicker> {
  final catalog = CatalogFeed.load();
  final selected = <FeedSpec>{};
  String query = '', market = '';
  late ResearchBranch? group = widget.category;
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
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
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
                      padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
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
                          style: TextStyles.body13Grey,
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
                        style: TextStyles.bodyMedium,
                      ),
                    ),
                    const Icon(Icons.expand_more, size: 18),
                    const SizedBox(width: 8),
                    Text('${results.length}', style: TextStyles.body13Grey),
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
                        final item = results[i], f = item.source;
                        final added = widget.existing.contains(f.address);
                        return appOptionTile(
                          key: ValueKey(f.address),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                          ),
                          title: Text(f.purpose, style: TextStyles.bodyMedium),
                          subtitle: _tileDetail(
                            Text(
                              [
                                L10n.t(f.branch.label),
                                Uri.parse(f.address).host,
                              ].join(' · '),
                              style: TextStyles.body13Grey,
                            ),
                          ),
                          trailing: added
                              ? Text(
                                  L10n.t('btnAdded'),
                                  style: TextStyles.body13Grey,
                                )
                              : Icon(
                                  selected.contains(f)
                                      ? Icons.check_circle
                                      : Icons.add_circle_outline,
                                  color: AppColors.accent,
                                ),
                          onTap: added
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
