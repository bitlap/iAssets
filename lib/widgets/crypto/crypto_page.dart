import '../common/sliver_empty_state.dart';
import '../common/floating_bottom_bar.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import '../common/app_colors.dart';
import '../../config/stock_config.dart';
import '../../l10n/l10n.dart';
import '../../models/crypto/crypto_models.dart';
import '../../services/crypto/crypto_store.dart';
import '../../services/exchange_rate_service.dart';
import '../../utils/currency_util.dart';
import '../common/app_ui.dart';
import '../common/app_filter_dropdown.dart';
import '../common/currency_selector.dart';
import '../common/confirm_delete_dialog.dart';
import '../common/empty_state_widget.dart';
import '../common/form_sheet.dart';
import '../common/exchange_rate_notice.dart';
import '../common/sensitive_text.dart';
import 'add_exchange_sheet.dart';
import 'crypto_text.dart';
import 'crypto_style.dart';
import '../../services/pro_service.dart';
import '../pro/pro_page.dart';

class CryptoPage extends StatefulWidget {
  final CryptoStore store;
  final String currency;
  final ValueChanged<String> onCurrencyChanged;
  final Future<void> Function()? onRefresh;
  const CryptoPage({
    super.key,
    required this.store,
    required this.currency,
    required this.onCurrencyChanged,
    this.onRefresh,
  });
  @override
  State<CryptoPage> createState() => CryptoPageState();
}

