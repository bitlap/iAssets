import '../../services/serde/closed_position.dart';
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
import '../common/app_borders.dart';
import '../common/portfolio_panes.dart';
import 'dividend_record_list.dart';
import 'dividend_receipt_card.dart';
import '../../utils/dividend_groups.dart';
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
  final _detail = GlobalKey();
  int? _year;
  String? _filterMarket;
  DividendSecurity? _selected;
  PositionScope _scope = PositionScope.all;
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
      _year = year;
      _filterMarket = market;
      _scope = scope;
      _selected = null;
      _overview = _calculateOverview();
    });
  }

  void _select(DividendGroup group) {
    setState(() => _selected = group.key);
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
    final selected =
        items.where((i) => i.key == _selected).firstOrNull ?? items.firstOrNull;
    final total = _overview.totalAfterTaxDividends;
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
                  icon: Icons.payments_outlined,
                  title: StockConfig.dividendOverviewEmpty,
                ),
              ),
            ],
          );
        }
        final amount =
            amounts[selected] ??
            CurrencyUtil.tryConvertCurrency(
              selected.totalAfterTaxDividends,
              selected.currency,
              widget.selectedCurrency,
            );
        VoidCallback? holdings;
        if (selected.hasHoldings) {
          if (widget.onSecurityHoldings != null) {
            holdings = () =>
                widget.onSecurityHoldings!(selected.stock.securityKey);
          } else if (widget.onHoldings != null) {
            holdings = () => widget.onHoldings!(selected.labelStock);
          }
        }
        final summary = Padding(
          padding: padding,
          child: DividendStockDetails(
            key: _detail,
            item: selected,
            contribution: total > 0 && amount != null
                ? CurrencyUtil.formatRatio(amount, total)
                : '—',
            onHoldings: holdings,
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
            spacing: AppLayout.listItemGap,
            children: [
              for (final item in items)
                DividendReceiptCard(
                  key: ValueKey((
                    'global-dividend-receipts',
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
                  selected: item == selected,
                  onSelected: () => _select(item),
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
          detailKey: ValueKey((selected.key, _year)),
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
