import '../common/app_borders.dart';
import '../common/action_sheet.dart';
import 'trade_entry_sheet.dart';
import 'dart:async';
import 'package:flutter/material.dart';

import '../../models/stock_model.dart';
import '../../l10n/l10n.dart';
import '../../models/stock_search_models.dart';
import '../../services/stock_search_service.dart';
import '../../services/stock_name_service.dart';
import '../../services/stock_quote_service.dart';
import '../../utils/center_toast.dart';
import '../../utils/currency_util.dart';
import '../../utils/logo_cacher.dart';
import '../../utils/stock_logo_urls.dart';
import '../../utils/stock_name.dart';
import '../../utils/market_util.dart';
import '../../config/app_config.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/form_sheet.dart';
import 'stock_style.dart';

/// 股票搜索弹窗 - 支持按名称/代码搜索多个市场
class SearchStockDialog extends StatefulWidget {
  /// 选中股票后的回调，返回新构建的 StockModel 和建仓操作记录
  final FutureOr<void> Function(StockModel stock, OperationRecord buyRecord)
  onStockAdded;

  /// 当前已持有的股票代码列表，用于去重
  final Set<String> existingSymbols;
  final bool Function()? canAddStock;
  final StockNameService? nameService;

  const SearchStockDialog({
    super.key,
    required this.onStockAdded,
    this.existingSymbols = const {},
    this.canAddStock,
    this.nameService,
  });

  @override
  State<SearchStockDialog> createState() => _SearchStockDialogState();
}

class _SearchStockDialogState extends State<SearchStockDialog> {
  final _controller = TextEditingController();
  final _searchService = StockSearchService();
  final _quoteService = StockQuoteService();
  final _focusNode = FocusNode();
  StockNameService get _names =>
      widget.nameService ?? StockNameService.instance;
  final _viewport = GlobalKey();
  final _rowKeys = <String, GlobalKey>{};
  final _attempted = <String>{};
  int? _resultsGeneration;
  int? _resolvingGeneration;
  bool _scanScheduled = false;

  List<StockSearchResult> _results = [];
  List<StockSearchResult> _allResults = []; // 全部搜索结果（过滤前）
  bool _isLoading = false;
  bool _hasSearched = false;
  String _errorMessage = '';
  Timer? _debounceTimer;
  int _searchGeneration = 0;
  String? _selectedMarket; // 按原始市场名称筛选，null 表示全部

  // 正在获取行情的股票（加载状态）
  final Set<String> _loadingQuotes = {};
  // 缓存行情数据
  final Map<String, StockQuote?> _quoteCache = {};
  // 行情获取失败的股票
  final Set<String> _failedQuotes = {};

  @override
  void initState() {
    super.initState();
    L10n.notifier.addListener(_onLanguageChanged);
    // 弹窗打开后自动聚焦搜索框
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    L10n.notifier.removeListener(_onLanguageChanged);
    _controller.dispose();
    _debounceTimer?.cancel();
    // 行情服务为单例，其他弹窗仍需使用，因此此处不释放服务。
    _focusNode.dispose();
    super.dispose();
  }

  /// 触发搜索（带防抖）
  void _onSearchChanged(String keyword) {
    _debounceTimer?.cancel();
    ++_searchGeneration;
    if (keyword.trim().isEmpty) {
      setState(() {
        _allResults = [];
        _results = [];
        _isLoading = false;
        _hasSearched = false;
        _errorMessage = '';
      });
      return;
    }
    _debounceTimer = Timer(
      const Duration(milliseconds: AppConfig.searchDebounceMs),
      () {
        _doSearch(keyword);
      },
    );
  }