class CryptoPageState extends State<CryptoPage>
    with AutomaticKeepAliveClientMixin {
  int _tab = 0;
  String? _connection;
  String _search = '';
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _search = '';
      _hideSmall = false;
    });
  }

  Widget _emptyResults(String title) => Column(
    key: const ValueKey('crypto-empty-results'),
    mainAxisSize: MainAxisSize.min,
    children: [
      EmptyStateWidget(icon: Icons.search_off, title: title),
      if (_search.isNotEmpty || _hideSmall)
        TextButton(
          onPressed: _clearFilters,
          child: Text(L10n.t('activityAll')),
        ),
    ],
  );
  bool _hideSmall = false;
  @override
  bool get wantKeepAlive => true;
  Future<void> addConnection() async {
    if (!await ensurePro(context, reason: ProReason.crypto) || !mounted) return;
    await showAddExchangeSheet(context, widget.store);
  }

  String _summaryMoney(Decimal? usd, {bool showSymbol = true}) {
    if (usd == null) return L10n.t('cryptoUnknown');
    final amount = CurrencyUtil.tryConvertCurrency(
      usd.toDouble(),
      'USD',
      widget.currency,
    );
    if (amount == null) return L10n.t('exchangeRateCannotValue');
    return '${showSymbol ? CurrencyUtil.getSymbol(widget.currency) : ''}${CurrencyUtil.formatCompact(amount)}';
  }

  Decimal? _categoryAmount(CryptoWalletKind kind) {
    final store = widget.store;
    if (store.connections.isEmpty || store.storageError != null) return null;
    var total = Decimal.zero;
    for (final c in store.connections) {
      final isLead = c.role == CryptoAccountRole.lead;
      if ((kind == CryptoWalletKind.lead) != isLead) continue;
      final snapshot = store.snapshot(c.id);
      if (snapshot == null || store.errors.containsKey(c.id)) return null;
      final wallets = snapshot.wallets.where((w) => w.kind == kind).toList();
      if ((isLead && !snapshot.complete) ||
          (kind == CryptoWalletKind.futures && !snapshot.coverageComplete) ||
          wallets.any((w) => w.equityUsd == null) ||
          snapshot.balances.any(
            (b) => b.priceUsd == null && wallets.any((w) => w.name == b.wallet),
          )) {
        return null;
      }
      total += snapshot.subtotal(kind);
    }
    return total;
  }

  String _decimal(Decimal? value) =>
      value == null ? '--' : value.truncate(scale: 8).toString();

  String _money(Decimal? usd) {
    if (usd == null) return L10n.t('cryptoUnknown');
    // 汇率以美元为基准；换算和展示全过程均使用 Decimal，
    // 包括不足一美分的金额。
    final rawRate = ExchangeRateService().cachedConversionRate(
      'USD',
      widget.currency,
    );
    if (rawRate == null) return L10n.t('exchangeRateCannotValue');
    final rate = Decimal.parse(rawRate.toString());
    return '${CurrencyUtil.getSymbol(widget.currency)}${_decimal(usd * rate)}';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.store,
        ProService.instance,
        AppColors.marketColorNotifier,
        ExchangeRateService(),
      ]),
      builder: (context, _) {
        if (!ProService.instance.isPro) return const ProGate();
        final connections = widget.store.connections;
        final selected = connections
            .where((c) => _connection == null || c.id == _connection)
            .toList();
        final snapshots = connections
            .map((c) => widget.store.snapshot(c.id))
            .whereType<CryptoSnapshot>()
            .toList();
        final total = snapshots.fold<Decimal>(
          Decimal.zero,
          (v, s) => v + s.totalUsd,
        );
        final content = <Widget>[
          for (final c in selected) ...[
            const SizedBox(height: 8),
            _connectionStatus(c),
            if (_tab == 0) _overview(c),
            if (_tab == 1) ..._balances(c),
            if (_tab == 2) ..._positions(c),
          ],
        ];
        final trailingEmpty =
            content.isNotEmpty &&
            content.last.key == const ValueKey('crypto-empty-results');
        return RefreshIndicator(
          onRefresh: widget.onRefresh ?? widget.store.refresh,
          color: AppColors.accent,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SummaryCardFrame(
                        gradient: CryptoStyle.summaryGradient,
                        borderColor: CryptoStyle.border(CryptoStyle.lead),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    StockConfig.assetTotalAssets,
                                    style: TextStyles.body13,
                                  ),
                                ),
                                CurrencySelectorButton(
                                  currency: widget.currency,
                                  onTap: (buttonContext) =>
                                      CurrencySelector.show(
                                        context: buttonContext,
                                        selectedCurrency: widget.currency,
                                        onCurrencyChanged:
                                            widget.onCurrencyChanged,
                                      ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            SensitiveText(
                              _summaryMoney(
                                snapshots.isEmpty || widget.store.incomplete
                                    ? null
                                    : total,
                              ),
                              style: TextStyles.amountLarge,
                              fitWidth:
                                  snapshots.isNotEmpty &&
                                  !widget.store.incomplete,
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                for (final entry in [
                                  (
                                    CryptoWalletKind.futures,
                                    'cryptoBreakdownFutures',
                                  ),
                                  (
                                    CryptoWalletKind.spot,
                                    'cryptoBreakdownSpot',
                                  ),
                                  (
                                    CryptoWalletKind.lead,
                                    'cryptoBreakdownLead',
                                  ),
                                ]) ...[
                                  if (entry.$1 != CryptoWalletKind.futures)
                                    const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Icon(
                                              CryptoStyle.icon(entry.$1),
                                              size: 10,
                                              color: CryptoStyle.category(
                                                entry.$1,
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            Flexible(
                                              child: Text(
                                                L10n.t(entry.$2),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyles.caption,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        SensitiveText(
                                          _summaryMoney(
                                            _categoryAmount(entry.$1),
                                            showSymbol: false,
                                          ),
                                          style: TextStyles.valueMedium,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            ExchangeRateNotice(
                              incomplete:
                                  widget.store.incomplete ||
                                  (snapshots.isNotEmpty &&
                                      CurrencyUtil.tryConvertCurrency(
                                            total.toDouble(),
                                            'USD',
                                            widget.currency,
                                          ) ==
                                          null),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              L10n.t('cryptoConnections'),
                              style: TextStyles.sectionTitle,
                            ),
                          ),
                        ],
                      ),
                      if (widget.store.storageError != null)
                        Text(
                          cryptoError(widget.store.storageError!),
                          style: TextStyles.bodySmall.copyWith(
                            color: AppColors.danger,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (connections.isEmpty)
                SliverEmptyState(
                  bottomInset: FloatingBottomBar.contentInset(context),
                  child: EmptyStateWidget(
                    icon: Icons.currency_bitcoin,
                    title: L10n.t('cryptoEmpty'),
                    subtitle: L10n.t('cryptoEmptyHint'),
                  ),
                )
              else ...[
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverList.list(
                    children: [
                      const SizedBox(height: 8),
                      if (connections.length > 1)
                        AppFilterDropdown<String>(
                          value: _connection,
                          items: [
                            DropdownMenuItem(
                              value: null,
                              child: Text(
                                L10n.t('cryptoAll'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            ...connections.map(
                              (c) => DropdownMenuItem(
                                value: c.id,
                                child: Text(
                                  '${cryptoExchangeName(c.exchange)}-${c.name}',
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                          onChanged: (v) => setState(() => _connection = v),
                        ),
                      if (connections.length > 1) const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final entry in [
                              (0, 'cryptoOverview'),
                              (1, 'cryptoSpot'),
                              (2, 'cryptoContracts'),
                            ])
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  end: 8,
                                ),
                                child: FilterPill(
                                  label: L10n.t(entry.$2),
                                  selected: _tab == entry.$1,
                                  selectionColor: entry.$1 == 0
                                      ? CryptoStyle.lead
                                      : entry.$1 == 1
                                      ? CryptoStyle.spot
                                      : CryptoStyle.futures,
                                  onTap: () => setState(() => _tab = entry.$1),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (_tab != 0) const SizedBox(height: 8),
                      if (_tab != 0)
                        TextField(
                          controller: _searchController,
                          style: TextStyles.inputText,
                          decoration: appInputDecoration(
                            prefixIcon: const Icon(Icons.search),
                            hintText: L10n.t('cryptoSearch'),
                          ),
                          onChanged: (v) =>
                              setState(() => _search = v.trim().toUpperCase()),
                        ),
                      if (_tab == 1)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          activeColor: AppColors.accent,
                          checkColor: AppColors.onAccent,
                          value: _hideSmall,
                          onChanged: (v) => setState(() => _hideSmall = v!),
                          title: Text(
                            L10n.t('cryptoHideSmall'),
                            style: TextStyles.bodySmall,
                          ),
                        ),
                      ...content.take(content.length - (trailingEmpty ? 1 : 0)),
                    ],
                  ),
                ),
                if (trailingEmpty)
                  SliverEmptyState(
                    bottomInset: FloatingBottomBar.contentInset(context),
                    child: content.last,
                  )
                else
                  const SliverToBoxAdapter(child: SizedBox(height: 110)),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _connectionStatus(ExchangeConnection c) {
    final error = widget.store.errors[c.id];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: CryptoStyle.tint(
                  c.role == CryptoAccountRole.lead
                      ? CryptoStyle.lead
                      : CryptoStyle.futures,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                c.role == CryptoAccountRole.lead
                    ? Icons.groups_outlined
                    : Icons.account_balance_wallet_outlined,
                size: 18,
                color: c.role == CryptoAccountRole.lead
                    ? CryptoStyle.lead
                    : CryptoStyle.futures,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(c.name, style: TextStyles.subtitle)),
            IconButton(
              tooltip: L10n.t('cryptoRemove'),
              onPressed: () => _remove(c),
              icon: Icon(
                Icons.link_off,
                color: AppColors.textSecondary,
                size: 20,
              ),
            ),
          ],
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              cryptoError(error),
              style: TextStyles.bodySmall.copyWith(color: AppColors.danger),
            ),
          ),
      ],
    );
  }

  Widget _overview(ExchangeConnection c) {
    final snapshot = widget.store.snapshot(c.id);
    if (snapshot == null) return const SizedBox.shrink();
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final w in snapshot.wallets) ...[
            _row(
              _walletLabel(w),
              _money(w.equityUsd),
              valueColor: CryptoStyle.category(w.kind),
            ),
            if (w.walletBalance != null)
              _row(
                L10n.t('cryptoWalletBalance'),
                '${_decimal(w.walletBalance)} ${w.settlement ?? ''}',
              ),
            if (w.unrealizedPnl != null)
              _row(
                L10n.t('cryptoPnl'),
                '${_decimal(w.unrealizedPnl)} ${w.settlement ?? ''}',
                valueColor: _pnlColor(w.unrealizedPnl),
              ),
          ],
        ],
      ),
    );
  }

  List<Widget> _balances(ExchangeConnection c) {
    final snapshot = widget.store.snapshot(c.id);
    if (snapshot == null) return [];
    final balances =
        snapshot.balances
            .where(
              (b) =>
                  b.asset.toUpperCase().contains(_search) &&
                  (!_hideSmall ||
                      b.valueUsd == null ||
                      b.valueUsd!.abs() >= Decimal.one),
            )
            .toList()
          ..sort(
            (a, b) => (b.valueUsd ?? Decimal.zero).compareTo(
              a.valueUsd ?? Decimal.zero,
            ),
          );
    if (balances.isEmpty) {
      return [_emptyResults(L10n.t('cryptoNoBalances'))];
    }
    return balances
        .map(
          (b) => Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _card(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _row(b.asset, _money(b.valueUsd)),
                  _row(
                    L10n.t('cryptoQuantity'),
                    '${_decimal(b.quantity)} ${b.asset}',
                  ),
                  _row(L10n.t('cryptoPrice'), _money(b.priceUsd)),
                  if (b.available != null)
                    _row(
                      L10n.t('cryptoAvailable'),
                      '${_decimal(b.available)} ${b.asset}',
                    ),
                  if (b.frozen != null)
                    _row(
                      L10n.t('cryptoFrozen'),
                      '${_decimal(b.frozen)} ${b.asset}',
                    ),
                ],
              ),
            ),
          ),
        )
        .toList();
  }

  List<Widget> _positions(ExchangeConnection c) {
    if (c.exchange == CryptoExchange.binance &&
        c.role == CryptoAccountRole.lead &&
        c.leadMarket == CryptoLeadMarket.spot) {
      return [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            L10n.t('cryptoSpotLeadNoContracts'),
            style: TextStyles.bodySmall,
          ),
        ),
      ];
    }
    final snapshot = widget.store.snapshot(c.id);
    if (snapshot == null) return [];
    final positions = snapshot.positions
        .where((p) => p.symbol.toUpperCase().contains(_search))
        .toList();
    return [
      for (final wallet in snapshot.wallets.where(
        (w) => w.kind != CryptoWalletKind.spot,
      ))
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _card(_row(_walletLabel(wallet), _money(wallet.equityUsd))),
        ),
      if (positions.isEmpty) _emptyResults(L10n.t('cryptoNoPositions')),
      for (final p in positions)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _row(
                  p.symbol,
                  L10n.t(p.isLong ? 'cryptoLong' : 'cryptoShort'),
                  valueColor: p.isLong ? AppColors.rise : AppColors.fall,
                  sensitive: false,
                ),
                const SizedBox(height: 6),
                _row(
                  L10n.t('cryptoQuantity'),
                  '${_decimal(p.quantity)} ${p.unit == 'contracts' ? L10n.t('cryptoUnitContracts') : p.unit}',
                ),
                _row(
                  L10n.t('cryptoMarkPrice'),
                  '${_decimal(p.markPrice)} ${_priceUnit(p)}',
                ),
                _row(
                  L10n.t('cryptoPnl'),
                  '${_decimal(p.unrealizedPnl)} ${p.settlement}',
                  valueColor: _pnlColor(p.unrealizedPnl),
                ),
                if (p.leverage != null)
                  _row(
                    L10n.t('cryptoLeverage'),
                    '${p.leverage!.truncate().toString()}×',
                    sensitive: false,
                  ),
                if (p.liquidationPrice != null &&
                    p.liquidationPrice! > Decimal.zero)
                  _row(
                    L10n.t('cryptoLiquidation'),
                    '${_decimal(p.liquidationPrice)} ${_priceUnit(p)}',
                  ),
              ],
            ),
          ),
        ),
    ];
  }

  String _walletLabel(CryptoWallet wallet) => L10n.t(switch (wallet.kind) {
    CryptoWalletKind.spot => 'cryptoBreakdownSpot',
    CryptoWalletKind.futures => switch (wallet.name) {
      'USDⓈ-M' || 'USD-M' => 'cryptoUsdMarginedWallet',
      'COIN-M' => 'cryptoCoinMarginedWallet',
      _ => 'cryptoFuturesEquity',
    },
    CryptoWalletKind.lead => 'cryptoAccountEquity',
    CryptoWalletKind.unified => 'cryptoUnifiedEquity',
    CryptoWalletKind.copy => 'cryptoCopyEquity',
  });

  String _priceUnit(CryptoPosition p) => p.symbol.contains('USDT')
      ? 'USDT'
      : p.symbol.contains('USDC')
      ? 'USDC'
      : 'USD';
  Color _pnlColor(Decimal? value) => value == null || value == Decimal.zero
      ? AppColors.textPrimary
      : value > Decimal.zero
      ? AppColors.rise
      : AppColors.fall;

  Widget _row(
    String label,
    String value, {
    Color? valueColor,
    bool sensitive = true,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final valueStyle = TextStyles.subtitle.copyWith(color: valueColor);
        double textWidth(String text, TextStyle style) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout();
          final width = painter.width;
          painter.dispose();
          return width;
        }

        final labelText = Text(label, style: TextStyles.bodySmall);
        final Widget valueText = sensitive
            ? SensitiveText(
                value,
                textAlign: TextAlign.end,
                style: valueStyle,
                softWrap: true,
              )
            : Text(
                value,
                textAlign: TextAlign.end,
                style: valueStyle,
                softWrap: true,
              );
        if (textWidth(label, TextStyles.bodySmall) +
                8 +
                textWidth(value, valueStyle) >
            constraints.maxWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [labelText, const SizedBox(height: 4), valueText],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: labelText),
            const SizedBox(width: 8),
            Flexible(child: valueText),
          ],
        );
      },
    ),
  );
  Widget _card(Widget child) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: CryptoStyle.panel,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: CryptoStyle.panelBorder, width: .5),
    ),
    child: child,
  );
  Future<void> _remove(ExchangeConnection c) async {
    final confirmed = await ConfirmDeleteDialog.show(
      context,
      title: L10n.t('cryptoRemove'),
      content: L10n.t('cryptoRemoveConfirm'),
      icon: Icons.link_off,
      confirmText: L10n.t('cryptoRemove'),
    );
    if (confirmed != true) return;
    try {
      await widget.store.remove(c.id);
      if (mounted && _connection == c.id) setState(() => _connection = null);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(cryptoError(error))));
      }
    }
  }
}
