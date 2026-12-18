import 'trading_account.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../../services/serde/closed_position.dart';
import '../../utils/center_toast.dart';
import '../../utils/currency_util.dart';
import '../../utils/date_time_util.dart';
import '../../utils/market_util.dart';
import '../common/action_sheet.dart';
import '../common/app_borders.dart';
import '../common/app_colors.dart';
import '../common/app_filter_dropdown.dart';
import '../common/app_ui.dart';
import '../common/portfolio_panes.dart';
import '../common/app_option_tile.dart';
import '../common/dialog_utils.dart';
import '../common/empty_state_widget.dart';
import '../common/form_sheet.dart';
import '../common/sensitive_text.dart';
import '../common/sliver_empty_state.dart';
import '../records/records_dialog.dart';
import 'edit_delete_dialogs.dart';
import 'stock_entry_header.dart';
import 'stock_logo.dart';
import 'trade_entry_sheet.dart';

class ClosedPositionsPage extends StatefulWidget {
  final List<ClosedPosition> Function() positions;
  final bool Function(StockModel) canOpen, canEdit;
  final bool Function(String) held;
  final List<StockModel> Function()? holdings;
  final Future<ClosedPosition?> Function(ClosedPosition, List<DividendRecord>?)
  onChange;
  final Future<void> Function(ClosedPosition, StockModel, OperationRecord)
  onOpen;

  final String? initialAccount;
  final VoidCallback? onInlineReopen;

  const ClosedPositionsPage({
    this.onInlineReopen,
    this.initialAccount,
    super.key,
    required this.positions,
    required this.canOpen,
    required this.canEdit,
    required this.held,
    this.holdings,
    required this.onChange,
    required this.onOpen,
  });
  @override
  State<ClosedPositionsPage> createState() => _ClosedPositionsPageState();
}

