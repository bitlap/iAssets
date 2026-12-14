import '../../services/serde/closed_position.dart';
import '../../l10n/l10n.dart';
import '../common/sliver_empty_state.dart';
import '../common/floating_bottom_bar.dart';
import 'package:flutter/material.dart';
import '../../models/stock_model.dart';
import '../../models/calculator_models.dart';
import '../../config/app_config.dart';
import '../common/app_colors.dart';
import '../../utils/currency_util.dart';
import '../../utils/market_util.dart';
import '../../utils/stock_calculator.dart';
import '../common/empty_state_widget.dart';
import '../common/app_ui.dart';
import 'dividend_header.dart';
import 'dividend_filter_row.dart';
import 'dividend_stock_section.dart';
import 'dividend_style.dart';

enum PositionScope {
  all('marketAll'),
  held('heldScope'),
  closed('closedScope');

  final String key;
  const PositionScope(this.key);
  String get label => L10n.t(key);
  bool includes(StockModel stock) =>
      this == all || (this == held) == (stock.shares > 0);
}

/// 全局股息记录页面 - 按股票聚合展示所有股息记录
class GlobalDividendPage extends StatefulWidget {
  final List<ClosedPosition> closed;
  final List<StockModel> stocks;
  final Map<String, List<OperationRecord>> operationRecords;
  final Map<String, List<DividendRecord>> dividendRecords;
  final String selectedCurrency;
  final Future<void> Function()? onRefresh;
  final bool embedded;

  const GlobalDividendPage({
    super.key,
    this.closed = const [],
    required this.stocks,
    required this.operationRecords,
    required this.dividendRecords,
    required this.selectedCurrency,
    this.onRefresh,
    this.embedded = false,
  });

  @override
  State<GlobalDividendPage> createState() => _GlobalDividendPageState();
}

class _GlobalDividendPageState extends State<GlobalDividendPage> {
  String _sortKey = 'marketYield';
  bool _sortAscending = false;
  String? _filterMarket;
  (String, String, String, bool)? _expandedSymbol;
  PositionScope _scope = PositionScope.all;
  (String, String, String, bool) _key(GlobalDividendStockItem i) =>
      (i.marketType, i.symbol, i.currency, i.currentShares > 0);
  late GlobalDividendOverview _overview;

  @override
  void initState() {
    super.initState();
    _overview = _calculateOverview();
  }