  /// 执行搜索
  Future<void> _doSearch(String keyword) async {
    final generation = ++_searchGeneration;
    // 检查是否在冷却期
    final cooldownSecs = _searchService.cooldownRemainingSeconds;
    if (cooldownSecs > 0) {
      setState(() {
        _errorMessage = StockConfig.searchRateLimit.replaceAll(
          '{secs}',
          '$cooldownSecs',
        );
        _hasSearched = true;
        _isLoading = false;
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = '';
      _failedQuotes.clear();
      // 不清空缓存，保留已缓存的行情数据
    });

    try {
      final results = await _searchService.searchStocks(keyword);
      if (!mounted || generation != _searchGeneration) return;

      // 搜索后再次检查冷却状态
      if (_searchService.cooldownRemainingSeconds > 0 && results.isEmpty) {
        setState(() {
          _isLoading = false;
          _hasSearched = true;
          _errorMessage = StockConfig.searchRateLimitShort;
        });
        return;
      }

      setState(() {
        _resultsGeneration = generation;
        _attempted.clear();
        _rowKeys.clear();
        _allResults = results;
        _results = _applyMarketFilter(results);
        _isLoading = false;
        _hasSearched = true;
        if (_results.isEmpty) {
          _errorMessage = _selectedMarket != null
              ? StockConfig.searchNotFoundMarket.replaceAll(
                  '{market}',
                  MarketUtil.marketLabel(_selectedMarket!),
                )
              : StockConfig.searchNotFound;
        }
      });
      // 从服务缓存中恢复已有行情
      _restoreCachedQuotes();
    } catch (e) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _isLoading = false;
        _hasSearched = true;
        _errorMessage = StockConfig.searchFailed;
      });
    }
  }

  void _onLanguageChanged() {
    setState(() {
      if (!usesEnglishStockNames) _attempted.clear();
    });
  }

  // 内层列表按内容撑开，构建了行并不意味着它在外层视口中可见。
  void _scheduleVisibleNames() {
    if (!usesEnglishStockNames ||
        _resultsGeneration != _searchGeneration ||
        _resolvingGeneration == _searchGeneration ||
        _scanScheduled) {
      return;
    }
    _scanScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scanScheduled = false;
      if (mounted) unawaited(_resolveVisibleNames());
    });
  }

  Future<void> _resolveVisibleNames() async {
    final generation = _searchGeneration;
    if (_resultsGeneration != generation || !usesEnglishStockNames) {
      return;
    }
    final viewport = _viewport.currentContext?.findRenderObject() as RenderBox?;
    if (viewport == null || !viewport.hasSize) return;
    final visible = _results
        .where((stock) {
          if (_attempted.contains(stock.secid)) return false;
          final row =
              _rowKeys[stock.secid]?.currentContext?.findRenderObject()
                  as RenderBox?;
          if (row == null || !row.hasSize) return false;
          final top = row.localToGlobal(Offset.zero, ancestor: viewport).dy;
          return top < viewport.size.height && top + row.size.height > 0;
        })
        .take(StockNameService.maxConcurrent)
        .toList();
    if (visible.isEmpty) return;
    _resolvingGeneration = generation;
    _attempted.addAll(visible.map((stock) => stock.secid));
    final named = await Future.wait(visible.map(_names.resolve));
    if (!mounted || generation != _searchGeneration) return;
    _resolvingGeneration = null;
    final byId = {for (final stock in named) stock.secid: stock};
    setState(() {
      _allResults = [
        for (final stock in _allResults) byId[stock.secid] ?? stock,
      ];
      _results = _applyMarketFilter(_allResults);
    });
  }

  /// 添加股票到持仓列表
  Future<void> _addStock(StockSearchResult stock) async {
    if (widget.existingSymbols.contains(stock.code)) {
      CenterToast.warning(
        context,
        StockConfig.searchAlreadyExists.replaceAll('{code}', stock.code),
      );
      return;
    }

    final name = usesEnglishStockNames ? _names.resolve(stock) : null;
    // 先尝试从缓存获取行情，没有则实时获取
    StockQuote? quote = _quoteCache[stock.secid];
    if (quote == null) {
      setState(() => _loadingQuotes.add(stock.secid));
      final quotes = await _quoteService.getStockQuotesBatch([stock]);
      if (!mounted) return;
      setState(() => _loadingQuotes.remove(stock.secid));
      quote = quotes[stock.secid];
    }

    if (name != null && usesEnglishStockNames) {
      stock = await name.timeout(
        StockNameService.maxWaitAfterQuotes,
        onTimeout: () => stock,
      );
    }
    final defaultPrice = quote?.currentPrice ?? 0.0;

    // 弹出输入价格和股数的弹窗
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: appSheetAnimationStyle(context),
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _AddStockConfirmDialog(
        onSave: (result) async {
          final price = result['price'] as double;
          final shares = result['shares'] as double;
          final fee = result['fee'] as double? ?? 0.0;
          final totalValue = price * shares;

          final stockModel = StockModel(
            symbol: stock.code,
            companyName: stock.originalName,
            englishName: stock.englishName,
            currentPrice: defaultPrice > 0
                ? defaultPrice
                : price, // 优先使用真实价格，回退到用户输入
            shares: shares,
            totalValue: defaultPrice > 0
                ? defaultPrice * shares
                : totalValue, // 使用真实价格计算总金额
            profitLossPercent: 0.0, // 刚建仓，盈亏为0
            profitLossAmount: 0.0,
            isPositive: true,
            logoUrl: StockQuoteService.getLogoUrl(stock.code, stock.market),
            marketType: stock.market,
            changePercent: quote?.changePercent ?? 0.0,
            currency: result['currency'] as String,
            secid: stock.secid,
          );

          // 创建建仓操作记录
          final buyRecord = OperationRecord(
            date: DateTime.now(),
            type: StockConfig.opBuyType,
            description: '${StockConfig.opOpenPosition} ${stock.code}',
            action: TradeAction.open,
            amount: price,
            shares: shares,
            fee: fee,
          );

          if (widget.canAddStock?.call() == false) return;
          await widget.onStockAdded(stockModel, buyRecord);
          if (sheetContext.mounted) Navigator.pop(sheetContext);
          if (mounted) Navigator.pop(context);
        },
        stockCode: stock.code,
        stockName: stock.name,
        market: stock.market,
        defaultPrice: defaultPrice,
        currency:
            quote?.currency ?? CurrencyUtil.currencyForMarket(stock.market),
        canSelectCurrency: quote == null && MarketUtil.isUKMarket(stock.market),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _scheduleVisibleNames();
    return AppFormSheet(
      title: StockConfig.searchTitle,
      closeButtonOnRight: true,
      onClose: () => Navigator.pop(context),
      child: NotificationListener<Notification>(
        onNotification: (event) {
          if (event is ScrollNotification ||
              event is ScrollMetricsNotification) {
            _scheduleVisibleNames();
          }
          return false;
        },
        child: SingleChildScrollView(
          key: _viewport,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildSearchBar(),
              const AppDivider(height: 1),
              _buildResultsList(),
            ],
          ),
        ),
      ),
    );
  }

  /// 搜索栏
  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: AppColors.border,
                width: AppBorders.width,
              ),
            ),
            child: Row(
              children: [
                const SizedBox(width: 12),
                Icon(Icons.search, color: AppColors.textSecondary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    focusNode: _focusNode,
                    onChanged: _onSearchChanged,
                    style: TextStyles.listTileTitle,
                    decoration: InputDecoration(
                      hintText: StockConfig.searchHint,
                      hintStyle: TextStyles.hintText,
                      // 外层已有细线，所有状态都避免再叠一圈输入框描边。
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      errorBorder: InputBorder.none,
                      focusedErrorBorder: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                if (_controller.text.isNotEmpty)
                  IconButton(
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).clearButtonTooltip,
                    onPressed: () {
                      _controller.clear();
                      _debounceTimer?.cancel();
                      ++_searchGeneration;
                      _allResults = [];
                      setState(() {
                        _results = [];
                        _isLoading = false;
                        _hasSearched = false;
                        _errorMessage = '';
                      });
                    },
                    icon: Icon(
                      Icons.clear,
                      color: AppColors.textSecondary,
                      size: 18,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _buildTag(MarketUtil.searchAll, _selectedMarket == null),
              for (final market in MarketUtil.searchMarkets)
                _buildTag(market, _selectedMarket == market),
              if (_isLoading)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.accent,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTag(String market, bool isSelected) {
    return FilterPill(
      label: MarketUtil.marketLabel(market),
      selected: isSelected,
      borderColor: AppDivider.colorFor(Theme.brightnessOf(context)),
      color: market == MarketUtil.searchAll
          ? null
          : StockStyle.marketColor(market),
      onTap: () {
        setState(() {
          _selectedMarket = market == MarketUtil.searchAll ? null : market;
          _results = _applyMarketFilter(_allResults);
          _errorMessage = _selectedMarket == null
              ? StockConfig.searchNotFound
              : StockConfig.searchNotFoundMarket.replaceAll(
                  '{market}',
                  MarketUtil.marketLabel(_selectedMarket!),
                );
        });
      },
    );
  }

  /// 根据选中的市场筛选结果
  List<StockSearchResult> _applyMarketFilter(List<StockSearchResult> results) {
    if (_selectedMarket == null) return results;
    return results
        .where((s) => MarketUtil.matchesFilter(_selectedMarket, s.market))
        .toList();
  }

  /// 从服务缓存中恢复已有行情，并对未缓存的股票批量获取行情
  void _restoreCachedQuotes() {
    final needFetch = <StockSearchResult>[];
    for (final stock in _allResults) {
      if (!_quoteCache.containsKey(stock.secid)) {
        final cached = _quoteService.getCachedQuote(stock.secid);
        if (cached != null) {
          _quoteCache[stock.secid] = cached;
        } else {
          needFetch.add(stock);
        }
      }
    }
    if (needFetch.isEmpty) {
      // 全部命中缓存，直接结束加载并显示结果。
      setState(() => _isLoading = false);
    } else {
      _fetchQuotesBatch(needFetch);
    }
  }

  /// 批量获取股票行情并更新界面
  Future<void> _fetchQuotesBatch(List<StockSearchResult> stocks) async {
    setState(() {
      for (final stock in stocks) {
        _loadingQuotes.add(stock.secid);
      }
    });
    final quotes = await _quoteService.getStockQuotesBatch(stocks);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      for (final stock in stocks) {
        _loadingQuotes.remove(stock.secid);
        final quote = quotes[stock.secid];
        if (quote != null) {
          _quoteCache[stock.secid] = quote;
        } else {
          _failedQuotes.add(stock.secid);
        }
      }
    });
  }

  /// 搜索结果列表
  Widget _buildResultsList() {
    if (_isLoading && _results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: CircularProgressIndicator(color: AppColors.accent),
        ),
      );
    }

    if (_hasSearched && _results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.search_off, color: AppColors.textSecondary, size: 48),
              const SizedBox(height: 12),
              Text(
                _errorMessage,
                textAlign: TextAlign.center,
                style: TextStyles.subtitleRegular.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (!_hasSearched) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.tips_and_updates_outlined,
                color: AppColors.textSecondary,
                size: 48,
              ),
              const SizedBox(height: 12),
              Text(
                StockConfig.searchInitHint,
                textAlign: TextAlign.center,
                style: TextStyles.subtitleRegular.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                StockConfig.searchInitExample,
                textAlign: TextAlign.center,
                style: TextStyles.bodySmall,
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      shrinkWrap: true,
      primary: false,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _results.length,
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemBuilder: (context, index) {
        final stock = _results[index];
        final quote = _quoteCache[stock.secid];
        final isLoadingQuote = _loadingQuotes.contains(stock.secid);
        final isFailedQuote = _failedQuotes.contains(stock.secid);
        final isExisting = widget.existingSymbols.contains(stock.code);

        return _buildStockItem(
          stock,
          quote,
          isLoadingQuote,
          isFailedQuote,
          isExisting,
        );
      },
    );
  }

  /// 单只股票行
  Widget _buildStockItem(
    StockSearchResult stock,
    StockQuote? quote,
    bool isLoadingQuote,
    bool isFailedQuote,
    bool isExisting,
  ) {
    final changePercent = quote?.changePercent ?? 0.0;
    final isPositive = changePercent >= 0;
    final priceColor = isPositive ? AppColors.rise : AppColors.fall;
    final priceLabel = quote == null
        ? ''
        : CurrencyUtil.moneyFromNumericText(
            CurrencyUtil.formatCompact(
              quote.currentPrice,
              formatBase: CurrencyUtil.formatPrice,
            ),
            quote.currency,
            grouped: false,
          );

    return InkWell(
      key: _rowKeys.putIfAbsent(stock.secid, () => GlobalKey()),
      onTap: isExisting ? null : () => _addStock(stock),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(border: Border(bottom: AppDivider.side)),
        child: Row(
          children: [
            // 股票图标
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(8),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: () {
                  final urls = StockLogoUrls.forStock(
                    stock.code,
                    stock.market,
                    secid: stock.secid,
                  );
                  if (urls.isNotEmpty) {
                    return FutureBuilder<ImageProvider?>(
                      future: LogoCacher.getStockLogo(
                        stock.code,
                        stock.market,
                        secid: stock.secid,
                      ),
                      builder: (_, snapshot) {
                        if (snapshot.connectionState == ConnectionState.done) {
                          if (snapshot.hasData) {
                            return Image(
                              image: snapshot.data!,
                              width: 36,
                              height: 36,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) =>
                                  _buildLogoFallback(stock),
                            );
                          }
                          return _buildLogoFallback(stock);
                        }
                        return Container(
                          width: 36,
                          height: 36,
                          color: AppColors.surfaceElevated,
                        );
                      },
                    );
                  }
                  return _buildLogoFallback(stock);
                }(),
              ),
            ),
            const SizedBox(width: 12),
            // 股票信息
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(stock.code, style: TextStyles.bodyMedium),
                      Text(
                        MarketUtil.marketLabel(stock.market),
                        style: TextStyles.label.copyWith(
                          fontWeight: FontWeight.w600,
                          color: StockStyle.marketColor(stock.market),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    stock.name,
                    style: TextStyles.body13.copyWith(
                      color: AppColors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            // 翻译文案较长时，仍保证报价及操作入口可读。
            SizedBox(
              width: MediaQuery.of(context).size.width * 0.35,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (isLoadingQuote || (!isFailedQuote && quote == null))
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.textSecondary,
                      ),
                    )
                  else if (isFailedQuote)
                    Text(
                      StockConfig.searchQuoteUnavailable,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyles.caption.copyWith(
                        color: AppColors.textTertiary,
                      ),
                    )
                  else if (quote != null)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            priceLabel,
                            style: TextStyles.subtitle.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${isPositive ? '+' : '-'}${CurrencyUtil.formatDecimal(changePercent.abs())}%',
                          style: TextStyles.smallBold.copyWith(
                            color: priceColor,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: isExisting
                          ? AppColors.border
                          : AppColors.surfaceElevated.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      isExisting ? AppConfig.btnAdded : AppConfig.btnAdd,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyles.body13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLogoFallback(StockSearchResult stock) {
    final firstChar = StockLogoUrls.fallbackText(stock.name, stock.code);
    return Container(
      color: AppColors.surfaceElevated,
      child: Center(child: Text(firstChar, style: TextStyles.bodyRegular)),
    );
  }
}

/// 可伸缩子组件，让列表占满剩余空间
class FlexibleChild extends StatelessWidget {
  final Widget child;
  const FlexibleChild({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Flexible(child: child);
  }
}

/// 开仓与后续加减仓共用同一套交易表单。
class _AddStockConfirmDialog extends StatelessWidget {
  final Future<void> Function(Map<String, dynamic>) onSave;
  final String stockCode, stockName, market, currency;
  final double defaultPrice;
  final bool canSelectCurrency;
  const _AddStockConfirmDialog({
    required this.onSave,
    required this.stockCode,
    required this.stockName,
    required this.market,
    required this.defaultPrice,
    required this.currency,
    required this.canSelectCurrency,
  });
  @override
  Widget build(BuildContext context) => TradeEntrySheet(
    stock: StockModel(
      symbol: stockCode,
      companyName: stockName,
      currentPrice: defaultPrice,
      shares: 0,
      totalValue: 0,
      profitLossPercent: 0,
      profitLossAmount: 0,
      isPositive: true,
      currency: currency,
      marketType: market,
      secid: '',
    ),
    mode: TradeEntryMode.open,
    canSelectCurrency: canSelectCurrency,
    onTrade: (price, shares, fee, currency) => onSave({
      'price': price,
      'shares': shares,
      'fee': fee,
      'currency': currency,
    }),
  );
}