class _ClosedPositionsPageState extends State<ClosedPositionsPage> {
  late String? _account = widget.initialAccount;
  String? _market;
  @override
  void didUpdateWidget(ClosedPositionsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialAccount != oldWidget.initialAccount) {
      _account = widget.initialAccount;
      _market = null;
    }
  }

  int _days = 0;
  String _query = '';

  Future<void> _show(ClosedPosition p) async {
    FocusScope.of(context).unfocus();
    final opened = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _Detail(position: p, history: widget),
      ),
    );
    if (!mounted) return;
    if (opened == true) {
      final onInlineReopen = widget.onInlineReopen;
      if (onInlineReopen != null) {
        onInlineReopen();
      } else {
        Navigator.pop(context, true);
      }
      return;
    }
    setState(() {
      if (!widget.positions().any((p) => p.stock.marketType == _market)) {
        _market = null;
      }
    });
    if (opened == false) {
      CenterToast.success(context, L10n.t('resultDeleteSuccess'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.positions();
    // 不能只从当前持仓取选项。已清仓的账户仍可单独查看其历史。
    final accounts = [
      for (final p in all) p.stock,
      ...?widget.holdings?.call(),
    ];
    final account = accounts.any((s) => (s.institutionId ?? '') == _account)
        ? _account
        : null;
    final scoped = all.where(
      (p) => account == null || (p.stock.institutionId ?? '') == account,
    );
    final markets = scoped.map((p) => p.stock.marketType).toSet();
    final market = markets.contains(_market) ? _market : null;
    final cutoff = DateTime.now().subtract(Duration(days: _days));
    final items = scoped.where((p) {
      final s = p.stock;
      return (market == null || s.marketType == market) &&
          (_days == 0 || !p.sale.date.isBefore(cutoff)) &&
          [
            s.symbol,
            s.companyName,
            s.originalCompanyName,
            ?s.englishName,
            accountName(s.institutionId),
          ].any((v) => v.toLowerCase().contains(_query));
    }).toList();
    final embedded = widget.onInlineReopen != null;
    return PortfolioHistory(
      title: L10n.t('closedPositions'),
      embedded: embedded,
      child: CustomScrollView(
        primary: embedded ? false : null,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                spacing: AppLayout.sectionGap,
                children: [
                  TextField(
                    decoration: appInputDecoration(
                      hintText: StockConfig.searchHint,
                      prefixIcon: const Icon(Icons.search),
                    ),
                    onChanged: (v) =>
                        setState(() => _query = v.trim().toLowerCase()),
                  ),
                  if (accounts.any((s) => s.institutionId != null))
                    TradingAccountFilter(
                      value: account,
                      holdings: accounts,
                      onChanged: (value) => setState(() {
                        _account = value;
                        _market = null;
                      }),
                    ),
                  Row(
                    spacing: AppLayout.sectionGap,
                    children: [
                      Expanded(
                        child: AppFilterDropdown<String>(
                          value: market,
                          items: [
                            for (final m in <String?>[null, ...markets])
                              DropdownMenuItem(
                                value: m,
                                child: Text(
                                  m == null
                                      ? L10n.t('dividendAllMarkets')
                                      : MarketUtil.marketLabel(m),
                                ),
                              ),
                          ],
                          onChanged: (v) => setState(() => _market = v),
                        ),
                      ),
                      Expanded(
                        child: AppFilterDropdown<int>(
                          value: _days,
                          items: PortfolioHistory.timeRangeItems,
                          onChanged: (v) => setState(() => _days = v ?? 0),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (items.isEmpty)
            SliverEmptyState(
              child: EmptyStateWidget(
                icon: Icons.history,
                title: L10n.t(all.isEmpty ? 'closedEmpty' : 'searchNotFound'),
                subtitle: all.isEmpty ? L10n.t('closedLegacy') : null,
              ),
            )
          else ...[
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final p = items[i];
                  final date = p.sale.date.toLocal();
                  final first =
                      i == 0 ||
                      !DateUtils.isSameMonth(
                        date,
                        items[i - 1].sale.date.toLocal(),
                      );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (first)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppLayout.sectionGap,
                          ),
                          child: Text(
                            DateFormat.yMMMM(L10n.intlLocale).format(date),
                            style: TextStyles.subtitle,
                          ),
                        )
                      else
                        const SizedBox(height: AppLayout.listItemGap),
                      _HistoryCard(position: p, onTap: () => _show(p)),
                    ],
                  );
                },
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Text(L10n.t('closedLegacy'), style: TextStyles.caption),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

extension on ClosedPosition {
  String money(double value) => CurrencyUtil.formatMoney(value, stock.currency);
  Widget get profitText => SensitiveText(
    profit == null
        ? '—'
        : CurrencyUtil.formatMoney(
            profit!,
            stock.currency,
            showPositiveSign: true,
          ),
    textAlign: TextAlign.end,
    style: TextStyles.body13Bold.copyWith(
      color: profit == null || profit == 0
          ? AppColors.textPrimary
          : profit! > 0
          ? AppColors.rise
          : AppColors.fall,
    ),
  );
}

class _HistoryCard extends StatelessWidget {
  final ClosedPosition position;
  final VoidCallback onTap;
  const _HistoryCard({required this.position, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final p = position;
    final s = p.stock;
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppLayout.listItemGap,
      children: [
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox.square(dimension: 36, child: StockLogo(stock: s)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppLayout.listItemGap,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Text(
                        s.companyName,
                        style: TextStyles.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (s.institutionId != null)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 1,
                              height: 12,
                              color: AppColors.separator,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: TradingAccountLabel(
                                s.institutionId,
                                size: 16,
                                style: TextStyles.caption,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                  Text(
                    '${s.symbol} · ${s.currency}',
                    style: TextStyles.caption,
                  ),
                ],
              ),
            ),
          ],
        ),
        Text(
          AppDateTime.timestamp(p.sale.date, seconds: true),
          style: TextStyles.caption,
        ),
      ],
    );
    Widget amount(String label, Widget value) => Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      children: [
        Text(L10n.t(label), style: TextStyles.caption),
        value,
      ],
    );
    final amounts = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: AppLayout.listItemGap,
      children: [
        amount(
          'closedNet',
          SensitiveText(p.money(p.net), style: TextStyles.subtitle),
        ),
        amount('cycleProfit', p.profitText),
      ],
    );
    return Material(
      shape: RoundedRectangleBorder(
        side: AppBorders.side(),
        borderRadius: BorderRadius.circular(AppLayout.cardRadius),
      ),
      color: AppColors.surface,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            spacing: 4,
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, c) =>
                      c.maxWidth < MediaQuery.textScalerOf(context).scale(290)
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 8,
                          children: [identity, amounts],
                        )
                      : Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              flex: s.institutionId == null ? 5 : 7,
                              child: identity,
                            ),
                            Expanded(
                              flex: s.institutionId == null ? 7 : 5,
                              child: amounts,
                            ),
                          ],
                        ),
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: AppColors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Detail extends StatefulWidget {
  final ClosedPosition position;
  final ClosedPositionsPage history;
  const _Detail({required this.position, required this.history});
  @override
  State<_Detail> createState() => _DetailState();
}