  @override
  void didUpdateWidget(GlobalDividendPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.closed.isEmpty) _scope = PositionScope.all;
    if (oldWidget.closed != widget.closed ||
        oldWidget.stocks != widget.stocks ||
        oldWidget.dividendRecords != widget.dividendRecords ||
        oldWidget.operationRecords != widget.operationRecords ||
        oldWidget.selectedCurrency != widget.selectedCurrency) {
      _overview = _calculateOverview();
    }
  }

  GlobalDividendOverview _calculateOverview() {
    final groups =
        <(String, String, String), (StockModel, List<DividendRecord>)>{};
    if (_scope != PositionScope.held) {
      for (final p in widget.closed) {
        if (p.dividends.isEmpty) continue;
        final s = p.stock;
        groups
            .putIfAbsent((
              s.marketType,
              s.symbol,
              s.currency,
            ), () => (s, <DividendRecord>[]))
            .$2
            .addAll(p.dividends);
      }
    }
    return StockCalculator.calculateGlobalDividendOverview(
      widget.stocks.where(_scope.includes).toList(),
      widget.operationRecords,
      widget.dividendRecords,
      widget.selectedCurrency,
      archived: groups.values,
    );
  }

  bool get _showYields =>
      _scope != PositionScope.closed &&
      (_overview.items.isEmpty ||
          _overview.items.any((item) => item.currentShares > 0));
  String get _effectiveSort =>
      !_showYields && (_sortKey == 'marketYield' || _sortKey == 'costYield')
      ? 'totalAmount'
      : _sortKey;

  List<GlobalDividendStockItem> get _sortedItems {
    final sortKey = _effectiveSort;
    final filtered = _overview.items
        .where((i) => MarketUtil.matchesFilter(_filterMarket, i.marketType))
        .toList();
    filtered.sort((a, b) {
      int cmp;
      switch (sortKey) {
        case 'costYield':
          cmp = a.costDividendYield.compareTo(b.costDividendYield);
          break;
        case 'totalAmount':
          cmp =
              CurrencyUtil.convertCurrency(
                a.totalAfterTaxDividends,
                a.currency,
                widget.selectedCurrency,
              ).compareTo(
                CurrencyUtil.convertCurrency(
                  b.totalAfterTaxDividends,
                  b.currency,
                  widget.selectedCurrency,
                ),
              );
          break;
        case 'latestDate':
          final da = a.latestDividendDate ?? DateTime(2000);
          final db = b.latestDividendDate ?? DateTime(2000);
          cmp = da.compareTo(db);
          break;
        case 'name':
          cmp = a.symbol.compareTo(b.symbol);
          break;
        default:
          cmp = a.marketDividendYield.compareTo(b.marketDividendYield);
      }
      return _sortAscending ? cmp : -cmp;
    });
    return filtered;
  }

  void _toggleSort(String key) {
    setState(() {
      if (_effectiveSort == key) {
        _sortKey = key;
        _sortAscending = !_sortAscending;
      } else {
        _sortKey = key;
        _sortAscending = false;
      }
    });
  }

  Future<void> _handleRefresh() async {
    if (widget.onRefresh != null) {
      await widget.onRefresh!();
      if (mounted) setState(() => _overview = _calculateOverview());
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _sortedItems;
    final body = RefreshIndicator(
      onRefresh: _handleRefresh,
      color: AppColors.accent,
      backgroundColor: AppColors.surface,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(height: widget.embedded ? 0 : 4),
                DividendHeader(
                  overview: _overview,
                  currency: widget.selectedCurrency,
                ),
                const SizedBox(height: 8),
                if (widget.closed.isNotEmpty) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      spacing: AppLayout.sectionGap,
                      children: [
                        for (final scope in PositionScope.values)
                          FilterPill(
                            label: scope.label,
                            selected: _scope == scope,
                            onTap: () => setState(() {
                              _scope = scope;
                              _expandedSymbol = null;
                              _overview = _calculateOverview();
                            }),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppLayout.sectionGap),
                ],
                DividendFilterRow(
                  filterMarket: _filterMarket,
                  showYields: _showYields,
                  sortKey: _effectiveSort,
                  sortAscending: _sortAscending,
                  onFilterChanged: (m) => setState(() => _filterMarket = m),
                  onSortChanged: _toggleSort,
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
          if (items.isEmpty)
            SliverEmptyState(
              bottomInset: widget.embedded
                  ? FloatingBottomBar.contentInset(context)
                  : 0,
              child: EmptyStateWidget(
                icon: Icons.attach_money,
                title: StockConfig.dividendOverviewEmpty,
                subtitle: StockConfig.dividendOverviewEmptyHint,
              ),
            )
          else ...[
            SliverList.list(
              children: items
                  .map(
                    (item) => DividendStockSection(
                      item: item,
                      isExpanded: _expandedSymbol == _key(item),
                      onTap: () => setState(() {
                        _expandedSymbol = _expandedSymbol == _key(item)
                            ? null
                            : _key(item);
                      }),
                    ),
                  )
                  .toList(),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: widget.embedded
                    ? FloatingBottomBar.contentInset(context)
                    : 40,
              ),
            ),
          ],
        ],
      ),
    );
    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        toolbarHeight: DividendStyle.appBarHeight,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios,
            color: AppColors.textPrimary,
            size: 18,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              StockConfig.dividendOverviewTitle,
              style: TextStyles.appBarTitle,
            ),
            Text(
              '${_overview.items.length} ${StockConfig.tabStock} · ${widget.selectedCurrency}',
              style: TextStyles.caption,
            ),
          ],
        ),
        centerTitle: true,
      ),
      body: body,
    );
  }
}
