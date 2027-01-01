part of 'explore_page.dart';

class _DiscoverFeeds extends StatefulWidget {
  const _DiscoverFeeds(this.stocks, this.existing, this.protocols, this.linked);
  final int linked;
  final FeedProtocols protocols;
  final List<ResearchStock> stocks;
  final Set<String> existing;

  @override
  State<_DiscoverFeeds> createState() => _DiscoverFeedsState();
}

class _DiscoverFeedsState extends State<_DiscoverFeeds> {
  late final service = FeedDiscovery(protocols: widget.protocols);
  final address = TextEditingController();
  final chosen = <FeedSpec>{};
  List<FeedSpec> results = const [];
  ResearchStock? stock;
  bool busy = false;
  String? message;
  ResearchFailure? failure;

  @override
  void dispose() {
    service.close();
    address.dispose();
    super.dispose();
  }

  void clearResults() {
    message = null;
    failure = null;
    results = const [];
    chosen.clear();
  }

  Future<void> run(ResearchStock? lookup) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      clearResults();
      if (lookup != null) {
        stock = lookup;
        address.clear();
      }
    });
    try {
      if (lookup != null) {
        final url = await service.website(lookup);
        if (!mounted) return;
        if (url == null) {
          message = 'discoveryUnavailable';
        } else {
          address.text = url.toString();
          if (!FeedDiscovery.allowed(url)) message = 'discoveryUnavailable';
        }
      } else {
        final url = Uri.tryParse(address.text.trim());
        if (url == null || !FeedDiscovery.allowed(url)) {
          message = 'discoveryUnavailable';
          return;
        }
        results = await service.discover(url, widget.existing);
        if (results.isEmpty) message = 'noNewFeeds';
      }
    } catch (error) {
      failure = ResearchFailure.from(error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _frame(
    context,
    L10n.t('discoverFeeds'),
    CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: results.isEmpty
              ? _pagePadding.copyWith(bottom: 0)
              : _pagePadding,
          sliver: SliverList.list(
            children: [
              DetailPanel(
                children: [
                  _sectionHeading(Icons.language, L10n.t('researchStocks')),
                  _explanation('discoveryHint'),
                  Wrap(
                    spacing: AppLayout.sectionGap,
                    runSpacing: AppLayout.listItemGap,
                    children: [
                      for (final s in widget.stocks)
                        appChoiceChip(
                          embedded: true,
                          key: ValueKey('lookup-${s.id}'),
                          label: Text(s.code),
                          selected: stock == s,
                          onSelected: busy ? null : (_) => run(s),
                        ),
                    ],
                  ),
                  TextField(
                    style: TextStyles.inputText,
                    key: const ValueKey('discovery-url'),
                    controller: address,
                    enabled: !busy,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    enableSuggestions: false,
                    minLines: 1,
                    maxLines: 3,
                    decoration: appInputDecoration().copyWith(
                      hintText: 'https://…',
                    ),
                    onChanged: (_) => setState(() {
                      stock = null;
                      clearResults();
                    }),
                  ),
                  Text(widget.protocols.label, style: _ExploreText.detail),
                  AppActionButton(
                    key: const ValueKey('scan-site'),
                    text: L10n.t('scanSite'),
                    onTap: busy || address.text.trim().isEmpty
                        ? null
                        : () => run(null),
                  ),
                ],
              ),
              if (results.isNotEmpty) ...[
                _gap,
                _options([
                  for (final feed in results)
                    appOptionTile(
                      title: Text(feed.purpose, style: _ExploreText.title),
                      subtitle: _tileDetail(
                        Text(feed.address, style: _ExploreText.detail),
                      ),
                      trailing: _sourceSelection(chosen.contains(feed)),
                      onTap:
                          !chosen.contains(feed) &&
                              widget.linked + chosen.length >=
                                  ResearchLimits.maxSources
                          ? null
                          : () => setState(() {
                              if (!chosen.remove(feed) &&
                                  widget.linked + chosen.length <
                                      ResearchLimits.maxSources) {
                                chosen.add(feed);
                              }
                            }),
                    ),
                ]),
                _gap,
                AppActionButton(
                  text:
                      "${L10n.t('btnAdd')} · ${_selectionCount(widget.linked + chosen.length, ResearchLimits.maxSources)}",
                  onTap: chosen.isEmpty
                      ? null
                      : () => Navigator.pop(context, chosen),
                ),
              ],
            ],
          ),
        ),
        if (busy)
          const SliverEmptyState(child: SearchLoadingIndicator())
        else if (failure != null || message != null)
          SliverEmptyState(
            child: EmptyStateWidget(
              icon: failure == null
                  ? Icons.search_off_outlined
                  : Icons.error_outline,
              title: failure == null
                  ? L10n.t(message!)
                  : _problem(failure!, persistent: true),
            ),
          ),
      ],
    ),
  );
}
