import '../../services/serde/closed_position.dart';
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
import '../common/app_borders.dart';
import '../common/portfolio_panes.dart';
import 'dividend_record_list.dart';
import 'dividend_header.dart';
import 'dividend_filter_row.dart';
import 'dividend_stock_section.dart';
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
  final ValueChanged<StockModel>? onHoldings;

  const GlobalDividendPage({
    super.key,
    this.closed = const [],
    required this.stocks,
    required this.operationRecords,
    required this.dividendRecords,
    required this.selectedCurrency,
    this.onRefresh,
    this.embedded = false,
    this.onHoldings,
  });

  @override
  State<GlobalDividendPage> createState() => GlobalDividendPageState();
}

class GlobalDividendPageState extends State<GlobalDividendPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.embedded;

  final _header = GlobalKey();
  final _detail = GlobalKey();
  int? _year;
  String? _filterMarket;
  (String, String, String, bool, String?)? _selected;
  PositionScope _scope = PositionScope.all;
  (String, String, String, bool, String?) _key(GlobalDividendStockItem i) => (
    i.marketType,
    i.symbol,
    i.currency,
    i.currentShares > 0,
    i.stock.institutionId,
  );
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

  GlobalDividendOverview _calculateOverview() {
    bool matchesMarket(StockModel stock) =>
        MarketUtil.matchesFilter(_filterMarket, stock.marketType);

    final groups =
        <
          (String, String, String, String?),
          (StockModel, List<DividendRecord>)
        >{};
    if (_scope != PositionScope.held) {
      for (final p in widget.closed) {
        if (p.dividends.isEmpty || !matchesMarket(p.stock)) continue;
        final s = p.stock;
        groups
            .putIfAbsent((
              s.marketType,
              s.symbol,
              s.currency,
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
      _year = year;
      _filterMarket = market;
      _scope = scope;
      _selected = null;
      _overview = _calculateOverview();
    });
  }

  void _select(GlobalDividendStockItem item) {
    setState(() => _selected = _key(item));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _detail.currentContext;
      if (target != null && target.mounted) {
        Scrollable.ensureVisible(
          target,
          alignment: 0,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  /// 日历可能指向同代码已平仓的旧周期，按记录 ID 定位，不按代码猜测。
  void showReceipt(DividendRecord record) {
    _applyFilters(record.date.year, null, PositionScope.all);
    final item = _overview.items
        .where((i) => i.records.any((r) => r.id == record.id))
        .firstOrNull;
    if (item != null) _select(item);
  }

  Future<void> _handleRefresh() async {
    if (widget.onRefresh != null) {
      await widget.onRefresh!();
      if (mounted) setState(() => _overview = _calculateOverview());
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // 按筛选范围内税后股息降序，跨币种比较使用同一显示币种。
    final amounts = {
      for (final item in _overview.items)
        item: CurrencyUtil.tryConvertCurrency(
          item.totalAfterTaxDividends,
          item.currency,
          widget.selectedCurrency,
        ),
    };
    final items = _overview.items.toList()
      ..sort((a, b) {
        final cmp = (amounts[b] ?? double.negativeInfinity).compareTo(
          amounts[a] ?? double.negativeInfinity,
        );
        return cmp != 0 ? cmp : a.symbol.compareTo(b.symbol);
      });
    final selected =
        items.where((i) => _key(i) == _selected).firstOrNull ??
        items.firstOrNull;
    final total = _overview.totalAfterTaxDividends;
    final inset = widget.embedded
        ? FloatingBottomBar.contentInset(context)
        : 40.0;
    const padding = EdgeInsets.symmetric(horizontal: 16);
    const gap = SizedBox(height: AppLayout.sectionGap);
    final bottom = SliverToBoxAdapter(child: SizedBox(height: inset));
    final body = LayoutBuilder(
      builder: (context, box) {
        final wide = selected != null && PortfolioPanes.fits(context, box);
        final header = DividendHeader(
          key: _header,
          overview: _overview,
          year: _year,
          years: _years,
          market: _filterMarket,
          scope: _scope,
          onFilter: _applyFilters,
        );
        if (selected == null) {
          return PortfolioPanes(
            onRefresh: _handleRefresh,
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [header],
                ),
              ),
              SliverEmptyState(
                bottomInset: inset,
                child: EmptyStateWidget(
                  icon: Icons.attach_money,
                  title: StockConfig.dividendOverviewEmpty,
                  subtitle:
                      _year == null &&
                          _filterMarket == null &&
                          _scope == PositionScope.all &&
                          widget.stocks.isNotEmpty
                      ? StockConfig.dividendOverviewEmptyHint
                      : null,
                ),
              ),
            ],
          );
        }
        final amount = amounts[selected];
        final summary = Padding(
          padding: padding,
          child: DividendStockDetails(
            key: _detail,
            item: selected,
            contribution: total > 0 && amount != null
                ? CurrencyUtil.formatRatio(amount, total)
                : '—',
            onHoldings: widget.onHoldings != null && selected.currentShares > 0
                ? () => widget.onHoldings!(selected.stock)
                : null,
          ),
        );
        final list = Container(
          margin: padding,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            border: Border.fromBorderSide(AppBorders.side()),
            borderRadius: BorderRadius.circular(AppLayout.cardRadius),
          ),
          child: Column(
            children: [
              for (final item in items)
                DividendStockSection(
                  key: ValueKey(_key(item)),
                  item: item,
                  selected: item == selected,
                  onTap: () => _select(item),
                ),
            ],
          ),
        );
        final records = SliverPadding(
          padding: const EdgeInsets.only(
            top: AppLayout.sectionGap,
            left: 16,
            right: 16,
          ),
          sliver: DividendRecordList(records: selected.records),
        );
        return PortfolioPanes(
          onRefresh: _handleRefresh,
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  gap,
                  list,
                  if (!wide) ...[gap, summary],
                ],
              ),
            ),
            if (!wide) records,
            bottom,
          ],
          detailKey: ValueKey((_key(selected), _year)),
          details: wide
              ? [SliverToBoxAdapter(child: summary), records, bottom]
              : null,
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
