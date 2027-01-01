import '../../services/serde/closed_position.dart';
import '../../l10n/l10n.dart';
import '../common/sliver_empty_state.dart';
import '../common/floating_bottom_bar.dart';

import 'package:material_ui/material_ui.dart';

import '../../models/stock_model.dart';
import '../../models/calculator_models.dart';
import '../../config/app_config.dart';
import '../common/app_colors.dart';
import '../../utils/currency_util.dart';
import '../../utils/market_util.dart';
import '../../utils/stock_calculator.dart';
import '../common/empty_state_widget.dart';
import '../common/app_ui.dart';
import '../common/portfolio_panes.dart';
import 'dividend_receipt_card.dart';
import '../../utils/dividend_groups.dart';
import 'dividend_header.dart';
import 'dividend_filter_row.dart';
import 'dividend_style.dart';

export 'dividend_filter_row.dart' show PositionScope;

/// 全局股息记录页面 - 按股票聚合展示所有股息记录
class GlobalDividendPage extends StatefulWidget {
  final List<ClosedPosition> closed;
  final List<StockModel> stocks;
  final Map<String, List<OperationRecord>> operationRecords;
  final Map<String, List<DividendRecord>> dividendRecords;
  final String selectedCurrency;
  final Future<void> Function()? onRefresh;
  final bool embedded;
  final VoidCallback? onEmptyAdd;
  final ValueChanged<StockModel>? onHoldings;
  final ValueChanged<String>? onSecurityHoldings;

  const GlobalDividendPage({
    super.key,
    this.closed = const [],
    required this.stocks,
    required this.operationRecords,
    required this.dividendRecords,
    required this.selectedCurrency,
    this.onRefresh,
    this.embedded = false,
    this.onEmptyAdd,
    this.onHoldings,
    this.onSecurityHoldings,
  });

  @override
  State<GlobalDividendPage> createState() => GlobalDividendPageState();
}

