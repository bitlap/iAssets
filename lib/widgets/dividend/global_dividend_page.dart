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
import 'dividend_accounts.dart';
import '../../utils/dividend_groups.dart';
import '../../l10n/l10n.dart';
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
  final (StockModel, DividendRecord)? receiptTarget;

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
    this.receiptTarget,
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
  DividendSecurity? _selected, _expanded;
  DividendAccount? _account;
  PositionScope _scope = PositionScope.all;
  late GlobalDividendOverview _overview;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    if (_years.contains(now.year)) _year = now.year;
    _overview = _calculateOverview();
    if (widget.receiptTarget case final target?) _showReceipt(target);
  }

  @override
  void didUpdateWidget(GlobalDividendPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.receiptTarget != oldWidget.receiptTarget &&
        widget.receiptTarget != null) {
      _showReceipt(widget.receiptTarget!);
    } else if (oldWidget.closed != widget.closed ||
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
      _selected = _expanded = null;
      _account = null;
      _overview = _calculateOverview();
    });
  }

  void _select(DividendGroup group, [GlobalDividendStockItem? item]) {
    setState(() {
      _selected = group.key;
      _account = item == null ? null : DividendGroup.accountOf(item);
      _expanded = group.expandable && (item != null || _expanded != group.key)
          ? group.key
          : null;
    });
    if (item == null && group.expandable) return;
    _focusSelected();
  }

  void _focusSelected() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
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

  /// 由页面参数传入，首次挂载及已挂载页面均能定位；离页后仍按原规则重置。
  /// 除记录 ID 外核对证券、币种和账户，兼容不同账户含相同历史记录 ID。
  void _showReceipt((StockModel, DividendRecord) target) {
    final (stock, record) = target;
    _year = record.date.year;
    _filterMarket = null;
    _scope = PositionScope.all;
    _selected = _expanded = null;
    _account = null;
    _overview = _calculateOverview();
    final item = _overview.items
        .where(
          (i) =>
              i.stock.securityKey == stock.securityKey &&
              i.stock.currency == stock.currency &&
              i.stock.institutionId == stock.institutionId &&
              i.records.any((r) => r.id == record.id),
        )
        .firstOrNull;
    if (item != null) {
      final group = DividendGroup.from(
        _overview,
      ).firstWhere((g) => g.items.contains(item));
      _selected = group.key;
      _account = DividendGroup.accountOf(item);
      _expanded = group.expandable ? group.key : null;
      _focusSelected();
    }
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
    final group =
        items.where((i) => i.key == _selected).firstOrNull ?? items.firstOrNull;
    final account = group?.items
        .where((i) => DividendGroup.accountOf(i) == _account)
        .firstOrNull;
    final selected = account == null ? group : DividendGroup([account]);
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
        final amount =
            amounts[selected] ??
            CurrencyUtil.tryConvertCurrency(
              selected.totalAfterTaxDividends,
              selected.currency,
              widget.selectedCurrency,
            );
        VoidCallback? holdings;
        if (selected.hasHoldings) {
          if (selected.expandable && widget.onSecurityHoldings != null) {
            holdings = () =>
                widget.onSecurityHoldings!(selected.stock.securityKey);
          } else if (!selected.expandable && widget.onHoldings != null) {
            holdings = () => widget.onHoldings!(selected.stock);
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
            children: [
              for (final item in items) ...[
                DividendStockSection(
                  key: ValueKey(item.key),
                  item: item,
                  selected: item == group && account == null,
                  expanded: _expanded == item.key,
                  onTap: () => _select(item),
                ),
                if (item.expandable && _expanded == item.key)
                  DividendAccounts(
                    children: [
                      for (final child in item.items)
                        DividendAccountRow(
                          institutionId: child.stock.institutionId,
                          subtitle: child.currentShares <= 0
                              ? L10n.t('closedScope')
                              : null,
                          selected: child == account,
                          trailing: dividendAccountAmount(
                            child.totalAfterTaxDividends,
                            child.currency,
                            child.recordCount,
                          ),
                          onTap: () => _select(item, child),
                        ),
                    ],
                  ),
              ],
            ],
          ),
        );
        final records = SliverPadding(
          padding: const EdgeInsets.only(
            top: AppLayout.sectionGap,
            left: 16,
            right: 16,
          ),
          sliver: DividendRecordList(
            records: selected.records,
            origins: selected.expandable
                ? {
                    for (final child in selected.items)
                      for (final record in child.records)
                        record: DividendGroup.accountOf(child),
                  }
                : null,
          ),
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
          detailKey: ValueKey((selected.key, _account, _year)),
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
