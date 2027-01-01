part of 'explore_page.dart';

// Use the same listing identity in saved reports and the stock picker.
// A null result lets the picker fetch missing names, never the report reader.
String? _knownStockName(
  ResearchStock stock,
  String? held,
  Map<String, CompanyAgent> companies,
) {
  if (held != null && held.trim().isNotEmpty) return held;
  final company = companies[CompanySources.issuerListing(stock)];
  if (company != null) return company.displayName;
  if (usesEnglishStockNames && stock.alias.trim().isEmpty) {
    return StockNameService.instance.cachedEnglishName(stock.id);
  }
  return localizedStockName(stock.name, stock.alias);
}

class _StockLine extends StatelessWidget {
  const _StockLine(
    this.stock,
    this.holdingName,
    this.companies,
    this.action, {
    this.market,
  });
  final String? market;
  final ResearchStock stock;
  final String? Function(ResearchStock)? holdingName;
  final Map<String, CompanyAgent> companies;
  final Widget action;
  @override
  Widget build(BuildContext context) {
    final held = holdingName?.call(stock);
    final name = _knownStockName(stock, held, companies);
    return Row(
      children: [
        Expanded(
          child: Column(
            spacing: AppLayout.listItemGap,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppLayout.sectionGap,
                children: [
                  Text(stock.code, style: _ExploreText.title),
                  if (market != null)
                    Text(
                      MarketUtil.marketLabel(market!),
                      style: _ExploreText.detail,
                    ),
                  if (held != null)
                    SensitiveText(
                      L10n.t('heldScope'),
                      style: TextStyles.body13Bold.copyWith(
                        color: AppColors.accent,
                      ),
                    ),
                ],
              ),
              if (name == null)
                _EnglishStockName(
                  stock,
                  market,
                  key: ValueKey((stock.id, stock.name, market)),
                )
              else
                Text(name, style: _ExploreText.detail),
            ],
          ),
        ),
        action,
      ],
    );
  }
}

// Only rows built by the list request missing names. Use the stock page's
// exchange checks, request coalescing, cache and rate limits.
class _EnglishStockName extends StatefulWidget {
  const _EnglishStockName(this.stock, this.market, {required super.key});
  final ResearchStock stock;
  final String? market;

  @override
  State<_EnglishStockName> createState() => _EnglishStockNameState();
}

class _EnglishStockNameState extends State<_EnglishStockName> {
  late final listing = StockSearchResult(
    secid: widget.stock.id,
    code: widget.stock.code,
    name: widget.stock.name,
    market: widget.market ?? _market(widget.stock),
  );
  late final result = StockNameService.instance.resolve(listing);

  String _market(ResearchStock stock) {
    final region = CompanySources.listing(stock)?.split(':').first;
    return switch (region) {
      'US' => MarketUtil.marketFromProvider(
        MarketUtil.searchMarketUS,
        secid: stock.id,
      ),
      'CN' => MarketUtil.marketFromProvider(
        MarketUtil.searchMarketCN,
        secid: stock.id,
      ),
      'HK' => MarketUtil.exchangeHK,
      'JP' => MarketUtil.exchangeJPX,
      'KR' => MarketUtil.exchangeKRX,
      'UK' => MarketUtil.exchangeLSE,
      _ => '',
    };
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<StockSearchResult>(
    future: result,
    builder: (_, snapshot) => Text(
      StockNameService.instance.searchLabel(
        snapshot.data ?? listing,
        finished: snapshot.connectionState == ConnectionState.done,
      ),
      style: _ExploreText.detail,
    ),
  );
}

class _ResearchPicker extends StatefulWidget {
  const _ResearchPicker(this.initial, this.holdingName, this.companies);
  final List<ResearchStock> initial;
  final String? Function(ResearchStock)? holdingName;
  final Map<String, CompanyAgent> companies;
  @override
  State<_ResearchPicker> createState() => _ResearchPickerState();
}

class _ResearchPickerState extends State<_ResearchPicker> {
  late final chosen = {for (final s in widget.initial) s.id: s};
  List<ResearchStock> results = [];
  final markets = <String, String>{};
  Timer? delay;
  int generation = 0;
  bool loading = false, searching = false;
  String? errorText;
  String last = '';

  @override
  void initState() {
    super.initState();
    L10n.notifier.addListener(_languageChanged);
  }

  void _languageChanged() => setState(() {});

  void search(String value) {
    delay?.cancel();
    final q = value.trim(), ticket = ++generation;
    last = q;
    setState(() {
      loading = searching = q.isNotEmpty;
      errorText = null;
      results = [];
    });
    if (q.isEmpty) return;
    delay = Timer(const Duration(milliseconds: 350), () async {
      try {
        final hits = await StockSearchService().searchStocks(
          q,
          reportErrors: true,
        );
        if (!mounted || ticket != generation) return;
        setState(() {
          loading = false;
          for (final h in hits) {
            markets[h.secid] = h.market;
          }
          results = [
            for (final h in hits)
              ResearchStock(
                h.secid,
                h.code,
                h.originalName,
                h.englishName ?? '',
              ),
          ];
        });
      } catch (e) {
        if (mounted && ticket == generation) {
          setState(() {
            loading = false;
            errorText = e is StockLookupFailure
                ? (e.status == 429
                      ? L10n.t('searchRateLimitShort')
                      : L10n.t('searchFailed'))
                : _problem(e);
          });
        }
      }
    });
  }

  @override
  void dispose() {
    L10n.notifier.removeListener(_languageChanged);
    delay?.cancel();
    super.dispose();
  }

  Widget _results() {
    if (loading) return const SearchLoadingIndicator();
    final list = searching ? results : chosen.values.toList();
    if (list.isEmpty) {
      return CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverEmptyState(
            footer: errorText == null
                ? null
                : TextButton(
                    onPressed: () => search(last),
                    child: Text(L10n.t('analysisRetry')),
                  ),
            child: EmptyStateWidget(
              icon: searching
                  ? Icons.search_off_outlined
                  : Icons.search_outlined,
              title:
                  errorText ??
                  L10n.t(searching ? 'searchNotFound' : 'searchInitHint'),
            ),
          ),
        ],
      );
    }
    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: list.length,
      itemBuilder: (_, index) {
        final s = list[index];
        final disabled =
            !chosen.containsKey(s.id) &&
            chosen.length >= ResearchLimits.maxStocks;
        void toggle() => setState(() {
          if (chosen.remove(s.id) == null &&
              chosen.length < ResearchLimits.maxStocks) {
            chosen[s.id] = s;
          }
        });
        return appPressTile(
          onTap: disabled ? null : toggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppLayout.sectionGap),
            child: _StockLine(
              s,
              widget.holdingName,
              widget.companies,
              market: markets[s.id],
              Checkbox(
                value: chosen.containsKey(s.id),
                onChanged: disabled ? null : (_) => toggle(),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return _frame(
      context,
      L10n.t('researchStocks'),
      Padding(
        padding: _pagePadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SearchInput(L10n.t('searchHint'), search, autofocus: true),
            _gap,
            Expanded(child: _results()),
            _gap,
            AppActionButton(
              text:
                  '${L10n.t("btnSave")} · ${_selectionCount(chosen.length, ResearchLimits.maxStocks)}',
              onTap: chosen.length > ResearchLimits.maxStocks
                  ? null
                  : () => Navigator.pop(context, chosen.values.toList()),
            ),
          ],
        ),
      ),
    );
  }
}
