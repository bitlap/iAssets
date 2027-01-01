import '../common/app_option_tile.dart';
import '../common/app_menu_selection.dart';
import '../common/app_popup_menu.dart';
import '../common/demo_scope.dart';
import '../common/portfolio_panes.dart';
import '../../utils/center_toast.dart';
import '../common/app_borders.dart';
import '../common/app_tap_surface.dart';
import '../common/summary_metric.dart';
import '../common/sliver_empty_state.dart';
import '../common/floating_bottom_bar.dart';

import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';

import '../common/app_colors.dart';
import '../../l10n/l10n.dart';
import '../../models/crypto/crypto_models.dart';
import '../../services/crypto/crypto_store.dart';
import '../../services/exchange_rate_service.dart';
import '../../utils/currency_util.dart';
import '../common/app_menu_layout.dart';
import '../common/app_ui.dart';
import '../common/app_filter_dropdown.dart';
import '../common/confirm_delete_dialog.dart';
import '../common/empty_state_widget.dart';
import '../common/form_sheet.dart';
import '../common/portfolio_summary_content.dart';
import '../common/sensitive_text.dart';
import 'add_exchange_sheet.dart';
import 'crypto_text.dart';
import 'crypto_style.dart';
import 'exchange_icon.dart';
import '../../services/pro_service.dart';
import '../pro/pro_page.dart';