class _DetailState extends State<_Detail> {
  late ClosedPosition _position = widget.position;
  bool _deleting = false;

  Future<void> _change(List<DividendRecord> rows) async {
    if (!widget.history.canEdit(_position.stock)) {
      throw StateError('Position unavailable');
    }
    final updated = await widget.history.onChange(_position, rows);
    if (updated == null) throw StateError('Position unavailable');
    if (mounted) setState(() => _position = updated);
  }

  void _records(StockRecordKind kind) {
    showAppBottomSheet<void>(
      context: context,
      builder: (_) => RecordsDialog(
        stock: _position.stock,
        kind: kind,
        operationRecords: _position.operations,
        dividendRecords: _position.dividends,
        onDeleteDividendRecord: (_, index) =>
            _change([..._position.dividends]..removeAt(index)),
        onEditDividendRecord: (_, index, record) =>
            _change([..._position.dividends]..[index] = record),
      ),
    );
  }

  Future<void> _trade({required bool open}) async {
    final s = _position.stock;
    if (open ? !widget.history.canOpen(s) : !widget.history.canEdit(s)) return;
    final saved = await showAppBottomSheet<bool>(
      context: context,
      builder: (ctx) => TradeEntrySheet(
        stock: s.copyWith(currentPrice: 0, changePercent: 0, isPositive: true),
        mode: open ? TradeEntryMode.open : TradeEntryMode.dividend,
        canSelectCurrency: true,
        onDividend: (r) async {
          await _change([r, ..._position.dividends]);
          if (ctx.mounted) Navigator.pop(ctx, true);
        },
        holdings: widget.history.holdings?.call() ?? const [],
        onOpen: (price, shares, fee, currency, account) async {
          final record = OperationRecord(
            date: DateTime.now(),
            type: StockConfig.opBuyType,
            action: TradeAction.open,
            description: 'open ${s.symbol}',
            amount: price,
            shares: shares,
            fee: fee,
          );
          await widget.history.onOpen(
            _position,
            s
                .copyWith(
                  currency: currency,
                  currentPrice: price,
                  changePercent: 0,
                )
                .openIn(account, separate: widget.history.held(s.symbol)),
            record,
          );
          if (ctx.mounted) Navigator.pop(ctx, true);
        },
      ),
    );
    if (!mounted || saved != true) return;
    if (open) {
      Navigator.pop(context, true);
    } else {
      CenterToast.saved(context, message: StockConfig.dividendSuccess);
    }
  }