class GlobalDividendPageState extends State<GlobalDividendPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.embedded;

  final _header = GlobalKey();
  int? _year;
  String? _filterMarket;
  PositionScope _scope = PositionScope.all;
  DividendSecurity? _selectedSecurity;
  DividendSecurity? _initialExpansion;
  int _selectionRevision = 0;
  int _refreshes = 0;

  /// 年度贡献进入所选年份的完整股息流水，保留证券和持仓范围。
  void selectSecurity(
    DividendSecurity security, {
    required int year,
    required PositionScope scope,
  }) {
    setState(() {
      _year = year;
      _scope = scope;
      _filterMarket = null;
      _selectedSecurity = _initialExpansion = security;
      _selectionRevision++;
      _overview = _calculateOverview();
    });
  }

  late GlobalDividendOverview _overview;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    if (_years.contains(now.year)) _year = now.year;
    _overview = _calculateOverview();
  }

  @override
  void didUpdateWidget(GlobalDividendPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.closed != widget.closed ||
        oldWidget.stocks != widget.stocks ||
        oldWidget.dividendRecords != widget.dividendRecords ||
        oldWidget.operationRecords != widget.operationRecords ||
        oldWidget.selectedCurrency != widget.selectedCurrency) {
      _overview = _calculateOverview();
    }
  }

  List<int> get _years {
    final now = DateTime.now();
    return {
      for (final rows in widget.dividendRecords.values)
        for (final r in rows)
          if (!r.date.isAfter(now)) r.date.year,
      for (final p in widget.closed)
        for (final r in p.dividends)
          if (!r.date.isAfter(now)) r.date.year,
      ?_year,
    }.toList()..sort((a, b) => b.compareTo(a));
  }

  Widget _emptyRecords() {
    final add = widget.onEmptyAdd;
    final showAdd =
        add != null &&
        _scope == PositionScope.all &&
        _filterMarket == null &&
        _year == null;
    final message = EmptyStateWidget(
      icon: Icons.payments_outlined,
      title: StockConfig.dividendOverviewEmpty,
      padding: showAdd ? EdgeInsets.zero : const EdgeInsets.all(20),
    );
    if (!showAdd) return message;
    return EmptyAddAction(
      label: L10n.t(
        widget.stocks.isEmpty ? 'addStockMethodTitle' : 'dividendAddTitle',
      ),
      onAdd: add,
      child: message,
    );
  }

  GlobalDividendOverview _calculateOverview() {
    bool matchesMarket(StockModel stock) =>
        MarketUtil.matchesFilter(_filterMarket, stock.marketType);

    final groups =
        <(DividendSecurity, String?), (StockModel, List<DividendRecord>)>{};
    if (_scope != PositionScope.held) {
      for (final p in widget.closed) {
        if (p.dividends.isEmpty || !matchesMarket(p.stock)) continue;
        final s = p.stock;
        groups
            .putIfAbsent((
              DividendGroup.keyOf(s),
              s.institutionId,
            ), () => (s, <DividendRecord>[]))
            .$2
            .addAll(p.dividends);
      }
    }
    return StockCalculator.calculateGlobalDividendOverview(
      widget.stocks.where(_scope.includes).where(matchesMarket).toList(),
      widget.operationRecords,
      widget.dividendRecords,
      widget.selectedCurrency,
      archived: groups.values,
      year: _year,
    );
  }

  void _applyFilters(int? year, String? market, PositionScope scope) {
    setState(() {
      _selectedSecurity = _initialExpansion = null;
      _year = year;
      _filterMarket = market;
      _scope = scope;
      _overview = _calculateOverview();
    });
  }

  Future<void> _handleRefresh() async {
    final refresh = widget.onRefresh;
    if (refresh == null) return;
    setState(() => _refreshes++);
    try {
      await refresh();
      if (mounted) _overview = _calculateOverview();
    } finally {
      if (mounted) setState(() => _refreshes--);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // 按筛选范围内税后股息降序，跨币种比较使用同一显示币种。
    final items = DividendGroup.from(_overview);
    final amounts = {
      for (final item in items)
        item: CurrencyUtil.tryConvertCurrency(
          item.totalAfterTaxDividends,
          item.currency,
          widget.selectedCurrency,
        ),
    };
    items.sort((a, b) {
      final cmp = (amounts[b] ?? double.negativeInfinity).compareTo(
        amounts[a] ?? double.negativeInfinity,
      );
      return cmp != 0 ? cmp : a.symbol.compareTo(b.symbol);
    });
    List<DividendReceiptAccount> accounts(DividendGroup group) {
      final items = <String?, List<GlobalDividendStockItem>>{};
      for (final item in group.items) {
        (items[item.stock.institutionId] ??= []).add(item);
      }
      return [
        for (final account in items.entries)
          DividendReceiptAccount(
            institutionId: account.key,
            total: CurrencyUtil.formatMoney(
              account.value.fold(
                0.0,
                (sum, item) => sum + item.totalAfterTaxDividends,
              ),
              group.currency,
            ),
            entries: [
              for (final item in account.value)
                for (final record in item.records) (item.stock, record),
            ],
          ),
      ];
    }

    final inset = widget.embedded
        ? FloatingBottomBar.contentInset(context)
        : 40.0;
    const padding = EdgeInsets.symmetric(horizontal: 16);
    const gap = SizedBox(height: AppLayout.sectionGap);
    final note = SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, AppLayout.sectionGap, 16, 0),
        child: Text(L10n.t('dividendLedgerNote'), style: TextStyles.caption),
      ),
    );
    final bottom = SliverToBoxAdapter(child: SizedBox(height: inset));
    VoidCallback? holdings(DividendGroup group) {
      if (!group.hasHoldings) return null;
      final openSecurity = widget.onSecurityHoldings;
      if (openSecurity != null) {
        return () => openSecurity(group.stock.securityKey);
      }
      final openStock = widget.onHoldings;
      return openStock == null ? null : () => openStock(group.labelStock);
    }

    final header = DividendHeader(
      key: _header,
      overview: _overview,
      year: _year,
      years: _years,
      market: _filterMarket,
      scope: _scope,
      onFilter: _applyFilters,
    );
    final body = LayoutBuilder(
      builder: (context, box) {
        final wide = PortfolioPanes.fits(context, box);
        DividendGroup? selected;
        for (final item in items) {
          if (item.key == _selectedSecurity) selected = item;
        }
        Widget card(DividendGroup item, {bool detail = false}) =>
            DividendReceiptCard(
              key: ValueKey((
                detail ? 'global-dividend-detail' : 'global-dividend-receipts',
                _selectionRevision,
                item.key,
                _year,
                _filterMarket,
                _scope,
              )),
              stock: item.labelStock,
              total: CurrencyUtil.formatMoney(
                item.totalAfterTaxDividends,
                item.currency,
              ),
              accounts: accounts(item),
              onHoldings: holdings(item),
              expanded: wide ? detail || item.key == selected?.key : null,
              showDetails: !wide || detail,
              initiallyExpanded: _initialExpansion == item.key,
              onExpansionChanged: wide
                  ? (expanded) => setState(() {
                      _selectedSecurity = expanded ? item.key : null;
                    })
                  : null,
            );
        return PortfolioPanes(
          onRefresh: _handleRefresh,
          showRefreshStatus: _refreshes > 0,
          slivers: [
            SliverToBoxAdapter(child: header),
            if (items.isEmpty)
              SliverEmptyState(bottomInset: inset, child: _emptyRecords())
            else ...[
              const SliverToBoxAdapter(child: gap),
              SliverToBoxAdapter(
                child: Padding(
                  padding: padding,
                  child: Column(
                    spacing: AppLayout.listItemGap,
                    children: [for (final item in items) card(item)],
                  ),
                ),
              ),
              if (!wide || selected == null) note,
              bottom,
            ],
          ],
          // 与其他分析页共用窗口及字号断点；只在点选后显示右栏。
          details: wide && selected != null
              ? [
                  SliverPadding(
                    padding: padding,
                    sliver: SliverToBoxAdapter(
                      child: card(selected, detail: true),
                    ),
                  ),
                  note,
                  bottom,
                ]
              : null,
          detailKey: ValueKey(('dividend-detail-pane', selected?.key)),
        );
      },
    );
    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        toolbarHeight: DividendStyle.appBarHeight,
        scrolledUnderElevation: 0,
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              StockConfig.dividendOverviewTitle,
              style: TextStyles.appBarTitle,
            ),
            Text(
              '${items.length} ${StockConfig.tabStock} · ${widget.selectedCurrency}',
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