class CryptoPage extends StatefulWidget {
  final CryptoStore store;
  final String currency;
  final Future<void> Function()? onRefresh;
  const CryptoPage({
    super.key,
    required this.store,
    required this.currency,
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

  Widget _emptyResults(String title, IconData icon) => _CryptoEmptyResults(
    title: title,
    icon: icon,
    onClear: _search.isNotEmpty || (_tab == 1 && _hideSmall)
        ? _clearFilters
        : null,
  );

  bool _hideSmall = false;
  int _manualRefreshes = 0;
  bool get _manualRefreshing => _manualRefreshes > 0;
  @override
  bool get wantKeepAlive => true;
  Future<void> addConnection() async {
    if (DemoScope.read(context) != null) {
      CenterToast.info(context, L10n.t('demoCrypto'));
      return;
    }
    if (!await ensurePro(context, reason: ProReason.crypto) || !mounted) return;
    await showAddExchangeSheet(context, widget.store);
  }

  String _summaryMoney(
    Decimal? usd, {
    bool showSymbol = true,
    bool awaitingSnapshot = false,
  }) {
    if (usd == null) return awaitingSnapshot ? '—' : L10n.t('cryptoUnknown');
    final amount = CurrencyUtil.tryConvertCurrency(
      usd.toDouble(),
      'USD',
      widget.currency,
    );
    if (amount == null) return L10n.t('exchangeRateCannotValue');
    return showSymbol
        ? CurrencyUtil.formatMoney(amount, widget.currency, compact: true)
        : CurrencyUtil.formatCompact(amount);
  }

  Decimal? _categoryAmount(CryptoWalletKind kind) {
    final store = widget.store;
    if (store.connections.isEmpty) return null;
    var total = Decimal.zero;
    for (final c in store.connections) {
      final isLead = c.role == CryptoAccountRole.lead;
      if ((kind == CryptoWalletKind.lead) != isLead) continue;
      final snapshot = store.snapshot(c.id);
      if (snapshot == null) return null;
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

  String _decimal(Decimal? value, {bool grouped = true}) => value == null
      ? '--'
      : CurrencyUtil.localizeNumericText(
          value.truncate(scale: 8).toString(),
          grouped: grouped,
        );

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
    return CurrencyUtil.moneyFromNumericText(
      (usd * rate).truncate(scale: 8).toString(),
      widget.currency,
    );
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
        final store = widget.store;
        final pro = ProService.instance;
        final needsPro = DemoScope.read(context) == null && !pro.isPro;
        // A refresh leaves the current portfolio visible while it reads new data.
        if ((needsPro && pro.loading) ||
            (!needsPro && !store.initialized && store.storageError == null)) {
          return PortfolioPanes(
            onRefresh: _manualRefresh,
            reading: true,
            showRefreshStatus: _manualRefreshing,
            slivers: const [],
          );
        }
        if (needsPro) return const ProGate.crypto();
        return LayoutBuilder(
          builder: (context, box) {
            final connections = widget.store.connections;
            final noAccounts =
                store.initialized &&
                store.storageError == null &&
                connections.isEmpty;
            final wide =
                connections.isNotEmpty && PortfolioPanes.fits(context, box);
            final active = connections.any((c) => c.id == _connection)
                ? _connection
                : null;
            final selected = connections
                .where((c) => active == null || c.id == active)
                .toList();
            final snapshots = connections
                .map((c) => widget.store.snapshot(c.id))
                .whereType<CryptoSnapshot>()
                .toList();
            final total = snapshots.fold<Decimal>(
              Decimal.zero,
              (v, s) => v + s.totalUsd,
            );
            // Transport errors leave the prior snapshot in the store. Use it
            // for the displayed estimate while the account still reports the error.
            final hasCompleteValuation =
                snapshots.isNotEmpty &&
                snapshots.length == connections.length &&
                snapshots.every((snapshot) => snapshot.complete);
            final awaitingSnapshots =
                store.syncing &&
                store.errors.isEmpty &&
                snapshots.length < connections.length;
            final content = <Widget>[
              for (final c in selected) ...[
                const SizedBox(height: AppLayout.sectionGap),
                _connectionStatus(
                  c,
                  showTotal: active != null && connections.length > 1,
                ),
                ..._connectionDetails(c, last: c == selected.last),
              ],
            ];
            final trailingEmpty = switch (content.lastOrNull) {
              final _CryptoEmptyResults empty => empty,
              _ => null,
            };
            final overview = <Widget>[
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SummaryCardFrame(
                        gradient: CryptoStyle.summaryGradient,
                        borderColor: CryptoStyle.border(CryptoStyle.lead),
                        child: PortfolioSummaryContent(
                          currency: widget.currency,
                          titleLabel: PortfolioSummaryContent.allAccountsTitle,
                          usesExchangeRates:
                              widget.currency != 'USD' &&
                              snapshots.any(
                                (s) => s.wallets.any(
                                  (w) =>
                                      (w.equityUsd ?? Decimal.zero) !=
                                      Decimal.zero,
                                ),
                              ),
                          amount: noAccounts
                              ? CurrencyUtil.formatMoney(
                                  0,
                                  widget.currency,
                                  compact: true,
                                )
                              : _summaryMoney(
                                  hasCompleteValuation ? total : null,
                                  awaitingSnapshot: awaitingSnapshots,
                                ),
                          fitAmount: noAccounts || hasCompleteValuation,
                          incomplete:
                              !awaitingSnapshots &&
                              (store.incomplete ||
                                  (snapshots.isNotEmpty &&
                                      CurrencyUtil.tryConvertCurrency(
                                            total.toDouble(),
                                            'USD',
                                            widget.currency,
                                          ) ==
                                          null)),
                          metrics: connections.isEmpty
                              ? null
                              : Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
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
                                        child: SummaryMetric(
                                          icon: CryptoStyle.icon(entry.$1),
                                          iconColor: CryptoStyle.category(
                                            entry.$1,
                                          ),
                                          label: L10n.t(entry.$2),
                                          value: SensitiveText(
                                            _summaryMoney(
                                              _categoryAmount(entry.$1),
                                              showSymbol: false,
                                              awaitingSnapshot:
                                                  awaitingSnapshots,
                                            ),
                                            fitWidth: true,
                                            style: TextStyles.valueMedium,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                        ),
                      ),
                      if (wide || widget.store.storageError != null)
                        const SizedBox(height: AppLayout.portfolioControlGap),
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
              if (wide) ...[
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverList.list(
                    children: [
                      if (connections.length > 1)
                        _accountOption(null, L10n.t('cryptoAll'), active),
                      for (final c in connections)
                        _accountOption(
                          c,
                          '${cryptoExchangeName(c.exchange)} · ${c.name}',
                          active,
                        ),
                    ],
                  ),
                ),
                PortfolioPanes.bottomInset(context),
              ],
            ];
            final details = <Widget>[
              if (noAccounts) ...[
                SliverToBoxAdapter(
                  child: EmptyAccountHeader(L10n.t('cryptoAll')),
                ),
                SliverEmptyState(
                  bottomInset: FloatingBottomBar.contentInset(context),
                  child: EmptyAddAction(
                    label: L10n.t('cryptoConnectExchange'),
                    onAdd: addConnection,
                    child: EmptyStateWidget(
                      icon: Icons.currency_bitcoin_outlined,
                      title: L10n.t('cryptoEmpty'),
                      padding: EdgeInsets.zero,
                    ),
                  ),
                ),
              ] else if (connections.isNotEmpty) ...[
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverList.list(
                    children: [
                      if (!wide)
                        const SizedBox(height: AppLayout.portfolioControlGap),
                      if (!wide && connections.length > 1)
                        Semantics(
                          label: L10n.exchangeAccount,
                          child: AppFilterDropdown<String>(
                            accountAccent: CryptoStyle.lead,
                            value: active,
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
                                  child: AccountFilterLabel(
                                    icon: ExchangeIcon(c.exchange),
                                    name:
                                        '${cryptoExchangeName(c.exchange)} · ${c.name}',
                                  ),
                                ),
                              ),
                            ],
                            onChanged: (v) => setState(() => _connection = v),
                          ),
                        ),
                      if (!wide && connections.length > 1)
                        const SizedBox(height: AppLayout.portfolioControlGap),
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
                                padding: EdgeInsetsDirectional.only(
                                  end: entry.$1 == 2 ? 0 : 8,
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
                      if (_tab != 0)
                        const SizedBox(height: AppLayout.portfolioControlGap),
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
                        const SizedBox(height: AppLayout.sectionGap),
                      if (_tab == 1)
                        MergeSemantics(
                          child: AppTapSurface(
                            key: const ValueKey('crypto-small-balance-filter'),

                            effect: AppPress.choice,
                            onTap: () =>
                                setState(() => _hideSmall = !_hideSmall),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    L10n.t('cryptoHideSmall'),
                                    style: TextStyles.bodySmall,
                                  ),
                                ),
                                const SizedBox(width: AppLayout.sectionGap),
                                SizedBox.square(
                                  dimension: 18,
                                  child: Checkbox(
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    visualDensity: VisualDensity.compact,
                                    value: _hideSmall,
                                    onChanged: (v) =>
                                        setState(() => _hideSmall = v!),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                SliverList.list(
                  children: content
                      .take(content.length - (trailingEmpty == null ? 0 : 1))
                      .toList(),
                ),
                if (trailingEmpty != null)
                  SliverEmptyState(
                    bottomInset: FloatingBottomBar.contentInset(context),
                    footer: trailingEmpty.reset,
                    child: trailingEmpty.prompt,
                  )
                else
                  SliverToBoxAdapter(
                    child: SizedBox(
                      key: const ValueKey('portfolio-content-inset'),
                      height: FloatingBottomBar.contentInset(context),
                    ),
                  ),
              ],
            ];
            return PortfolioPanes(
              onRefresh: _manualRefresh,
              showRefreshStatus: _manualRefreshing,
              reading: awaitingSnapshots && snapshots.isEmpty,
              slivers: wide ? overview : [...overview, ...details],
              details: wide ? details : null,
              detailKey: ValueKey(active),
            );
          },
        );
      },
    );
  }

  Widget _accountOption(
    ExchangeConnection? connection,
    String label,
    String? active,
  ) {
    final selected =
        connection?.id == active || widget.store.connections.length == 1;
    return appOptionTile(
      key: ValueKey('account-option-${connection?.id}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: connection == null ? null : ExchangeIcon(connection.exchange),
      title: AppMenuSelection(
        selected: selected,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyles.bodyMedium),
            if (connection != null) ...[
              const SizedBox(height: 4),
              _accountTotal(connection),
            ],
          ],
        ),
      ),
      onTap: () => setState(() => _connection = connection?.id),
    );
  }

  Widget _accountTotal(ExchangeConnection c) {
    final snapshot = widget.store.snapshot(c.id);
    final known =
        widget.store.storageError == null &&
        !widget.store.errors.containsKey(c.id) &&
        snapshot != null &&
        snapshot.complete;
    return SensitiveText(
      _summaryMoney(known ? snapshot.totalUsd : null),
      style: TextStyles.body13,
      fitWidth: true,
    );
  }

  List<Widget> _connectionDetails(
    ExchangeConnection connection, {
    required bool last,
  }) {
    final store = widget.store;
    if (store.syncing &&
        store.snapshot(connection.id) == null &&
        !store.errors.containsKey(connection.id)) {
      return const [];
    }
    final details = switch (_tab) {
      1 => _balances(connection),
      2 => _positions(connection),
      _ => [_overview(connection)],
    };
    // 账户标题到内容与主要组件一致，后续卡片使用紧凑间距。
    return [
      for (final (index, detail) in details.indexed) ...[
        if (last && detail is _CryptoEmptyResults)
          detail
        else ...[
          SizedBox(
            height: index == 0 ? AppLayout.sectionGap : AppLayout.listItemGap,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: detail,
          ),
        ],
      ],
    ];
  }

  Future<void> _showConnectionMenu(
    BuildContext anchor,
    ExchangeConnection c,
  ) async {
    final removeLabel = L10n.t('cryptoRemove');
    final menuTextStyle = DefaultTextStyle.of(anchor).style
        .merge(TextStyles.bodyRegular)
        .copyWith(color: AppColors.danger);
    final action = await showAppMenu<String>(
      context: anchor,
      menuPadding: const EdgeInsets.symmetric(vertical: 4),
      constraints: appTextMenuConstraints(anchor, [removeLabel], menuTextStyle),
      items: [
        PopupMenuItem(
          value: 'remove',
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Center(
            child: Text(
              removeLabel,
              textAlign: TextAlign.center,
              style: menuTextStyle,
            ),
          ),
        ),
      ],
    );
    if (anchor.mounted && action == 'remove') await _remove(c);
  }

  Widget _connectionStatus(ExchangeConnection c, {required bool showTotal}) {
    final error = widget.store.errors[c.id];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(
            start: 16,
            end: AppLayout.portfolioActionInset,
          ),
          child: Row(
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
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.name, style: TextStyles.subtitle),
                    if (showTotal) _accountTotal(c),
                  ],
                ),
              ),
              Builder(
                builder: (anchor) => portfolioActionButton(
                  key: ValueKey('account-menu-${c.id}'),
                  tooltip: L10n.t('opMoreActions'),
                  icon: Icons.more_horiz,
                  onPressed: () => _showConnectionMenu(anchor, c),
                ),
              ),
            ],
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, AppLayout.sectionGap, 16, 0),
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
      return [
        _emptyResults(
          L10n.t('cryptoNoBalances'),
          _search.isNotEmpty || _hideSmall
              ? Icons.search_off_outlined
              : Icons.wallet_outlined,
        ),
      ];
    }
    return balances
        .map(
          (b) => _card(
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
        )
        .toList();
  }

  List<Widget> _positions(ExchangeConnection c) {
    if (c.exchange == CryptoExchange.binance &&
        c.role == CryptoAccountRole.lead &&
        c.leadMarket == CryptoLeadMarket.spot) {
      return [
        _CryptoEmptyResults(
          title: L10n.t('cryptoSpotLeadNoContracts'),
          icon: Icons.info_outlined,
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
        _card(_row(_walletLabel(wallet), _money(wallet.equityUsd))),
      if (positions.isEmpty)
        _emptyResults(
          L10n.t('cryptoNoPositions'),
          _search.isNotEmpty
              ? Icons.search_off_outlined
              : Icons.candlestick_chart_outlined,
        ),
      for (final p in positions)
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _row(
                p.symbol,
                L10n.t(p.isLong ? 'cryptoLong' : 'cryptoShort'),
                valueColor: p.isLong ? AppColors.rise : AppColors.fall,
                sensitive: false,
              ),
              _row(
                L10n.t('cryptoQuantity'),
                '${_decimal(p.quantity, grouped: p.unit != 'contracts')} ${p.unit == 'contracts' ? L10n.t('cryptoUnitContracts') : p.unit}',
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
    // 相邻行各留一半内部间距，首尾由卡片补足至 8 点。
    padding: const EdgeInsets.symmetric(vertical: AppLayout.listItemGap / 2),
    child: LayoutBuilder(
      builder: (context, constraints) {
        // 标签与数值字号不同，但使用同一行高，避免两侧视觉行距不同。
        final valueStyle = TextStyles.subtitle.copyWith(
          color: valueColor,
          height: 1.2,
        );
        final labelStyle = TextStyles.bodySmall.copyWith(height: 14 * 1.2 / 12);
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

        final labelText = Text(label, style: labelStyle);
        final valueWidth = textWidth(value, valueStyle);
        // 超长金额单独占一行时，让单位从下一行开始，避免末尾空格溢出。
        final separator = value.lastIndexOf(' ');
        final display =
            separator > 0 &&
                valueWidth > constraints.maxWidth &&
                textWidth(value.substring(0, separator), valueStyle) >
                    constraints.maxWidth
            ? value.replaceRange(separator, separator + 1, '\n')
            : value;
        final Widget valueText = sensitive
            ? SensitiveText(
                display,
                textAlign: TextAlign.end,
                style: valueStyle,
                softWrap: true,
              )
            : Text(
                display,
                textAlign: TextAlign.end,
                style: valueStyle,
                softWrap: true,
              );
        if (textWidth(label, labelStyle) + 8 + valueWidth >
            constraints.maxWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              labelText,
              const SizedBox(height: AppLayout.listItemGap),
              valueText,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: labelText),
            const SizedBox(width: 8),
            valueText,
          ],
        );
      },
    ),
  );
  Widget _card(Widget child) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: 12,
      vertical: AppLayout.sectionGap - AppLayout.listItemGap / 2,
    ),
    decoration: BoxDecoration(
      color: CryptoStyle.panel,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: CryptoStyle.panelBorder,
        width: AppBorders.width,
      ),
    ),
    child: child,
  );
  Future<void> _manualRefresh() async {
    setState(() => _manualRefreshes++);
    try {
      await (widget.onRefresh ?? widget.store.refresh)();
      if (!mounted) return;
      if (widget.store.errors.isNotEmpty) {
        CenterToast.error(
          context,
          cryptoError(widget.store.errors.values.first),
        );
      } else if (widget.store.incomplete) {
        CenterToast.warning(context, L10n.t('analysisUnavailable'));
      } else {
        CenterToast.success(context, L10n.t('operationCompleted'));
      }
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    } finally {
      if (mounted) setState(() => _manualRefreshes--);
    }
  }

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
      if (mounted) CenterToast.success(context, L10n.t('resultDeleteSuccess'));
      if (mounted && _connection == c.id) setState(() => _connection = null);
    } catch (error) {
      if (mounted) {
        CenterToast.error(context, cryptoError(error));
      }
    }
  }
}

/// 单个账户内紧凑显示，列表末尾由 SliverEmptyState 占满剩余区域。
class _CryptoEmptyResults extends StatelessWidget {
  final String title;
  final IconData icon;
  final VoidCallback? onClear;

  const _CryptoEmptyResults({
    required this.title,
    required this.icon,
    this.onClear,
  });

  Widget get prompt => EmptyStateWidget(icon: icon, title: title);
  Widget? get reset => onClear == null
      ? null
      : TextButton(onPressed: onClear, child: Text(L10n.t('activityAll')));

  @override
  Widget build(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, children: [prompt, ?reset]);
}