  Future<void> _more() async {
    final remove = await showAppBottomSheet<bool>(
      context: context,
      builder: (ctx) => AppActionSheet(
        title: L10n.t('closedDetails'),
        subtitle:
            '${withAccount(_position.stock.symbol, _position.stock)} · ${AppDateTime.timestamp(_position.sale.date, seconds: true)}',
        child: AppSheetAction(
          icon: Icons.delete_outline,
          title: AppConfig.btnDelete,
          destructive: true,
          onTap: () => Navigator.pop(ctx, true),
        ),
      ),
    );
    if (!mounted || remove != true) return;
    final yes = await confirmStockDeletion(
      context,
      stock: _position.stock,
      closedAt: _position.sale.date,
      hasDividends: _position.dividends.isNotEmpty,
    );
    if (!mounted || !yes) return;
    setState(() => _deleting = true);
    try {
      await widget.history.onChange(_position, null);
      if (mounted) Navigator.pop(context, false);
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Widget _line(String key, Widget value) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 8,
    children: [
      Expanded(child: Text(L10n.t(key), style: TextStyles.body13Grey)),
      Expanded(
        child: Align(alignment: AlignmentDirectional.centerEnd, child: value),
      ),
    ],
  );

  Widget _value(String value) =>
      SensitiveText(value, style: TextStyles.body13, textAlign: TextAlign.end);

  @override
  Widget build(BuildContext context) {
    final p = _position;
    final s = p.stock;
    final held =
        widget.history.holdings == null && widget.history.held(s.symbol);
    final totals = <String, double>{};
    for (final d in p.dividends.where((d) => !d.date.isAfter(DateTime.now()))) {
      totals[d.currency] = (totals[d.currency] ?? 0) + d.afterTaxAmount;
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(L10n.t('closedDetails'), style: TextStyles.appBarTitle),
        actions: [
          IconButton(
            tooltip: StockConfig.stockMore,
            onPressed: _deleting ? null : _more,
            icon: const Icon(Icons.more_horiz),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.all(16),
        child: confirmButton(
          autoLoading: false,
          onTap: held || _deleting ? null : () => _trade(open: true),
          text: held
              ? L10n.t('searchAlreadyExists').replaceAll('{code}', s.symbol)
              : L10n.t('reopenPosition'),
          bgColor: AppColors.primaryButton,
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: [
            StockEntryHeader(stock: s, showShares: false, showAccount: false),
            const SizedBox(height: AppLayout.sectionGap),
            Container(
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(AppLayout.cardRadius),
              ),
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppLayout.sectionGap,
                children: [
                  Text(L10n.t('closedNet'), style: TextStyles.body13Grey),
                  SensitiveText(p.money(p.net), style: TextStyles.amountLarge),
                  const AppDivider(),
                  _line(
                    'tradingAccount',
                    TradingAccountLabel(s.institutionId, end: true),
                  ),
                  _line(
                    'openedDate',
                    Text(
                      p.opening == null
                          ? '—'
                          : AppDateTime.date(p.opening!.date.toLocal()),
                      style: TextStyles.body13,
                    ),
                  ),
                  _line(
                    'closedDate',
                    Text(
                      AppDateTime.timestamp(p.sale.date, seconds: true),
                      style: TextStyles.body13,
                      textAlign: TextAlign.end,
                    ),
                  ),
                  _line(
                    'closedShares',
                    _value(CurrencyUtil.formatQuantity(p.sale.shares)),
                  ),
                  _line(
                    'editPriceHint',
                    _value(
                      CurrencyUtil.formatMoney(
                        p.sale.amount,
                        s.currency,
                        digits: 4,
                      ),
                    ),
                  ),
                  _line(
                    'sectionFee',
                    _value(CurrencyUtil.formatFee(p.sale.fee, s.currency)),
                  ),
                  _line('cycleProfit', p.profitText),
                  _line(
                    'dividendTotalAfterTax',
                    _value(
                      totals.isEmpty
                          ? p.money(0)
                          : totals.length == 1 && totals.containsKey(s.currency)
                          ? p.money(totals[s.currency]!)
                          : totals.entries
                                .map(
                                  (e) =>
                                      CurrencyUtil.formatMoney(e.value, e.key),
                                )
                                .join('\n'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppLayout.sectionGap),
            Text(L10n.t('entryCashHint'), style: TextStyles.caption),
            const SizedBox(height: AppLayout.sectionGap),
            AppOptionList(
              children: [
                for (final kind in StockRecordKind.values)
                  AppSheetAction(
                    icon: kind == StockRecordKind.operations
                        ? Icons.list_alt
                        : Icons.monetization_on_outlined,
                    title:
                        '${kind.title} (${kind == StockRecordKind.operations ? p.operations.length : p.dividends.length})',
                    onTap: _deleting ? null : () => _records(kind),
                    accessory: kind == StockRecordKind.operations
                        ? null
                        : IconButton(
                            key: const ValueKey('closed-add-dividend'),
                            tooltip: StockConfig.dividendAddTitle,
                            onPressed: _deleting
                                ? null
                                : () => _trade(open: false),
                            icon: Icon(
                              Icons.add_circle_outline,
                              color: AppColors.accent,
                            ),
                          ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
