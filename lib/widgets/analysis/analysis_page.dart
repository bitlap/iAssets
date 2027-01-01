import '../common/app_press_motion.dart';
import '../common/ordered_notes.dart';
import 'analysis_amount.dart';
import '../common/scroll_edges.dart';
import '../pro/pro_page.dart';
import '../common/app_action_button.dart';
import '../common/app_tap_surface.dart';
import '../common/app_filter_tabs.dart';
import '../../services/pro_service.dart';
import '../../services/icloud_storage.dart';
import '../../utils/asset_forecast.dart';
import '../common/data_load_status.dart';
import '../asset/asset_style.dart';
import '../../utils/dividend_groups.dart';
import '../../utils/annual_dividend_contribution.dart';
import 'annual_dividend_card.dart';
import 'stock_income_details.dart';
import '../stock/trading_account.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../l10n/l10n.dart';
import '../../models/deposit_term.dart';
import '../../models/dividend_announcement.dart';
import '../../models/stock_model.dart';
import '../../services/deposit_reminders.dart';
import '../../services/dividend_announcement_service.dart';
import '../../services/privacy_service.dart';
import '../../services/serde/closed_position.dart';
import '../../services/settings_service.dart';
import '../../utils/annual_income.dart';
import '../../utils/monthly_stock_income.dart';
import '../../services/serde/stock_snapshot.dart';
import '../../utils/monthly_income_review.dart';
import 'monthly_income_review_card.dart';
import '../../utils/center_toast.dart';
import '../../utils/currency_util.dart';
import '../../utils/date_time_util.dart';
import '../../utils/dividend_analysis.dart';
import '../../utils/market_util.dart';
import '../../utils/income_comparison.dart';
import '../common/chart_period.dart';
import '../asset/term_sheet.dart';
import '../common/action_sheet.dart';
import '../common/app_borders.dart';
import '../common/app_colors.dart';
import '../common/app_filter_dropdown.dart';
import '../common/app_popup_menu.dart';
import '../common/app_menu_selection.dart';
import '../common/app_option_tile.dart';
import '../common/app_ui.dart';
import '../common/portfolio_summary_content.dart';
import '../common/currency_selector.dart';
import '../common/demo_scope.dart';
import '../common/detail_panel.dart';
import '../common/empty_state_widget.dart';
import '../common/floating_bottom_bar.dart';
import '../common/form_sheet.dart';
import '../common/monthly_amount_chart.dart';
import '../common/portfolio_panes.dart';
import '../common/sensitive_text.dart';
import '../common/sliver_empty_state.dart';
import '../dividend/dividend_announcement_sheet.dart';
import '../dividend/dividend_announcement_fields.dart';
import '../dividend/dividend_record_sheet.dart';
import '../dividend/global_dividend_page.dart';
import '../stock/holding_summary_row.dart';
import '../stock/stock_detail_row.dart';
import '../stock/stock_entry_header.dart';
import '../stock/stock_card_identity.dart';
import 'analysis_tabs.dart';
import 'zoomable_heatmap.dart';
import '../common/detail_list_sheet.dart';
import 'income_filters.dart';
import 'income_review_sheet.dart';

import '../../config/app_config.dart';
import '../../models/asset_account.dart';
import '../../models/asset_category.dart';
import '../../services/asset_history.dart';
import '../../services/stock_close_backfill.dart';
import '../../services/exchange_rate_service.dart';
import '../../utils/asset_calculator.dart';

part 'analysis_insights.dart';
part 'overview.dart';
part 'forecast.dart';

enum ValuationStatus {
  checkingAccess,
  accessFailed,
  cryptoTimeout,
  cryptoIncomplete,
  stockTimeout,
  stockIncomplete,
  unavailable,
  ready;

  String? get warning => switch (this) {
    accessFailed => L10n.t('proVerificationError'),
    cryptoTimeout =>
      "${L10n.t('cryptoTitle')} · ${L10n.t('cryptoErrorTimeout')}",
    cryptoIncomplete =>
      "${L10n.t('cryptoTitle')} · ${L10n.t('cryptoIncomplete')}",
    stockTimeout => "${L10n.t('homeTitle')} · ${L10n.t('operationTimeout')}",
    stockIncomplete =>
      "${L10n.t('homeTitle')} · ${L10n.t('analysisUnavailable')}",
    _ => null,
  };
}

typedef DashboardInput = ({
  Future<(List<AssetBase>, List<AssetCategory>)> Function() load,
  double stockValue,
  double cryptoUsd,
  bool includeCrypto,
  ValuationStatus status,
  bool loading,
  bool sampling,
  bool demo,
  int historyRevision,
  Future<List<PortfolioDay>> Function() loadHistory,
  Future<bool> Function() refresh,
});

Widget _analysisPlaceholder(
  BuildContext context,
  RefreshCallback refresh,
  Widget child, {
  Widget? filters,
  bool reading = false,
}) => PortfolioPanes(
  reading: reading,
  onRefresh: refresh,
  slivers: [
    if (filters != null)
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: filters,
        ),
      ),
    SliverEmptyState(
      bottomInset: FloatingBottomBar.contentInset(context),
      child: child,
    ),
  ],
);

Widget _emptyAnalysis(
  BuildContext context,
  RefreshCallback refresh,
  IconData icon, {
  String title = 'profitNoData',
  VoidCallback? onAddStock,
  Widget? filters,
}) => _analysisPlaceholder(
  context,
  refresh,
  onAddStock == null
      ? EmptyStateWidget(icon: icon, title: L10n.t(title))
      : EmptyAddAction(
          label: L10n.t('addStockMethodTitle'),
          onAdd: onAddStock,
          child: EmptyStateWidget(
            icon: icon,
            title: L10n.t(title),
            padding: EdgeInsets.zero,
          ),
        ),
  filters: filters,
);

bool _hasValuation(PortfolioDay day, bool includeCrypto) =>
    day.legacy?.isNotEmpty == true ||
    day.amounts.keys.any((key) => includeCrypto || key.kind != 'crypto');

/// 资产总览、收益日历、实际到账统计和持仓分析。公告从不写入资产或实际股息记录。
class AnalysisPage extends StatefulWidget {
  final DashboardInput? dashboard;
  final VoidCallback? onAddStock;
  final String? Function()? stockValuationIssue;
  final StockSnapshot? stockLedger;
  final Future<List<ProfitSnapshot>> Function({required String targetCurrency})?
  loadAnnualCloses;
  final List<ClosedPosition> closed;
  final List<StockModel> stocks;
  final Map<String, List<OperationRecord>> operations;
  final Map<String, List<DividendRecord>> dividends;
  final String currency;
  final bool active;

  /// Null while the stock records are loading, false when the read failed.
  final bool? stockRecordsReady;
  final bool currencyInHeader;
  final ValueChanged<String> onCurrencyChanged;
  final void Function(StockModel, DividendRecord?) onRegister;
  final DividendAnnouncementService? service;
  final ValueChanged<DateTime>? onDataUpdated;
  final Future<void> Function()? onRefreshRecords;
  final Future<List<DepositTerm>> Function()? loadTerms;
  final VoidCallback? onCrypto;
  final ValueChanged<String>? onDeposit;
  const AnalysisPage({
    super.key,
    this.dashboard,
    this.onAddStock,
    this.stockValuationIssue,
    this.stockLedger,
    this.loadAnnualCloses,
    this.closed = const [],
    required this.stocks,
    required this.operations,
    required this.dividends,
    required this.currency,
    required this.active,
    this.stockRecordsReady = true,
    this.currencyInHeader = false,
    required this.onCurrencyChanged,
    required this.onRegister,
    this.service,
    this.onDataUpdated,
    this.onRefreshRecords,
    this.loadTerms,
    this.onCrypto,
    this.onDeposit,
  });
  @override
  State<AnalysisPage> createState() => AnalysisPageState();
}

class AnalysisPageState extends State<AnalysisPage>
    with AutomaticKeepAliveClientMixin {
  late final DividendAnnouncementService _service =
      widget.service ?? DividendAnnouncementService();
  final Map<String, DividendAnnouncementResult> _results = {};
  late final StreamSubscription<(String, DividendAnnouncementResult)> _updates;
  static final _key = DividendAnnouncementService.securityKey;
  Map<String, DividendEstimateOverride> _overrides = {};
  late final _estimateRevision =
      DemoScope.read(context)?.dividendEstimatesRevision ??
      SettingsService.dividendEstimatesRevision;
  final _pages = PageController(keepPage: false);
  int get _offset => widget.dashboard == null ? 0 : 2;
  late int _visibleTab = -_offset;
  (List<AssetBase>, List<AssetCategory>)? _balances;
  int _balanceRequest = 0;
  bool _balanceError = false;
  bool _balancesLoading = true;
  bool _dashboardRefreshing = false;
  int _analysisRefreshes = 0;
  Future<void> _loadBalances() async {
    final input = widget.dashboard;
    if (input == null) return;
    final request = ++_balanceRequest;
    if (!_balancesLoading) setState(() => _balancesLoading = true);
    try {
      final data = await input.load();
      if (mounted && request == _balanceRequest) {
        setState(() {
          _balances = data;
          _balanceError = false;
        });
      }
    } catch (_) {
      if (mounted && request == _balanceRequest) {
        setState(() {
          _balanceError = true;
        });
      }
    } finally {
      if (mounted && request == _balanceRequest) {
        setState(() => _balancesLoading = false);
      }
    }
  }

  int _request = 0;
  bool _loading = false;
  bool _weekOnly = true;
  DateTime _selected = DateUtils.dateOnly(DateTime.now());
  late DateTime _month = DateTime(_selected.year, _selected.month);
  PositionScope _scope = PositionScope.all;
  int _year = DateTime.now().year;
  bool _annualFiltersExpanded = false;
  StockPeriods _periods = const StockPeriods.empty();
  List<StockMonth> get _stockMonths => _periods.months;
  AnnualIncome? _previousIncome;
  final _detailsHeading = GlobalKey();
  bool _revealDetails = false;
  void _locateDetails() {
    if (!_revealDetails ||
        _annualLoading ||
        _termsLoading ||
        _stockRecordsLoading) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_revealDetails || _visibleTab != 2) return;
      final anchor = _detailsHeading.currentContext;
      if (anchor == null) return;
      _revealDetails = false;
      revealVertically(anchor);
    });
  }

  int _annualRead = 0;
  bool _annualLoading = false, _annualFailed = false;

  Future<void> _readAnnual() async {
    final load = widget.loadAnnualCloses;
    if (!widget.active ||
        load == null ||
        (_visibleTab != 2 &&
            !(widget.dashboard != null && _visibleTab == -_offset))) {
      return;
    }
    final generation = ++_annualRead;
    final currency = widget.currency;
    _annualLoading = true;
    try {
      final points = await load(targetCurrency: currency);
      if (!mounted || generation != _annualRead) return;
      final ledger =
          widget.stockLedger ??
          StockSnapshot(
            widget.stocks,
            widget.operations,
            widget.dividends,
            closed: widget.closed,
          );
      final demo = DemoScope.read(context);
      final months = await readStockIncome(
        points,
        ledger,
        currency,
        demo?.now ?? DateTime.now(),
        demo: demo != null,
        recover: _visibleTab == 2 && widget.stockLedger != null,
      );
      if (!mounted || generation != _annualRead) return;
      setState(() {
        _periods = StockPeriods(
          months,
          points,
          ledger,
          currency,
          demo?.now ?? DateTime.now(),
          demo: demo != null,
        );
        _annualFailed = _annualLoading = false;
      });
    } catch (_) {
      if (!mounted || generation != _annualRead) return;
      setState(() {
        _annualFailed = true;
        _annualLoading = false;
      });
    }
  }

  int? _selectedMonth;
  final _monthlyReviewAnchor = GlobalKey();

  void _selectReviewMonth(
    int? month, {
    bool wide = false,
    bool reveal = false,
  }) {
    final reviewContext = _monthlyReviewAnchor.currentContext;
    final position = reviewContext == null
        ? null
        : Scrollable.maybeOf(reviewContext)?.position;
    setState(() => _selectedMonth = month);
    if (month != null && (!reveal || wide)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (month == null) {
        // A narrow list may have recycled the chart; restore the year overview.
        // The wide overview stays in place while only the right pane resets.
        if (!wide && position != null && position.hasPixels) {
          if (MediaQuery.disableAnimationsOf(context)) {
            position.jumpTo(0);
          } else {
            position.animateTo(
              0,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
            );
          }
        }
        return;
      }
      final anchor = _monthlyReviewAnchor.currentContext;
      if (anchor != null) revealVertically(anchor);
    });
  }

  String? _selectedPositionKey, _chosenSecurity, _expandedSecurity;
  static const _defaultPayoutChange = 0;
  int _payoutChange = _defaultPayoutChange;
  final _calendarDetail = GlobalKey();
  final _holdingDetail = GlobalKey();
  final _holdingSelection = GlobalKey();
  var _dividendPage = GlobalKey<GlobalDividendPageState>();
  final _plans = <String, MaturityPlan>{};
  IncomeSource _annualSource = IncomeSource.all;
  IncomeRange _upcomingRange = IncomeRange.initial;
  String _requestedStocks = '';
  DateTime? _lastDataRequest;
  // 网络请求和源状态按证券去重，公告金额及登记状态仍按持仓计算。
  Iterable<StockModel> get _securities =>
      {for (final s in widget.stocks) _key(s): s}.values;
  String get _signature =>
      _securities.map((s) => '${s.securityKey}/${s.isCustom}').join('|');
  @override
  bool get wantKeepAlive => true;
  @override
  void initState() {
    super.initState();
    unawaited(_readAnnual());
    _updates = _service.updates.listen((update) {
      // 股票页可能先拿到仍在本页队列末尾的公告。
      if (mounted &&
          (widget.active || _loading) &&
          widget.stocks.any((s) => _key(s) == update.$1)) {
        _accept(update.$1, update.$2);
      }
    });
    IcloudStorage.closeBackfillRevision.addListener(_readAnnual);
    _estimateRevision.addListener(_loadOverrides);
    unawaited(_loadOverrides());
    if (widget.active) {
      unawaited(reloadTerms());
      unawaited(refresh());
    }
  }

  List<DepositTerm> _terms = [];
  late bool _termsLoading = widget.loadTerms != null;
  bool _termError = false;

  VoidCallback? get _firstStockAction {
    final input = widget.dashboard;
    if (widget.stocks.isNotEmpty ||
        widget.stockRecordsReady != true ||
        _balancesLoading ||
        _balanceError ||
        _balances?.$1.isEmpty != true ||
        input == null ||
        input.loading ||
        input.sampling ||
        (input.includeCrypto && input.cryptoUsd != 0)) {
      return null;
    }
    return widget.onAddStock;
  }

  bool get _stockRecordsLoading => widget.stockRecordsReady == null;
  bool get _stockRecordsFailed => widget.stockRecordsReady == false;

  int _termGeneration = 0;
  IncomeSource _source = IncomeSource.all;
  void showForecastPreview() {
    if (widget.dashboard?.demo == true && _pages.hasClients) {
      _pages.jumpToPage(1);
    }
  }

  void showOverview() {
    if (widget.dashboard != null && _pages.hasClients && _pages.page != 0) {
      _pages.jumpToPage(0);
    }
  }

  void showCalendar() => setState(() {
    if (_pages.hasClients) _pages.jumpToPage(_offset);
    _source = IncomeSource.all;
  });
  Future<void> reloadTerms() => Future.wait([_loadBalances(), _loadTerms()]);
  Future<void> _loadTerms() async {
    if (widget.loadTerms == null) return;
    final token = ++_termGeneration;
    if (!_termsLoading) setState(() => _termsLoading = true);
    try {
      final terms = await widget.loadTerms!();
      if (!mounted || token != _termGeneration) return;
      setState(() {
        _terms = terms;
        _termsLoading = false;
        _termError = false;
      });
    } catch (_) {
      if (mounted && token == _termGeneration) {
        setState(() {
          _termsLoading = false;
          _termError = true;
        });
      }
    }
  }

  Future<void> _openTerm(DepositTerm term) async {
    if (await showTerm(context, term, widget.onDeposit) && mounted) {
      await reloadTerms();
      if (!mounted) return;
      final saved = _terms.where((t) => t.id == term.id && t.paid).firstOrNull;
      if (saved != null) {
        setState(() {
          _selected = saved.date;
          _month = DateTime(_selected.year, _selected.month);
        });
      }
    }
  }

  Future<void> openMaturities(Set<String> targets) async {
    await reloadTerms();
    if (!mounted) return;
    final matching = _terms
        .where((t) => targets.contains(DepositReminders.target(t.deposit)))
        .toList();
    setState(() {
      if (_pages.hasClients) _pages.jumpToPage(_offset);
      _source = _terms.isEmpty ? IncomeSource.all : IncomeSource.interest;
      _selected =
          matching.firstOrNull?.date ??
          DateTime.tryParse(targets.first.split('@').first) ??
          DateTime.now();
      _month = DateTime(_selected.year, _selected.month);
    });
    if (matching.length == 1) await _openTerm(matching.single);
    if (matching.length > 1 && mounted) {
      final chosen = await showAppBottomSheet<DepositTerm>(
        context: context,
        builder: (ctx) => AppActionSheet(
          detail: true,
          title: L10n.t('reminderTitle'),
          child: DetailPanel.options([
            for (final t in matching)
              detailOption(
                Icons.savings_outlined,
                t.deposit.name.isEmpty ? L10n.t('timeDeposit') : t.deposit.name,
                subtitle: _date(t.deposit.endDate),
                tap: () => Navigator.pop(ctx, t),
              ),
          ]),
        ),
      );
      if (chosen != null && mounted) await _openTerm(chosen);
    }
  }

  Future<void> _loadOverrides() async {
    final values =
        DemoScope.read(context)?.estimates ??
        await SettingsService.getDividendEstimates();
    if (mounted) setState(() => _overrides = values);
  }

  // 只清理离开的页面，保留跳转时为目标页面指定的股票、账户或到账记录。
  void _resetLeavingTab() {
    switch (_visibleTab) {
      case 0:
        _selected = DateUtils.dateOnly(DateTime.now());
        _month = DateTime(_selected.year, _selected.month);
        _weekOnly = true;
        _source = IncomeSource.all;
        _upcomingRange = IncomeRange.initial;
        _plans.clear();
      case 1:
        _chosenSecurity = _expandedSecurity = _selectedPositionKey = null;
        _payoutChange = _defaultPayoutChange;
      case 2:
        _revealDetails = false;
        _annualFiltersExpanded = false;
        _year = DateTime.now().year;
        _annualSource = IncomeSource.all;
        _scope = PositionScope.all;
        _selectedMonth = null;
      case 3:
        // 股息页与筛选标题各自维护选择和展开状态，重新按现有记录计算默认年份。
        _dividendPage = GlobalKey<GlobalDividendPageState>();
    }
  }

  @override
  void didUpdateWidget(AnalysisPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active && !widget.active) _resetLeavingTab();
    if (oldWidget.currency != widget.currency) _selectedMonth = null;
    final scopeChanged =
        oldWidget.currency != widget.currency ||
        oldWidget.dashboard?.demo != widget.dashboard?.demo;
    if (scopeChanged) {
      _annualRead++;
      _periods = const StockPeriods.empty();
      _previousIncome = null;
      _annualLoading = _annualFailed = false;
    }
    if (scopeChanged ||
        !oldWidget.active && widget.active ||
        !identical(oldWidget.stockLedger, widget.stockLedger) ||
        oldWidget.stockRecordsReady != widget.stockRecordsReady) {
      unawaited(_readAnnual());
    }
    if (widget.active && !oldWidget.active) {
      // Keep the last complete balances visible while refreshing on return.
      unawaited(_loadOverrides());
      unawaited(reloadTerms());
    }
    if (widget.active &&
        (!oldWidget.active || _requestedStocks != _signature) &&
        !_loading) {
      unawaited(refresh());
    }
  }

  void _reportTime(DateTime? time) {
    if (!mounted ||
        time == null ||
        (_lastDataRequest != null && !time.isAfter(_lastDataRequest!))) {
      return;
    }
    _lastDataRequest = time;
    widget.onDataUpdated?.call(time);
  }

  void _accept(String key, DividendAnnouncementResult result) {
    if (identical(_results[key], result)) return;
    setState(() => _results[key] = result);
    _reportTime(result.requestedAt);
  }

  Future<bool> refresh({bool force = false, bool notify = true}) async {
    if (_loading) return false;
    final generation = ++_request;
    final stocks = _securities;
    _requestedStocks = _signature;
    final queue = <StockModel>[];
    DateTime? latest;
    // 先扫完所有持仓的有效缓存，首帧就能显示，不占用网络请求名额。
    for (final stock in stocks) {
      final hit = _service.cached(stock);
      if (hit != null) {
        _results[_key(stock)] = hit;
        final time = hit.requestedAt;
        if (time != null && (latest == null || time.isAfter(latest))) {
          latest = time;
        }
      }
      if (force || hit == null) queue.add(stock);
    }
    // initState / didUpdateWidget 期间不能同步更新父级标题。
    if (latest != null) scheduleMicrotask(() => _reportTime(latest));
    setState(() => _loading = queue.isNotEmpty);
    if (queue.isEmpty && !force) return true;
    try {
      var next = 0;
      Future<void> worker() async {
        while (mounted && generation == _request && next < queue.length) {
          final stock = queue[next++];
          final result = await _service.fetch(stock, force: force);
          if (!mounted || generation != _request) return;
          _accept(_key(stock), result);
        }
      }

      // 保持最多三只并行，每只完成就更新，不等待同批的其他股票。
      await Future.wait(
        List.generate(math.min(3, queue.length), (_) => worker()),
      );
      if (!mounted || generation != _request) return false;
      final complete = !stocks.any((stock) {
        final status = _results[_key(stock)]?.status;
        return status == DividendSourceStatus.failed ||
            status == DividendSourceStatus.cached;
      });
      if (force && notify) {
        if (complete) {
          CenterToast.success(context, L10n.t('operationCompleted'));
        } else {
          CenterToast.warning(context, L10n.t('analysisUnavailable'));
        }
      }
      return complete;
    } catch (error) {
      if (!notify) rethrow;
      if (force && mounted) CenterToast.failure(context, error);
      return false;
    } finally {
      if (mounted && generation == _request) {
        setState(() => _loading = false);
        if (widget.active && _requestedStocks != _signature) {
          unawaited(refresh());
        }
      }
    }
  }

  @override
  void dispose() {
    ++_request;
    IcloudStorage.closeBackfillRevision.removeListener(_readAnnual);
    _pages.dispose();
    _estimateRevision.removeListener(_loadOverrides);
    _updates.cancel();
    if (widget.service == null) _service.dispose();
    super.dispose();
  }

  List<(StockModel, DividendAnnouncement)> get _announcements => [
    for (final stock in widget.stocks)
      for (final row
          in _results[_key(stock)]?.announcements ?? <DividendAnnouncement>[])
        (stock, row),
  ];
  List<(StockModel, DividendRecord)> get _records => [
    ..._activeRecords,
    for (final position in widget.closed)
      for (final row in position.dividends)
        if (!row.date.isAfter(DateTime.now())) (position.stock, row),
  ];
  List<(StockModel, DividendRecord)> get _activeRecords => [
    for (final stock in widget.stocks)
      for (final row
          in widget.dividends[stock.positionKey] ?? <DividendRecord>[])
        if (!row.date.isAfter(DateTime.now())) (stock, row),
  ];
  bool _sameDay(DateTime a, DateTime b) => DateUtils.isSameDay(a, b);
  bool _sameMonth(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month;
  String _date(DateTime? date) => date == null
      ? L10n.t('profitNoData')
      : DateFormat.yMd(L10n.intlLocale).format(date);
  String _money(double value, [String? currency]) =>
      CurrencyUtil.formatMoney(value, currency ?? widget.currency);
  double? _shares(StockModel stock, DividendAnnouncement row) =>
      dividendReferenceShares(
        stock,
        widget.operations[stock.positionKey] ?? [],
        row,
        row.estimateIn(_overrides, positionId: stock.positionId),
      );
  List<DividendRecord> _receipts(StockModel stock) => [
    ...?widget.dividends[stock.positionKey],
    for (final p in widget.closed)
      if (p.stock.symbol == stock.symbol &&
          p.stock.institutionId == stock.institutionId &&
          p.stock.marketType == stock.marketType &&
          p.stock.secid == stock.secid)
        ...p.dividends,
  ];
  // 每次构建只匹配一次公告与到账，避免每个日历格重扫全部平仓记录。
  List<(StockModel, DividendAnnouncement)> get _unrecorded {
    final receipts = <String, List<DividendRecord>>{};
    return [
      for (final (stock, event) in _announcements)
        if (!dividendAlreadyRecorded(
          event,
          receipts.putIfAbsent(stock.positionKey, () => _receipts(stock)),
        ))
          (stock, event),
    ];
  }

  DividendProjection _projection(StockModel stock, DividendAnnouncement row) =>
      DividendProjection(
        row,
        row.estimateIn(_overrides, positionId: stock.positionId),
      );

  String _displayGross(DividendProjection projection, double gross) =>
      '${projection.approximate ? '≈ ' : ''}${_money(gross, projection.currency)}';

  double? _gross(StockModel stock, DividendAnnouncement row) {
    final projection = _projection(stock, row);
    if (projection.registerAmount == null) return null;
    return projection.gross(_shares(stock, row));
  }

  ConvertedTotal _sum(Iterable<(double?, String?)> values) =>
      convertedTotal(values, widget.currency);

  // 汇总后再格式化，避免逐笔舍入。小额手续费最多显示四位小数。
  String _total(ConvertedTotal total, {bool signed = false, bool fee = false}) {
    if (total.counted == 0 && total.missing > 0) return '—';
    final money = fee
        ? CurrencyUtil.formatFee(total.amount, widget.currency)
        : CurrencyUtil.formatMoney(
            visibleAmount(total.amount),
            widget.currency,
            showPositiveSign: signed,
          );
    return total.missing > 0 ? '$money *' : money;
  }

  double _textWidth(BuildContext context, String label, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  void _showHoldings(String security, [String? position]) {
    setState(() {
      _chosenSecurity = _expandedSecurity = security;
      _selectedPositionKey = position;
    });
    _pages.jumpToPage(_offset + 1);
    _focusDetail(_holdingSelection);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return LayoutBuilder(builder: _buildPager);
  }

  Widget _buildPager(BuildContext context, BoxConstraints viewport) {
    return AnalysisPager(
      controller: _pages,
      overview: widget.dashboard != null,
      onPageChanged: (page) {
        final index = page - _offset;
        if (index == _visibleTab) return;
        setState(() {
          _resetLeavingTab();
          _visibleTab = index;
        });
        if (index == 2 || index == -_offset) unawaited(_readAnnual());
      },
      trailing: widget.currencyInHeader
          ? null
          : CurrencySelectorButton(
              currency: widget.currency,
              onTap: (ctx) => CurrencySelector.show(
                context: ctx,
                selectedCurrency: widget.currency,
                onCurrencyChanged: widget.onCurrencyChanged,
              ),
            ),
      itemBuilder: (context, page) {
        final index = page - _offset;
        if (index == -2) return _overview();
        if (index == -1) {
          return ListenableBuilder(
            listenable: ProService.instance,
            builder: (context, _) {
              final demo = widget.dashboard!.demo;
              if (!demo && !ProService.instance.isPro) {
                return ProGate.forecast(viewportHeight: viewport.maxHeight);
              }
              return ValueListenableBuilder(
                valueListenable: PrivacyService.instance.hideAmounts,
                builder: (context, hidden, _) {
                  if (hidden) {
                    return Center(
                      child: Text(
                        L10n.t('widgetHidden'),
                        style: TextStyles.body13Grey,
                      ),
                    );
                  }
                  final input = widget.dashboard!;
                  // Only a change of valuation scope invalidates the visible
                  // result. Refresh phases must not replace the route's state.
                  return _ForecastPage(
                    key: ValueKey((demo, widget.currency, input.includeCrypto)),
                    waiting:
                        _termsLoading ||
                        _stockRecordsLoading ||
                        demo && _balances == null ||
                        _dashboardRefreshing ||
                        input.sampling,
                    failed:
                        _termError ||
                        _stockRecordsFailed ||
                        demo && _balanceError,
                    revision: (
                      input.historyRevision,
                      // The stock page returns a new read-only map on every
                      // build. Compare the underlying records, not its identity.
                      Object.hashAll(_records),
                      Object.hashAll(
                        widget.stocks.map((s) => (s.positionKey, s.shares)),
                      ),
                      _request,
                      _loading,
                      _overrides,
                      _terms,
                      _balances,
                    ),
                    owner: this,
                  );
                },
              );
            },
          );
        }
        // Keep the same filter state when the last record disappears.
        final income = index == 0 || index == 2;
        final hasData = switch (index) {
          1 => widget.stocks.any((stock) => stock.shares > 0),
          3 => _records.isNotEmpty,
          _ =>
            widget.stocks.isNotEmpty ||
                widget.closed.isNotEmpty ||
                _terms.isNotEmpty ||
                (index == 2 && _stockMonths.isNotEmpty),
        };
        if (!hasData) {
          final loading =
              _stockRecordsLoading ||
              (income && _termsLoading) ||
              (index == 2 && _annualLoading);
          final failed =
              _stockRecordsFailed ||
              (income && _termError) ||
              (index == 2 && _annualFailed);
          Future<void> refreshEmpty() async {
            await widget.onRefreshRecords?.call();
            if (mounted) await _refreshAll();
          }

          if (loading || failed) {
            return _analysisPlaceholder(
              context,
              refreshEmpty,
              reading: loading,
              loading
                  ? const SizedBox.shrink()
                  : TextButton(
                      onPressed: refreshEmpty,
                      child: Text(L10n.t('activityRetry')),
                    ),
            );
          }
          if (index == 0) {
            return _emptyAnalysis(
              context,
              refreshEmpty,
              Icons.event_note_outlined,
              onAddStock: widget.onAddStock,
              filters: Column(
                children: [
                  _calendarToolbar(DateUtils.dateOnly(DateTime.now()), 0),
                  _monthBar(),
                  _upcomingFilters(),
                ],
              ),
            );
          }
          if (index == 1) {
            return _emptyAnalysis(
              context,
              refreshEmpty,
              Icons.candlestick_chart_outlined,
              title: 'homeEmptyTitle',
              onAddStock: widget.stocks.isEmpty ? widget.onAddStock : null,
            );
          }
          if (index == 2) {
            return LayoutBuilder(
              builder: (context, box) => _emptyAnalysis(
                context,
                refreshEmpty,
                Icons.bar_chart_outlined,
                onAddStock: widget.onAddStock,
                filters: _annualFilters(
                  _annualYears(DateTime.now()),
                  PortfolioPanes.fits(context, box),
                ),
              ),
            );
          }
          // Dividend records own their filters, including the empty year list.
        }
        if (index == 3) {
          return GlobalDividendPage(
            key: _dividendPage,
            onEmptyAdd: hasData
                ? null
                : widget.stocks.isEmpty
                ? widget.onAddStock
                : showAddDividendPicker,
            onHoldings: (stock) => _showHoldings(stock.securityKey),
            onSecurityHoldings: _showHoldings,
            closed: widget.closed,
            embedded: true,
            stocks: widget.stocks,
            operationRecords: widget.operations,
            dividendRecords: widget.dividends,
            selectedCurrency: widget.currency,
            onRefresh: widget.onRefreshRecords,
          );
        }
        return LayoutBuilder(
          builder: (context, box) {
            final wide = PortfolioPanes.fits(context, box);
            return switch (index) {
              0 => _calendar(wide),
              1 => _holdings(wide),
              _ => _annual(wide, box.maxHeight),
            };
          },
        );
      },
    );
  }

  Future<void> _refreshAll() async {
    setState(() => _analysisRefreshes++);
    try {
      await Future.wait([reloadTerms(), refresh(force: true), _readAnnual()]);
    } finally {
      if (mounted) setState(() => _analysisRefreshes--);
    }
  }

  Future<void> _refreshDashboard() async {
    if (_dashboardRefreshing) return;
    setState(() => _dashboardRefreshing = true);
    try {
      // Announcements and statistics are independent of the portfolio sample.
      unawaited(_readAnnual());
      unawaited(_loadTerms());
      unawaited(
        refresh(force: true, notify: false).catchError((Object error) {
          debugPrint('[Announcements] refresh: ${error.runtimeType}');
          return false;
        }),
      );
      final results = await Future.wait([
        widget.dashboard!.refresh(),
        _loadBalances().then((_) => !_balanceError),
      ]);
      if (!mounted || !widget.active) return;
      if (results.every((complete) => complete)) {
        CenterToast.success(context, L10n.t('operationCompleted'));
      } else {
        CenterToast.warning(
          context,
          widget.stockValuationIssue?.call() ??
              widget.dashboard?.status.warning ??
              L10n.t('analysisUnavailable'),
        );
      }
    } catch (error) {
      if (mounted && widget.active) CenterToast.failure(context, error);
    } finally {
      if (mounted) setState(() => _dashboardRefreshing = false);
    }
  }

  Widget _sections(
    bool wide,
    List<Widget> overview,
    List<Widget> detail, {
    Widget? empty,
    bool reading = false,
    Key? detailKey,
    List<Widget> footer = const [],
  }) => PortfolioPanes(
    onRefresh: _refreshAll,
    reading: reading,
    showRefreshStatus: _analysisRefreshes > 0,
    slivers: wide
        ? _sectionSlivers(overview)
        : _sectionSlivers(
            [...overview, _gap(), ...detail],
            empty: empty,
            footer: footer,
          ),
    details: wide
        ? _sectionSlivers(detail, empty: empty, footer: footer)
        : null,
    detailKey: detailKey,
  );

  // 只有末尾空区占满剩余高度，夹在两段内容间的提示保持紧凑。
  List<Widget> _sectionSlivers(
    List<Widget> content, {
    Widget? empty,
    List<Widget> footer = const [],
  }) {
    const padding = EdgeInsets.symmetric(horizontal: 16);
    final inset = FloatingBottomBar.contentInset(context);
    // A separate sliver keeps the jump target mounted even beyond the lazy list.
    final anchor = empty == null
        ? content.indexWhere((w) => w.key == _detailsHeading)
        : -1;
    return [
      if (anchor >= 0) ...[
        SliverPadding(
          padding: padding,
          sliver: SliverList.list(children: content.take(anchor).toList()),
        ),
        SliverPadding(
          padding: padding,
          sliver: SliverToBoxAdapter(child: content[anchor]),
        ),
      ],
      SliverPadding(
        padding: padding,
        sliver: SliverList.list(
          children: [
            ...content.skip(anchor + 1),
            if (empty == null) ...[...footer, SizedBox(height: inset)],
          ],
        ),
      ),
      if (empty != null)
        SliverPadding(
          padding: padding,
          sliver: SliverEmptyState(
            bottomInset: inset,
            footer: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: footer,
            ),
            child: empty,
          ),
        ),
    ];
  }

  Widget _gap([double height = AppLayout.sectionGap]) =>
      SizedBox(height: height);

  // 间距由父级单独控制，避免标题内边距、列表尾间距重复叠加。
  Widget _cardList(List<Widget> cards) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppLayout.listItemGap,
    children: cards,
  );
  Widget _panel(
    Widget child, {
    Key? key,
    bool fill = false,
    bool selected = false,
  }) => Container(
    key: key,
    width: double.infinity,
    alignment: AlignmentDirectional.centerStart,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: selected
          ? Color.alphaBlend(
              AppColors.accent.withValues(alpha: .09),
              AppColors.surface,
            )
          : fill
          ? AppColors.surfaceMuted
          : AppColors.surface,
      borderRadius: BorderRadius.circular(AppLayout.cardRadius),
      border: Border.all(
        color: selected ? AppColors.accent : AppColors.border,
        width: AppBorders.width,
      ),
    ),
    child: DefaultTextHeightBehavior(
      textHeightBehavior: const TextHeightBehavior(
        applyHeightToFirstAscent: false,
        applyHeightToLastDescent: false,
        leadingDistribution: TextLeadingDistribution.even,
      ),
      // 并排卡片等高时，正文按内容收缩并居中，不把额外高度留在底部。
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [child],
      ),
    ),
  );
  Widget _heading(String title, {Widget? trailing}) => Row(
    children: [
      Expanded(child: Text(title, style: TextStyles.sectionTitle)),
      ?trailing,
    ],
  );
  Widget _line(
    String label,
    String value, {
    bool sensitive = false,
    Color? color,
  }) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: Text(label, style: TextStyles.body13Grey)),
      const SizedBox(width: AppLayout.sectionGap),
      Expanded(
        child: Align(
          alignment: AlignmentDirectional.topEnd,
          child: sensitive
              ? SensitiveText(
                  value,
                  textAlign: TextAlign.end,
                  style: TextStyles.body13.copyWith(color: color),
                )
              : Text(
                  value,
                  textAlign: TextAlign.end,
                  style: TextStyles.body13.copyWith(color: color),
                ),
        ),
      ),
    ],
  );
  Widget _metric(
    String label,
    String value,
    String hint,
    Color color, {
    String? change,
    bool framed = true,
  }) {
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyles.caption),
        _gap(AppLayout.listItemGap),
        SensitiveText(
          value,
          style: TextStyles.headline.copyWith(color: color),
          fitWidth: true,
        ),
        if (hint.isNotEmpty) ...[
          _gap(4),
          if (change == null)
            Text(hint, style: TextStyles.caption)
          else
            Wrap(
              spacing: 4,
              children: [
                Text(hint, style: TextStyles.caption),
                SensitiveText(
                  change,
                  style: TextStyles.caption.copyWith(color: AppColors.accent),
                ),
              ],
            ),
        ],
      ],
    );
    return framed
        ? _panel(content)
        : Align(alignment: AlignmentDirectional.centerStart, child: content);
  }

  Widget _metrics(Widget first, Widget second) => LayoutBuilder(
    builder: (context, c) =>
        c.maxWidth < 340 || MediaQuery.textScalerOf(context).scale(14) > 20
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, _gap(), second],
          )
        : IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: first),
                const SizedBox(width: 8),
                Expanded(child: second),
              ],
            ),
          ),
  );

  void _focusDetail(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final anchor = key.currentContext;
      if (anchor != null && anchor.mounted) {
        revealVertically(anchor, alignment: .05);
      }
    });
  }

  Widget _calendarToolbar(DateTime today, int reviewCount) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Row(
      key: const ValueKey('calendar-toolbar'),
      children: [
        Expanded(
          flex: 2,
          child: appPressTile(
            key: const ValueKey('income-review'),
            onTap: () =>
                showIncomeReview(context, () => _reviewItems(today), today),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                spacing: 4,
                children: [
                  const Icon(
                    Icons.update_rounded,
                    size: 17,
                    color: AppColors.warning,
                  ),
                  Flexible(
                    flex: 3,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          L10n.t('incomeReviewTitle'),
                          style: TextStyles.body13Bold,
                        ),
                        Text(
                          IncomeRange.initial.pastLabel,
                          style: TextStyles.caption,
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: Text(
                      _count(reviewCount),
                      style: TextStyles.body13.copyWith(
                        color: AppColors.accent,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: 16,
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: IncomeRangeFilters(
            today: today,
            range: _upcomingRange,
            onChanged: (range) => setState(() => _upcomingRange = range),
            past: false,
            source: _source,
            onSourceChanged: (source) => setState(() => _source = source),
            showRanges: false,
            showPeriod: false,
          ),
        ),
      ],
    ),
  );

  Widget _upcomingFilters() => IncomeRangePills(
    prefix: 'upcoming',
    range: _upcomingRange,
    onChanged: (range) => setState(() => _upcomingRange = range),
  );

  Widget _calendar(bool wide) {
    final calendar = MaterialLocalizations.of(context);
    final offset = DateUtils.firstDayOffset(
      _month.year,
      _month.month,
      calendar,
    );
    final days = DateUtils.getDaysInMonth(_month.year, _month.month);
    final dividends = _source != IncomeSource.interest;
    final scheduleLoading =
        (_source != IncomeSource.dividend && _termsLoading) ||
        (dividends && (_stockRecordsLoading || _loading));
    final scheduleFailed =
        (_source != IncomeSource.dividend && _termError) ||
        (dividends && _stockRecordsFailed);
    final combined =
        _source == IncomeSource.interest ||
        (_source == IncomeSource.all && _terms.isNotEmpty);
    final terms = _terms
        .where(
          (t) =>
              combined &&
              _sameMonth(t.date, _month) &&
              (!t.paid || !t.date.isAfter(DateTime.now())),
        )
        .toList();
    final selectedTerms = terms
        .where((t) => _sameDay(t.date, _selected))
        .toList();
    final actual = _records
        .where((e) => dividends && _sameMonth(e.$2.date, _month))
        .toList();
    final outstanding = _unrecorded;
    final events = dividends
        ? outstanding
        : <(StockModel, DividendAnnouncement)>[];
    final paidDays = actual.map((row) => row.$2.date.day).toSet();
    final eventDays = <int>{
      for (final (_, event) in events)
        if (event.calendarDate != null &&
            _sameMonth(event.calendarDate!, _month))
          event.calendarDate!.day,
    };
    for (final term in terms) {
      (term.paid ? paidDays : eventDays).add(term.date.day);
    }
    final pending = events
        .where(
          (e) =>
              e.$2.announcementConfirmed &&
              e.$2.paymentDate != null &&
              _sameMonth(e.$2.paymentDate!, _month),
        )
        .toList();
    final received = _sum([
      ...actual.map((e) => (e.$2.afterTaxAmount, e.$2.currency)),
      for (final t in terms)
        if (t.paid) (t.amount, t.deposit.currency),
    ]);
    final forecast = _sum([
      ...pending.map(
        (e) => (_gross(e.$1, e.$2), _projection(e.$1, e.$2).currency),
      ),
      for (final t in terms)
        if (!t.paid) (t.amount, t.deposit.currency),
    ]);
    String check(int n) =>
        "${L10n.t('incomeReview')} (${CurrencyUtil.formatDecimal(n.toDouble(), digits: 0)})";
    final selectedRecords = actual
        .where((e) => _sameDay(e.$2.date, _selected))
        .toList();
    final selectedEvents = events
        .where(
          (e) =>
              e.$2.calendarDate != null &&
              _sameDay(e.$2.calendarDate!, _selected),
        )
        .toList();
    final today = DateUtils.dateOnly(DateTime.now());
    final review = _reviewItems(today);
    final reviewCount = review
        .where((item) => IncomeRange.initial.includesPast(item.date, today))
        .length;
    bool upcomingDate(DateTime? d) =>
        d != null &&
        !_sameDay(d, _selected) &&
        isUpcomingDividendDate(d, today, _upcomingRange.days);
    final upcoming = <(DateTime, Widget)>[
      for (final (stock, event) in events)
        if (upcomingDate(event.calendarDate))
          (event.calendarDate!, _announcementCard(stock, event)),
      if (combined)
        for (final term in _terms)
          if (!term.paid && upcomingDate(term.date))
            (term.date, _termCard(term)),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final hasProblems = _securities.any(
      (s) => {
        DividendSourceStatus.failed,
        DividendSourceStatus.unsupported,
        DividendSourceStatus.cached,
      }.contains(_results[_key(s)]?.status),
    );
    final overview = <Widget>[
      if (_termError)
        TextButton(
          onPressed: reloadTerms,
          child: Text(L10n.t('activityRetry')),
        ),
      _panel(
        key: const ValueKey('calendar-summary'),
        _metrics(
          _metric(
            L10n.t(combined ? 'incomeReceived' : 'analysisReceived'),
            _incomeTotal(received),
            received.missing > 0
                ? check(received.missing)
                : combined
                ? ''
                : L10n.t('analysisAfterTax'),
            AppColors.warning,
            framed: false,
          ),
          _metric(
            L10n.t(combined ? 'incomePending' : 'analysisAnnounced'),
            _incomeTotal(forecast),
            forecast.missing > 0
                ? check(forecast.missing)
                : combined
                ? ''
                : L10n.t('analysisBeforeTax'),
            AppColors.accent,
            framed: false,
          ),
        ),
      ),
      _gap(),
      _calendarToolbar(today, reviewCount),
      _gap(),
      _panel(
        key: const ValueKey('calendar-grid'),
        Column(
          children: [
            _monthBar(),
            _gap(4),
            Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Center(
                      child: Text(
                        calendar.narrowWeekdays[(i +
                                calendar.firstDayOfWeekIndex) %
                            7],
                        style: TextStyles.caption,
                      ),
                    ),
                  ),
              ],
            ),
            _gap(4),
            for (var week = 0; week < (offset + days + 6) ~/ 7; week++)
              if (!_weekOnly || week == (_selected.day - 1 + offset) ~/ 7)
                Row(
                  children: [
                    for (var day = 0; day < 7; day++)
                      Expanded(
                        child: _day(
                          week * 7 + day - offset + 1,
                          paidDays,
                          eventDays,
                        ),
                      ),
                  ],
                ),
            _gap(4),
            Wrap(
              spacing: AppLayout.sectionGap,
              runSpacing: AppLayout.listItemGap,
              alignment: WrapAlignment.center,
              children: [
                _legend(
                  L10n.t(combined ? 'incomeReceived' : 'analysisReceived'),
                  AppColors.warning,
                ),
                _legend(
                  L10n.t(combined ? 'incomePending' : 'analysisAnnounced'),
                  AppColors.accent,
                ),
              ],
            ),
          ],
        ),
      ),
    ];
    final monthly = _monthList(terms, actual, events, (date) {
      setState(() => _selected = DateUtils.dateOnly(date));
      if (!wide) _focusDetail(_calendarDetail);
    });
    if (wide && monthly != null) overview.addAll([_gap(), monthly]);
    final dayContent = <Widget>[
      KeyedSubtree(
        key: _calendarDetail,
        child: _heading(
          DateFormat.yMMMMEEEEd(L10n.intlLocale).format(_selected),
        ),
      ),
      _gap(),
      if (selectedTerms.isNotEmpty ||
          selectedRecords.isNotEmpty ||
          selectedEvents.isNotEmpty)
        _cardList([
          for (final t in selectedTerms) _termCard(t),
          for (final (stock, row) in selectedRecords) _recordCard(stock, row),
          for (final (stock, row) in selectedEvents)
            _announcementCard(stock, row),
        ]),
      if (selectedTerms.isEmpty &&
          selectedRecords.isEmpty &&
          selectedEvents.isEmpty)
        if (scheduleLoading)
          const SizedBox.shrink()
        else
          EmptyStateWidget(
            icon: Icons.event_busy_outlined,
            title: L10n.t(
              scheduleFailed
                  ? 'analysisUnavailable'
                  : combined
                  ? 'incomeEmpty'
                  : 'analysisNoEvents',
            ),
          ),
      for (final term in selectedTerms)
        if (!term.paid && term.current && !term.renewed) ...[
          _gap(),
          _maturityPlan(
            term,
            _plans[term.id] ??
                (term.deposit.autoRenew
                    ? MaturityPlan.compound
                    : MaturityPlan.withdraw),
            (plan) => setState(() => _plans[term.id] = plan),
            showName: selectedTerms.length > 1,
          ),
        ],
    ];
    final content = <Widget>[
      if (!wide && monthly != null)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [...dayContent, _gap(), monthly],
        )
      else
        ...dayContent,
      _gap(),
      _heading(L10n.t('analysisUpcoming')),
      _gap(),
      _upcomingFilters(),
      _gap(),
      Text(
        incomeRangePeriod(today, _upcomingRange, past: false),
        style: TextStyles.caption,
      ),
      _gap(),
      if (upcoming.isNotEmpty)
        KeyedSubtree(
          key: const ValueKey('upcoming-announcements'),
          child: _cardList([for (final entry in upcoming) entry.$2]),
        ),
    ];
    return _sections(
      wide,
      overview,
      content,
      reading:
          scheduleLoading &&
          upcoming.isEmpty &&
          selectedTerms.isEmpty &&
          selectedRecords.isEmpty &&
          selectedEvents.isEmpty,
      detailKey: ValueKey(_selected),
      empty: upcoming.isNotEmpty
          ? null
          : scheduleLoading
          ? const SizedBox.shrink()
          : EmptyStateWidget(
              icon: Icons.schedule_outlined,
              title: L10n.t(
                scheduleFailed ? 'analysisUnavailable' : 'profitNoData',
              ),
            ),
      footer: [
        if (dividends && hasProblems) ...[_gap(), _sourceStatus()],
        _gap(),
        OrderedNotes([
          if (received.missing > 0 || forecast.missing > 0)
            L10n.t('analysisPartialData'),
          if (dividends) L10n.t('analysisDataNotice'),
          if (combined) L10n.t('incomeNote'),
        ]),
      ],
    );
  }

  String _count(int n) => L10n.t('incomeEntryCount').replaceAll(
    '{n}',
    CurrencyUtil.formatDecimal(n.toDouble(), digits: 0, grouped: true),
  );

  /// 保留已知的全部历史候选项供弹窗切换，入口只统计打开时可见的记录。
  /// 公告按证券共享，核对项按持仓和派息期区分。旧持仓沿用代码键。
  List<IncomeReviewItem> _reviewItems(DateTime today) {
    final seenPayouts = <(String, String)>{};
    return <IncomeReviewItem>[
      for (final (stock, event) in _unrecorded)
        if ((IncomeRange.all.includesPastDividend(event, today) ||
                IncomeRange.needsPaymentDate(event, today)) &&
            _shares(stock, event) != 0 &&
            seenPayouts.add((stock.positionKey, event.id)))
          (
            date: event.paymentDate,
            source: IncomeSource.dividend,
            row: (_) => _reviewDividend(stock, event),
            open: () => _showDetail(stock, event),
          ),
      for (final term in _terms)
        if (!term.paid && IncomeRange.all.includesPast(term.date, today))
          (
            date: term.date,
            source: IncomeSource.interest,
            row: (_) => _termRow(term, review: true),
            open: () => _openTerm(term),
          ),
    ]..sort((a, b) => (a.date ?? today).compareTo(b.date ?? today));
  }

  Widget _termCard(DepositTerm term) => appPressTile(
    key: ValueKey('income-${term.id}'),
    onTap: () => _openTerm(term),
    child: _panel(_termRow(term)),
  );

  Widget _depositIcon() => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: AssetStyle.deposit.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Icon(Icons.savings_outlined, size: 22, color: AssetStyle.deposit),
  );

  Widget _termRow(DepositTerm term, {bool review = false}) {
    final deposit = term.deposit;
    return _incomeRow(
      icon: _depositIcon(),
      title: deposit.name.isEmpty ? L10n.t('timeDeposit') : deposit.name,
      date: review
          ? "${L10n.t('incomeMaturity')} ${AppDateTime.date(term.date)}"
          : _date(term.date),
      amount: _money(term.amount, deposit.currency),
      caption: L10n.t(
        term.paid
            ? 'incomeActual'
            : review
            ? 'incomeExpectedInterest'
            : 'depositAtMaturity',
      ),
      paid: term.paid,
    );
  }

  Widget _reviewDividend(StockModel stock, DividendAnnouncement row) {
    final projection = _projection(stock, row);
    final gross = projection.gross(_shares(stock, row));
    final perShare = gross == null && projection.approximate;
    final amount = perShare
        ? projection.perShareText(exact: true)
        : gross == null
        ? null
        : _displayGross(projection, gross);
    final (label, date) = switch (row) {
      DividendAnnouncement(paymentDate: final DateTime day) => (
        'analysisPaymentDate',
        day,
      ),
      DividendAnnouncement(exDate: final DateTime day) => (
        'analysisExDate',
        day,
      ),
      DividendAnnouncement(recordDate: final DateTime day) => (
        'analysisRecordDate',
        day,
      ),
      _ => ('analysisDeclaredDate', row.declaredDate!),
    };
    return _incomeRow(
      icon: StockDetailRow.icon(stock),
      title: withAccount(stock.companyName, stock),
      date: "${L10n.t(label)} ${AppDateTime.date(date)}",
      amount: amount ?? L10n.t('incomeReviewIncomplete'),
      amountWarning: amount == null,
      caption: L10n.t(
        perShare ? 'recordsDivAmountPerShare' : 'analysisBeforeTax',
      ),
      paid: false,
    );
  }

  Widget _incomeRow({
    required Widget icon,
    required String title,
    required String date,
    required String amount,
    required String caption,
    required bool paid,
    bool amountWarning = false,
  }) => DetailSummaryRow(
    leading: icon,
    title: title,
    subtitle: date,
    showChevron: true,
    trailing: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (amountWarning)
          Text(
            amount,
            textAlign: TextAlign.end,
            style: TextStyles.body13Bold.copyWith(color: AppColors.warningText),
          )
        else
          SensitiveText(
            amount,
            fitWidth: true,
            textAlign: TextAlign.end,
            style: TextStyles.subtitle.copyWith(
              color: paid ? AppColors.warning : AppColors.accent,
            ),
          ),
        Text(caption, style: TextStyles.caption, textAlign: TextAlign.end),
      ],
    ),
  );

  Future<DateTime?> _chooseMonth() {
    var year = _month.year;
    final years = {
      for (var y = 2000; y <= 2100; y++) y,
      year,
      for (final term in _terms) term.date.year,
      for (final row in _records) row.$2.date.year,
      for (final (_, event) in _announcements)
        if (event.calendarDate != null) event.calendarDate!.year,
    }.toList()..sort((a, b) => b.compareTo(a));
    return showAppBottomSheet<DateTime>(
      context: context,
      builder: (context) => AppFormSheet(
        title: L10n.t('analysisCalendar'),
        onClose: () => Navigator.pop(context),
        child: AppSheetBody(
          child: StatefulBuilder(
            builder: (context, change) {
              return Column(
                spacing: AppLayout.sectionGap,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppFilterDropdown<int>(
                    key: const ValueKey('calendar-year'),
                    value: year,
                    items: [
                      for (final option in years)
                        DropdownMenuItem(
                          value: option,
                          child: Text(_yearLabel(option)),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) change(() => year = v);
                    },
                  ),
                  LayoutBuilder(
                    builder: (context, box) {
                      const gap = AppLayout.sectionGap;
                      final columns =
                          (box.maxWidth /
                                  MediaQuery.textScalerOf(context).scale(86))
                              .floor()
                              .clamp(1, 4);
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (var m = 1; m <= 12; m++)
                            SizedBox(
                              width:
                                  (box.maxWidth - gap * (columns - 1)) /
                                  columns,
                              child: FilterPill(
                                key: ValueKey('calendar-month-$m'),
                                label: _monthLabel(m),
                                selected:
                                    year == _month.year && m == _month.month,
                                onTap: () => Navigator.pop(
                                  context,
                                  DateTime(
                                    year,
                                    m,
                                    math.min(
                                      _selected.day,
                                      DateUtils.getDaysInMonth(year, m),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  double _sourceWidth() {
    final longest = IncomeSource.values
        .map((s) => _textWidth(context, s.annualLabel, TextStyles.filterLabel))
        .reduce(math.max);
    return IncomeSource.values.length * (longest + 18) +
        (IncomeSource.values.length - 1) * AppLayout.listItemGap;
  }

  Widget _sourceButtons(
    IncomeSource source,
    ValueChanged<IncomeSource> select,
    String key,
  ) => _choiceRow(
    {for (final s in IncomeSource.values) s: s.annualLabel},
    source,
    select,
    key,
  );

  Widget _monthBar() {
    final today = TextButton(
      onPressed: () => setState(() {
        _selected = DateUtils.dateOnly(DateTime.now());
        _month = DateTime(_selected.year, _selected.month);
      }),
      child: Text(L10n.t('analysisToday')),
    );
    final month = DateFormat.yMMMM(L10n.intlLocale).format(_month);
    return LayoutBuilder(
      builder: (context, box) {
        // 两个月份按钮和展开图标共 112pt，放不下时将「今天」移到下一行。
        final needed =
            112 +
            _textWidth(context, month, TextStyles.subtitle) +
            math.max(
              64,
              _textWidth(
                    context,
                    L10n.t('analysisToday'),
                    TextStyles.subtitle,
                  ) +
                  24,
            );
        final split = needed > box.maxWidth;
        return Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: L10n.t('analysisPreviousMonth'),
                  onPressed: () => _changeMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Semantics(
                    onLongPressHint: MaterialLocalizations.of(context)
                        .datePickerHelpText,
                    child: TextButton(
                      key: const ValueKey('calendar-week-toggle'),
                      onLongPress: () async {
                        final date = await _chooseMonth();
                        if (date == null || !mounted) return;
                        setState(() {
                          _selected = date;
                          _month = DateTime(date.year, date.month);
                        });
                      },
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(44, 44),
                      ),
                      onPressed: () => setState(() => _weekOnly = !_weekOnly),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              month,
                              textAlign: TextAlign.center,
                              style: TextStyles.subtitle,
                            ),
                          ),
                          Icon(
                            _weekOnly ? Icons.expand_more : Icons.expand_less,
                            size: 16,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: L10n.t('analysisNextMonth'),
                  onPressed: () => _changeMonth(1),
                  icon: const Icon(Icons.chevron_right),
                ),
                if (!split) today,
              ],
            ),
            if (split) today,
          ],
        );
      },
    );
  }

  void _changeMonth(int change) => setState(() {
    _month = DateTime(_month.year, _month.month + change);
    _selected = _month;
  });
  Widget _legend(String label, Color color) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 5,
        height: 5,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 4),
      Flexible(child: Text(label, style: TextStyles.caption)),
    ],
  );
  Widget _day(int number, Set<int> paidDays, Set<int> eventDays) {
    if (number < 1 ||
        number > DateUtils.getDaysInMonth(_month.year, _month.month)) {
      return const SizedBox(height: 44);
    }
    final date = DateTime(_month.year, _month.month, number),
        selected = _selected.day == number;
    final actual = paidDays.contains(number);
    final announced = eventDays.contains(number);
    return Semantics(
      selected: selected,
      label: DateFormat.yMMMMEEEEd(L10n.intlLocale).format(date),
      child: appPressTile(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _selected = date),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: selected ? AppColors.primaryButton : null,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  NumberFormat.decimalPattern(L10n.intlLocale).format(number),
                  style: TextStyles.body13.copyWith(
                    color: selected ? Colors.white : AppColors.textPrimary,
                  ),
                ),
              ),
              SizedBox(
                height: 6,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (actual) _dot(AppColors.warning),
                    if (actual && announced) const SizedBox(width: 3),
                    if (announced) _dot(AppColors.accent),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dot(Color color, {double size = 4}) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );

  /// 已登记到账与未登记公告共用卡片结构：上方股票行显示金额与口径，
  /// 右侧箭头提示可继续查看。点击整卡打开对应公告或已登记记录的派息详情。
  Widget _recordCard(StockModel stock, DividendRecord row) => Semantics(
    button: true,
    label:
        '${L10n.t('analysisReceived')} ${_date(row.date)} · ${L10n.t('dividendOverviewTitle')}',
    child: appPressTile(
      key: ValueKey('calendar-receipt-${row.id}'),
      borderRadius: BorderRadius.circular(AppLayout.cardRadius),
      onTap: () => _openRecord(stock, row),
      child: _panel(
        Row(
          children: [
            Expanded(
              child: StockDetailRow(
                stock: stock,
                trailing: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SensitiveText(
                      _money(row.afterTaxAmount, row.currency),
                      style: TextStyles.subtitle.copyWith(
                        color: AppColors.warning,
                      ),
                    ),
                    Text(
                      L10n.t('analysisAfterTaxReceived'),
                      style: TextStyles.caption,
                      textAlign: TextAlign.end,
                    ),
                  ],
                ),
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: AppColors.textSecondary),
          ],
        ),
      ),
    ),
  );
  Widget _announcementCard(StockModel stock, DividendAnnouncement row) {
    final shares = _shares(stock, row);
    final projection = _projection(stock, row);
    final gross = projection.gross(shares);
    final notice = projection.amountNotice;
    final grossText = gross == null
        ? L10n.t('profitNoData')
        : _displayGross(projection, gross);
    Widget grossLabel() => notice != null
        ? Text(
            notice,
            textAlign: TextAlign.end,
            style: TextStyles.body13Bold.copyWith(color: AppColors.warningText),
          )
        : SensitiveText(
            grossText,
            style: TextStyles.subtitle.copyWith(color: AppColors.accent),
          );
    if (_terms.isNotEmpty &&
        _source == IncomeSource.all &&
        row.paymentDate != null &&
        _sameDay(row.paymentDate!, _selected) &&
        row.announcementConfirmed) {
      return appPressTile(
        onTap: () => _showDetail(stock, row),
        child: _panel(
          Row(
            children: [
              Expanded(
                child: StockDetailRow(
                  stock: stock,
                  trailing: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      grossLabel(),
                      _gap(4),
                      Text(
                        L10n.t(
                          projection.manual
                              ? 'analysisManuallyAdjusted'
                              : 'entryGrossDividend',
                        ),
                        style: TextStyles.caption,
                        textAlign: TextAlign.end,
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
      );
    }
    return appPressTile(
      borderRadius: BorderRadius.circular(AppLayout.cardRadius),
      onTap: () => _showDetail(stock, row),
      child: _panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppLayout.listItemGap,
          children: [
            StockDetailRow(
              stock: stock,
              trailing: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  grossLabel(),
                  Text(L10n.t('analysisBeforeTax'), style: TextStyles.caption),
                ],
              ),
            ),
            if (projection.manual)
              Text(
                L10n.t('analysisManuallyAdjusted'),
                style: TextStyles.caption.copyWith(color: AppColors.accent),
              ),
            if (!projection.needsAmountReview &&
                !row.announcementConfirmed &&
                !projection.manual)
              Text(
                L10n.t(
                  projection.approximate
                      ? 'analysisReferenceOnly'
                      : row.declaredDate == null
                      ? 'analysisNoDeclaredDate'
                      : 'incomeReview',
                ),
                style: TextStyles.caption.copyWith(
                  color: AppColors.warningText,
                ),
              ),
            ...row.scheduleRows,
            Row(
              children: [
                Expanded(
                  child: Text(row.sourceLabel, style: TextStyles.caption),
                ),
                Expanded(
                  child: Text(
                    L10n.t('analysisDetails'),
                    style: TextStyles.accentLink,
                    textAlign: TextAlign.end,
                  ),
                ),
                const Icon(Icons.chevron_right, size: 16),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _sourceStatus() => appPressTile(
    borderRadius: BorderRadius.circular(AppLayout.cardRadius),
    onTap: _loading ? null : () => refresh(force: true),
    child: _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppLayout.listItemGap,
        children: [
          Text(L10n.t('analysisSourceHelp'), style: TextStyles.caption),
          for (final stock in _securities)
            if ({
              DividendSourceStatus.failed,
              DividendSourceStatus.unsupported,
              DividendSourceStatus.cached,
            }.contains(_results[_key(stock)]?.status))
              _line(
                stock.symbol,
                L10n.t(switch (_results[_key(stock)]!.status) {
                  DividendSourceStatus.unsupported => 'analysisUnsupported',
                  DividendSourceStatus.cached => 'analysisCached',
                  _ => 'analysisUnavailable',
                }),
              ),
          _panelAction(L10n.t('analysisRetry')),
        ],
      ),
      fill: true,
    ),
  );

  Widget _panelAction(String label) => Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      Flexible(child: Text(label, style: TextStyles.accentLink)),
      const SizedBox(width: AppLayout.listItemGap),
      const Icon(Icons.chevron_right, size: 16),
    ],
  );

  String _yearLabel(int year) =>
      DateFormat.y(L10n.intlLocale).format(DateTime(year));
  String _monthLabel(int month) =>
      DateFormat.MMM(L10n.intlLocale).format(DateTime(_year, month));

  Widget _annualFilters(List<int> years, bool wide) {
    final title = _year == DateTime.now().year
        ? L10n.t('incomeThisYearTitle')
        : '${L10n.t('analysisAnnual')} · ${_yearLabel(_year)}';
    final filters = [
      if (_annualSource != IncomeSource.all) _annualSource.annualLabel,
      if (_annualSource == IncomeSource.dividend && _scope != PositionScope.all)
        _scope.label,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppLayout.listItemGap,
      children: [
        Semantics(
          expanded: _annualFiltersExpanded,
          button: true,
          child: appPressTile(
            key: const ValueKey('annual-filters'),
            onTap: () => setState(
              () => _annualFiltersExpanded = !_annualFiltersExpanded,
            ),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              alignment: AlignmentDirectional.centerStart,
              padding: const EdgeInsets.symmetric(
                vertical: AppLayout.listItemGap,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(title, style: TextStyles.sectionTitle),
                      ),
                      Icon(
                        _annualFiltersExpanded
                            ? Icons.arrow_drop_up
                            : Icons.arrow_drop_down,
                        color: AppColors.accent,
                        size: 20,
                      ),
                    ],
                  ),
                  if (!_annualFiltersExpanded && filters.isNotEmpty)
                    Text(filters.join(' · '), style: TextStyles.caption),
                ],
              ),
            ),
          ),
        ),
        if (_annualFiltersExpanded) _annualFilterFields(years, wide),
      ],
    );
  }

  Widget _annualFilterFields(List<int> years, bool wide) {
    void update(VoidCallback change) => setState(() {
      change();
      _selectedMonth = null;
    });
    final year = AppFilterDropdown<int>(
      key: const ValueKey('annual-year'),
      value: _year,
      items: [
        for (final year in years)
          DropdownMenuItem(value: year, child: Text(_yearLabel(year))),
      ],
      onChanged: (value) {
        if (value != null) update(() => _year = value);
      },
    );
    final scope = _annualSource == IncomeSource.dividend
        ? AppFilterDropdown<PositionScope>(
            value: _scope,
            items: [
              for (final item in PositionScope.values)
                DropdownMenuItem(value: item, child: Text(item.label)),
            ],
            onChanged: (value) {
              if (value != null) update(() => _scope = value);
            },
          )
        : null;
    return LayoutBuilder(
      builder: (context, box) {
        const gap = AppLayout.sectionGap;
        final yearWidth = math.max(
          108.0,
          _textWidth(context, _yearLabel(_year), TextStyles.body13) + 60,
        );
        if (wide && yearWidth + gap + _sourceWidth() <= box.maxWidth) {
          return Column(
            spacing: gap,
            children: [
              Row(
                spacing: gap,
                children: [
                  SizedBox(width: yearWidth, child: year),
                  Expanded(
                    child: _sourceButtons(
                      _annualSource,
                      (value) => update(() => _annualSource = value),
                      'annual-kind',
                    ),
                  ),
                ],
              ),
              ?scope,
            ],
          );
        }
        return IncomeFilters(
          timeLabel: _yearLabel(_year),
          timeField: year,
          sourceKey: const ValueKey('annual-source'),
          source: _annualSource,
          onSourceChanged: (value) => update(() => _annualSource = value),
          scope: scope == null ? null : (label: _scope.label, field: scope),
        );
      },
    );
  }

  String _incomeTotal(ConvertedTotal total, {bool requireRecord = false}) =>
      (total.missing > 0 || requireRecord) && total.counted == 0
      ? '—'
      : _total(total);

  List<int> _annualYears(
    DateTime today, {
    Iterable<DepositTerm> paid = const [],
    Iterable<(StockModel, DividendRecord)> records = const [],
  }) => {
    _year,
    for (var year = today.year; year >= 2000; year--) year,
    ..._stockMonths.map((item) => item.date.year),
    ...records.map((e) => e.$2.date.year),
    ...paid.map((t) => t.date.year),
    for (final (_, event) in _announcements)
      if (event.paymentDate != null && event.paymentDate!.year <= today.year)
        event.paymentDate!.year,
  }.toList()..sort((a, b) => b.compareTo(a));

  Widget _annual(bool wide, double paneHeight) {
    final today = DateUtils.dateOnly(DateTime.now());
    final all = _annualSource == IncomeSource.all;
    final dividend = _annualSource == IncomeSource.dividend;
    final interest = _annualSource == IncomeSource.interest;
    final stock = _annualSource == IncomeSource.stock;
    final withStock = all || stock;
    final stockMonths = withStock && widget.stockRecordsReady == true
        ? _stockMonths
        : const <StockMonth>[];
    final records = _records;
    final paid = _terms
        .where((t) => t.paid && !DateUtils.dateOnly(t.date).isAfter(today))
        .toList();
    final years = _annualYears(today, paid: paid, records: records);
    final stats = AnnualIncome(
      stockOnly: stock,
      year: _year,
      today: today,
      currency: widget.currency,
    );
    final month = _selectedMonth;
    final comparison = IncomeComparison(stats, month);
    bool detailDate(DateTime d) =>
        d.year == _year && (month == null || d.month == month + 1);
    if (all || dividend) {
      for (final (stock, record) in records) {
        if (dividend && !_scope.includes(stock)) continue;
        comparison.addDividend(stock, record);
        stats.add(
          record.date,
          record.afterTaxAmount,
          record.currency,
          isInterest: false,
        );
      }
    }
    if (all || interest) {
      for (final term in paid) {
        comparison.addInterest(
          term.date,
          term.amount,
          term.deposit.currency,
          deposit: term.deposit,
        );
        stats.add(
          term.date,
          term.amount,
          term.deposit.currency,
          isInterest: true,
        );
      }
    }
    if (withStock && widget.stockRecordsReady == true) {
      _periods.apply(
        stats,
        add: comparison.addStock,
        selected: month,
        incomplete: () => comparison.missing = true,
      );
    }
    final monthlyStocks = stockMonths
        .where((row) => detailDate(row.date))
        .toList()
        .reversed
        .toList();
    final receipts = paid.where((t) => interest && detailDate(t.date)).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final forecast = _sum([
      if (dividend && _scope != PositionScope.closed)
        for (final (stock, event) in _unrecorded)
          if (event.announcementConfirmed &&
              event.paymentDate != null &&
              detailDate(event.paymentDate!))
            (_gross(stock, event), _projection(stock, event).currency),
    ]);
    final error =
        ((all || interest) && _termError) ||
        (!interest && _stockRecordsFailed) ||
        (withStock && _annualFailed);
    if (error) {
      stats.markIncomplete();
    }
    final hasHistory =
        stats.history.values.where((v) => v.counted > 0).length >= 2;
    final change = error ? null : stats.changePercent;
    final rate = change == null ? '—' : signedPercent(change);
    final range = stats.months == 1
        ? _monthLabel(1)
        : (L10n.currentLang.startsWith('zh') || L10n.currentLang == 'ja')
        ? '1–${_monthLabel(stats.months)}'
        : '${_monthLabel(1)}–${_monthLabel(stats.months)}';
    final overview = <Widget>[
      _annualFilters(years, wide),
      _gap(),
      if (error)
        TextButton(
          onPressed: _refreshAll,
          child: Text(L10n.t('activityRetry')),
        ),
      _metrics(
        _metric(
          L10n.t(
            stock
                ? 'incomeStock'
                : all
                ? 'annualTotal'
                : stats.current
                ? 'incomeThisYear'
                : 'analysisAnnualReceived',
          ),
          _incomeTotal(stats.total, requireRecord: stock),
          L10n.t('incomeYoY'),
          stats.total.amount.abs() < .005
              ? AppColors.textSecondary
              : AppColors.warningText,
          change: rate,
        ),
        _metric(
          L10n.t('incomeMonthlyAverage'),
          _incomeTotal(stats.average, requireRecord: stock),
          stock
              ? (stats.stock.counted == 0
                    ? '—'
                    : L10n.counted(
                        'durationMonths',
                        stats.stock.counted,
                        parameter: 'm',
                      ))
              : stats.current
              ? "$range · ${L10n.t('incomeIncludesCurrent')}"
              : range,
          stats.average.amount.abs() < .005
              ? AppColors.textSecondary
              : AppColors.textPrimary,
        ),
      ),
      _gap(),
      _annualChart(
        stats,
        forecast,
        receipts.length,
        wide: wide,
        plotHeight: wide ? (paneHeight * .19).clamp(100.0, 160.0) : 100,
      ),
    ];
    final historyTitle = L10n.t('incomeSamePeriod');
    final cutoff = stock ? _periods.through(today) : today;
    final through = stats.current && cutoff != null
        ? L10n.t('incomeThrough').replaceAll(
            '{date}',
            DateFormat.MMMd(L10n.intlLocale).format(cutoff),
          )
        : null;
    // Dividend weights measure cash receipts. A stock loss cannot turn a
    // dividend into more than 100% of the money received.
    final div = month == null ? stats.dividends : stats.dividendsByMonth[month];
    final term = month == null ? stats.interest : stats.interestByMonth[month];
    final cash = (
      amount: div.amount + term.amount,
      counted: div.counted + term.counted,
      missing: div.missing + term.missing + (all && _termError ? 1 : 0),
    );
    // 宽屏左栏展示复盘与统计分析，右栏分列现金到账与股票收益。
    final inlineHistory = wide && hasHistory;
    final showDrivers = !error && comparison.comparable;
    final history = <Widget>[
      _heading(
        historyTitle,
        trailing: through == null
            ? null
            : Expanded(
                child: Text(
                  through,
                  textAlign: TextAlign.end,
                  style: TextStyles.caption,
                ),
              ),
      ),
      _gap(),
      if (hasHistory) _panel(_historyRows(stats)),
    ];

    final detailsTitle = L10n.t('incomeDetails');
    final detailActions = <Widget>[
      if (stock && monthlyStocks.isNotEmpty)
        StockIncomeDetails.cutoff(monthlyStocks.first.through),
      if (!all && hasHistory && !inlineHistory)
        TextButton(
          key: const ValueKey('annual-history'),
          style: TextButton.styleFrom(
            textStyle: TextStyles.body13Bold,
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 44),
          ),
          onPressed: () => _showHistory(stats, through, error),
          child: Text(L10n.t('incomeSamePeriod'), textAlign: TextAlign.end),
        ),
    ];
    // 所选时段的股息始终按股票分组，先按来源和持仓范围筛选再汇总。
    final showReceipts = all || dividend;
    final periodReceipts = showReceipts
        ? _periodReceipts(
            dividend
                ? records.where((row) => _scope.includes(row.$1)).toList()
                : records,
            dividend ? const <DepositTerm>[] : paid,
            detailDate,
            stats: stats,
            month: month,
            denominator: cash,
            labelSections: all && monthlyStocks.isNotEmpty,
          )
        : const <Widget>[];
    final hasData = switch (_annualSource) {
      IncomeSource.all => periodReceipts.isNotEmpty || monthlyStocks.isNotEmpty,
      IncomeSource.stock => monthlyStocks.isNotEmpty,
      IncomeSource.dividend => periodReceipts.isNotEmpty,
      IncomeSource.interest => receipts.isNotEmpty,
    };
    final review = month == null
        ? null
        : MonthlyIncomeReview(
            year: _year,
            month: month + 1,
            today: today,
            currency: widget.currency,
            complete: !error,
            stockOnly: stock,
            stockThrough: stock ? monthlyStocks.firstOrNull?.through : null,
          );
    if (review != null) {
      if (withStock && !review.future && widget.stockRecordsReady == true) {
        final selected = DateTime(_year, month! + 1);
        final day = review.current
            ? (_periods.through(selected)?.day ?? today.day)
            : null;
        for (final offset in [0, 1, 12]) {
          final date = DateTime(_year, selected.month - offset);
          final amount = _periods.amount(date, day: offset == 0 ? null : day);
          if (amount == null) continue;
          if (!amount.isFinite) {
            review.missingStock(date);
            continue;
          }
          review.add(
            date,
            amount,
            widget.currency,
            group: ('stockIncome',),
            name: L10n.t('incomeStock'),
          );
        }
      }
      if (all || dividend) {
        for (final (stock, record) in records) {
          if (dividend && !_scope.includes(stock)) continue;
          review.add(
            record.date,
            record.afterTaxAmount,
            record.currency,
            group: ('stock', stock.securityKey, record.currency),
            name: stock.companyName,
          );
        }
      }
      if (all || interest) {
        for (final term in paid) {
          review.add(
            term.date,
            term.amount,
            term.deposit.currency,
            group: ('interest',),
            name: L10n.t('incomeTermInterest'),
          );
        }
      }
    }
    final reviewWidgets = <Widget>[
      if (review != null) ...[
        _gap(),
        MonthlyIncomeReviewCard(
          key: _monthlyReviewAnchor,
          review: review,
          onClose: () => _selectReviewMonth(null, wide: wide),
        ),
      ],
    ];
    final driverWidgets = <Widget>[
      if (showDrivers) ...[
        _gap(),
        ..._drivers(
          comparison,
          dividend: all || dividend,
          interest: all || interest,
          summary: month == null,
        ),
      ],
    ];
    if (wide) {
      overview.addAll([
        ...reviewWidgets,
        ...driverWidgets,
        if (inlineHistory) ...[_gap(), ...history],
      ]);
    }

    final content = <Widget>[
      if (!wide) ...[
        // _sections already separates the overview from this first section.
        if (review != null) ...reviewWidgets.skip(1),
        if (showDrivers) ...driverWidgets.skip(review == null ? 1 : 0),
        if (all && hasHistory) ...[
          if (review != null || showDrivers) _gap(),
          ...history,
        ],
        if (review != null || showDrivers || (all && hasHistory)) _gap(),
      ],
      KeyedSubtree(
        key: _detailsHeading,
        child: _heading(
          detailsTitle,
          trailing: detailActions.isEmpty
              ? null
              : Flexible(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: detailActions,
                    ),
                  ),
                ),
        ),
      ),
      _gap(),
      if (monthlyStocks.isNotEmpty) ...[
        StockIncomeDetails(
          key: ValueKey(('stock-earnings', _year, month, widget.currency)),
          months: monthlyStocks,
          showSectionTitle: all,
          currency: widget.currency,
        ),
        if (periodReceipts.isNotEmpty) _gap(),
      ],
      if (showReceipts) ...periodReceipts,
      if (interest)
        for (final (index, term) in receipts.indexed) ...[
          if (index > 0) _gap(AppLayout.listItemGap),
          _termCard(term),
        ],
    ];
    final reading =
        !hasData &&
        ((!interest && _stockRecordsLoading) ||
            ((all || interest) && _termsLoading) ||
            (withStock && _annualLoading));
    _locateDetails();
    return _sections(
      wide,
      overview,
      content,
      detailKey: ValueKey((
        'annual-period',
        _year,
        month,
        _annualSource,
        _scope,
      )),
      reading: reading,
      empty: hasData
          ? null
          : reading
          ? const SizedBox.shrink()
          : _annualEmpty(dividend: dividend),
      footer: [
        _gap(),
        OrderedNotes([
          if (error ||
              stats.total.missing > 0 ||
              (hasHistory &&
                  stats.history.values.any(
                    (e) => e.missing > 0 && e.counted > 0,
                  )) ||
              forecast.missing > 0)
            L10n.t('analysisPartialData'),
          if (withStock && monthlyStocks.isNotEmpty)
            L10n.t('annualStockNote')
          else if (withStock && !hasData)
            L10n.t('overviewIncomeNote'),
          if (interest || (all && term.counted > 0))
            L10n.t('incomeInterestOnly'),
          if (!stock && (!all || cash.counted > 0))
            "${[if (!interest) L10n.t('incomeNetDividends'), if (!dividend) L10n.t('incomeTermInterest')].join(' / ')} · ${L10n.t('analysisCurrentRates')}",
        ], key: const ValueKey('annual-notes')),
      ],
    );
  }

  List<Widget> _periodReceipts(
    List<(StockModel, DividendRecord)> records,
    List<DepositTerm> paid,
    bool Function(DateTime) includes, {
    required AnnualIncome stats,
    required int? month,
    required ConvertedTotal denominator,
    required bool labelSections,
  }) {
    final contributions = AnnualDividendContribution.from(
      records: records,
      stats: stats,
      month: month,
      denominator: denominator,
    );
    final terms = paid.where((term) => includes(term.date)).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final cards = <Widget>[
      if (labelSections && contributions.isNotEmpty)
        Text(L10n.t('incomeDividends'), style: TextStyles.body13Bold),
      for (final item in contributions)
        AnnualDividendCard(
          key: ValueKey((
            'annual-dividend-receipts',
            _year,
            _selectedMonth,
            _annualSource,
            _scope,
            item.key,
          )),
          contribution: item,
          currency: widget.currency,
          onViewRecords: () => _showDividendRecords(item.stock),
        ),
      if (labelSections && terms.isNotEmpty)
        Padding(
          padding: EdgeInsets.only(
            top: contributions.isNotEmpty
                ? AppLayout.sectionGap - AppLayout.listItemGap
                : 0,
          ),
          child: Text(
            L10n.t('incomeTermInterest'),
            style: TextStyles.body13Bold,
          ),
        ),
      for (final term in terms) _termCard(term),
    ];
    return [
      for (final (index, card) in cards.indexed) ...[
        if (index > 0) _gap(AppLayout.listItemGap),
        card,
      ],
    ];
  }

  void _showDividendRecords(StockModel stock) {
    final year = _year;
    final scope = _annualSource == IncomeSource.dividend
        ? _scope
        : PositionScope.all;
    _pages.jumpToPage(_offset + 3);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _visibleTab == 3) {
        _dividendPage.currentState?.selectSecurity(
          DividendGroup.keyOf(stock),
          year: year,
          scope: scope,
        );
      }
    });
  }

  Widget _annualEmpty({bool dividend = false}) => EmptyStateWidget(
    icon: dividend ? Icons.payments_outlined : Icons.bar_chart_outlined,
    title: L10n.t(dividend ? 'recordsEmptyDiv' : 'profitNoData'),
  );

  Future<void> _showHistory(AnnualIncome stats, String? through, bool error) =>
      showAppBottomSheet<void>(
        context: context,
        useRootNavigator: false,
        builder: (context) => AppFormSheet(
          title: L10n.t('incomeSamePeriod'),
          subtitle: through,
          onClose: () => Navigator.pop(context),
          child: AppSheetBody(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                _historyRows(stats),
                OrderedNotes([
                  if (error || stats.history.values.any((e) => e.missing > 0))
                    L10n.t('analysisPartialData'),
                  if (stats.history.isNotEmpty)
                    L10n.t(
                      stats.stockOnly
                          ? 'annualStockNote'
                          : 'analysisCurrentRates',
                    ),
                ]),
              ],
            ),
          ),
        ),
      );

  Widget _historyRows(AnnualIncome stats) {
    if (stats.history.isEmpty) return _annualEmpty();
    final years =
        stats.history.keys.where((y) => stats.history[y]!.counted > 0).toList()
          ..sort((a, b) => b.compareTo(a));
    final max = stats.history.values.fold(
      0.0,
      (value, item) => math.max(value, item.amount.abs()),
    );
    return Column(
      spacing: 8,
      children: [
        for (final year in years) ...[
          if (year != years.first) const AppDivider(height: 1),
          _contribution(
            _yearLabel(year),
            _incomeTotal(stats.history[year]!),
            max > 0 ? stats.history[year]!.amount.abs() / max : 0,
          ),
        ],
      ],
    );
  }

  Widget _annualChart(
    AnnualIncome stats,
    ConvertedTotal forecast,
    int count, {
    required double plotHeight,
    required bool wide,
  }) {
    final all = _annualSource == IncomeSource.all;
    final interest = _annualSource == IncomeSource.interest;
    final month = _selectedMonth;
    final label = month == null ? '' : _monthLabel(month + 1);
    final stock = _annualSource == IncomeSource.stock;
    final stockTotal = month == null ? stats.stock : stats.stockByMonth[month];
    final latestStockMonth = stats.stockByMonth.lastIndexWhere(
      (e) => e.counted > 0,
    );
    final color = stock
        ? AppColors.purple
        : interest
        ? AppColors.accent
        : AppColors.warning;
    final interestTotal = month == null
        ? stats.interest
        : stats.interestByMonth[month];
    final dividendTotal = month == null
        ? stats.dividends
        : stats.dividendsByMonth[month];
    Widget summary(
      String title,
      String amount, {
      Color? dot,
      Color? textColor,
    }) => Column(
      children: [
        const AppDivider(height: 1),
        _gap(6),
        Row(
          children: [
            if (dot != null) ...[_dot(dot, size: 7), const SizedBox(width: 6)],
            Expanded(child: Text(title, style: TextStyles.body13)),
            const SizedBox(width: 6),
            Flexible(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: SensitiveText(
                  amount,
                  fitWidth: true,
                  textAlign: TextAlign.end,
                  style: TextStyles.body13.copyWith(color: textColor),
                ),
              ),
            ),
          ],
        ),
      ],
    );
    return _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          _heading(
            L10n.t('analysisMonthly'),
            trailing: Flexible(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  key: const ValueKey('monthly-review-toggle'),
                  style: TextButton.styleFrom(
                    textStyle: TextStyles.body13Bold,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 44),
                  ),
                  onPressed: () => _selectReviewMonth(
                    month != null
                        ? null
                        : stock && latestStockMonth >= 0
                        ? latestStockMonth
                        : stats.current
                        ? math.max(0, stats.today.month - 2)
                        : 11,
                    wide: wide,
                    reveal: true,
                  ),
                  child: Text(
                    L10n.t(month == null ? 'monthlyReview' : 'incomeFullYear'),
                    textAlign: TextAlign.end,
                  ),
                ),
              ),
            ),
          ),
          MonthlyAmountChart(
            plotHeight: plotHeight,
            year: _year,
            selectedMonth: month,
            onSelected: (i) =>
                _selectReviewMonth(month == i ? null : i, wide: wide),
            values: [for (final item in stats.monthly) item.amount],
            amounts: [
              for (final item in stats.monthly)
                _incomeTotal(item, requireRecord: stock),
            ],
            color: color,
            upperValues: all
                ? [for (final item in stats.interestByMonth) item.amount]
                : null,
            upperColor: AppColors.accent,
            stockValues: all && stats.stock.counted > 0
                ? [for (final item in stats.stockByMonth) item.amount]
                : null,
          ),
          if (all || _annualSource == IncomeSource.dividend)
            summary(
              L10n.t('incomeNetDividends'),
              _incomeTotal(dividendTotal),
              dot: all ? AppColors.warning : null,
              textColor: dividendTotal.amount.abs() < .005
                  ? AppColors.textSecondary
                  : null,
            ),
          if (all || interest)
            summary(
              L10n.t('incomeTermInterest'),
              _incomeTotal(interestTotal),
              dot: all ? AppColors.accent : null,
              textColor: interestTotal.amount.abs() < .005
                  ? AppColors.textSecondary
                  : null,
            )
          else if (!stock)
            summary(
              "${L10n.t('analysisAnnounced')} · ${L10n.t('analysisBeforeTax')}",
              _incomeTotal(forecast),
              textColor: AppColors.accent,
            ),
          if (all || stock)
            summary(
              L10n.t('incomeStock'),
              stockTotal.counted == 0 ? '—' : _total(stockTotal, signed: true),
              textColor:
                  stockTotal.counted == 0 || stockTotal.amount.abs() < .005
                  ? AppColors.textSecondary
                  : null,
              dot: all ? AppColors.purple : null,
            ),
          if (interest)
            summary(
              month == null
                  ? L10n.t('analysisRecorded')
                  : L10n.t('incomeMonthRecorded').replaceAll('{month}', label),
              _count(count),
            ),
        ],
      ),
    );
  }

  ValueListenable<bool> get _hiddenAmounts =>
      PrivacyService.instance.hideAmounts;
  Widget _contribution(String label, String value, double ratio) => Column(
    children: [
      _line(label, value, sensitive: true),
      _gap(4),
      ValueListenableBuilder<bool>(
        valueListenable: _hiddenAmounts,
        builder: (context, hidden, _) => hidden
            ? const SizedBox(height: 4)
            : ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  minHeight: 4,
                  value: ratio.clamp(0, 1),
                  color: AppColors.accent,
                  backgroundColor: AppColors.surfaceMuted,
                ),
              ),
      ),
    ],
  );

  Widget _holdings(bool wide) {
    // 排序、金额和占比复用同一次估值。无法换算的持仓列在末尾，不能当成零市值。
    final stocks =
        [
          for (final stock in widget.stocks)
            if (stock.shares > 0)
              (
                stock,
                CurrencyUtil.tryConvertCurrency(
                  stock.totalValue,
                  stock.currency,
                  widget.currency,
                ),
              ),
        ]..sort((a, b) {
          final byValue = (b.$2 ?? double.negativeInfinity).compareTo(
            a.$2 ?? double.negativeInfinity,
          );
          return byValue != 0 ? byValue : a.$1.symbol.compareTo(b.$1.symbol);
        });
    final market = <String, double>{};
    var amount = 0.0, missing = 0;
    for (final (stock, value) in stocks) {
      if (value == null) {
        missing++;
        continue;
      }
      amount += value;
      market.update(stock.marketType, (v) => v + value, ifAbsent: () => value);
    }
    final total = (
      amount: amount,
      missing: missing,
      counted: stocks.length - missing,
    );
    final complete = missing == 0 && amount > 0;
    String weight(double value) =>
        complete ? CurrencyUtil.formatRatio(value, amount) : '—';
    final profit = _sum(
      stocks.map((e) => (e.$1.profitLossAmount, e.$1.currency)),
    );
    final active = _activeRecords.where((e) => e.$1.shares > 0).toList();
    final dividends = _sum(
      active.map((e) => (e.$2.afterTaxAmount, e.$2.currency)),
    );
    final year = DateTime.now().year;
    final byStock = <StockModel, List<(double, String)>>{};
    for (final (stock, record) in active) {
      if (record.date.year == year) {
        (byStock[stock] ??= []).add((record.afterTaxAmount, record.currency));
      }
    }
    // 分组仅用于分析。市值和到账股息先按持仓原币换算，再汇总到同一证券。
    final positions = <String, List<_HoldingPosition>>{};
    for (final (stock, value) in stocks) {
      positions.putIfAbsent(_key(stock), () => []).add((
        stock: stock,
        value: value,
        paid: _sum(byStock[stock] ?? []),
      ));
    }
    final groups =
        [
          for (final entry in positions.entries)
            _HoldingGroup(entry.key, entry.value),
        ]..sort((a, b) {
          final order = (b.value ?? double.negativeInfinity).compareTo(
            a.value ?? double.negativeInfinity,
          );
          return order != 0 ? order : a.key.compareTo(b.key);
        });
    final annual = _sum(byStock.values.expand((values) => values));
    final chosen =
        groups.where((g) => g.key == _chosenSecurity).firstOrNull ??
        groups.where((g) => g.paid.amount > 0).firstOrNull ??
        groups.firstOrNull;
    final activePosition = chosen?.positions
        .where((p) => p.stock.positionKey == _selectedPositionKey)
        .firstOrNull;
    final selectedValue = activePosition == null
        ? chosen?.value
        : activePosition.value;
    final compare = annual.amount > 0 && annual.missing == 0;
    final fees = _sum([
      for (final (s, _) in stocks)
        for (final r in widget.operations[s.positionKey] ?? <OperationRecord>[])
          if (!r.isAdjustment) (r.fee, s.currency),
    ]);
    void choose(_HoldingGroup group, {_HoldingPosition? position}) {
      setState(() {
        _chosenSecurity = group.key;
        _selectedPositionKey = position?.stock.positionKey;
        _expandedSecurity =
            group.multi && (position != null || _expandedSecurity != group.key)
            ? group.key
            : null;
      });
      if (compare && (!group.multi || position != null)) {
        _focusDetail(_holdingDetail);
      }
    }

    final weights = _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppLayout.listItemGap,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              _legend(L10n.t('assetTotalCost'), AppColors.accent),
              _legend(L10n.t('incomeNetDividends'), AppColors.warning),
            ],
          ),
          for (final group in groups) ...[
            KeyedSubtree(
              key: chosen == group ? _holdingSelection : null,
              child: _holdingRow(
                group,
                complete && group.value != null ? group.value! / amount : null,
                compare ? group.paid.amount / annual.amount : null,
                expanded: _expandedSecurity == group.key,
                selected:
                    chosen == group &&
                    (compare || group.key == _chosenSecurity),
                onTap: group.multi || compare ? () => choose(group) : null,
              ),
            ),
            if (group.multi && _expandedSecurity == group.key)
              _holdingAccounts(
                group,
                _selectedPositionKey,
                (position) => choose(group, position: position),
              ),
          ],
        ],
      ),
    );
    final scenario = chosen == null || !compare
        ? null
        : KeyedSubtree(
            key: _holdingDetail,
            child: _scenario(
              activePosition?.stock ?? chosen.labelStock,
              selectedValue,
              activePosition?.paid ?? chosen.paid,
              annual,
              complete && selectedValue != null ? selectedValue / amount : null,
              (value) => setState(() => _payoutChange = value),
            ),
          );
    // 保持选中行和试算锚点挂载，长列表或大字号下也能从股息记录直接定位。
    Widget stack(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppLayout.sectionGap,
      children: children,
    );
    final overview = [
      _metrics(
        _metric(
          L10n.t('assetTotalCost'),
          _incomeTotal(total),
          "${L10n.t('tabStock')} (${groups.length})",
          AppColors.textPrimary,
        ),
        _metric(
          L10n.t('scenarioYear'),
          _incomeTotal(annual),
          _yearLabel(year),
          AppColors.warningText,
        ),
      ),
      if (market.isNotEmpty) ...[
        _heading(L10n.t('analysisMarketDistribution')),
        _panel(
          Column(
            spacing: AppLayout.listItemGap,
            children: [
              for (final entry in market.entries)
                _line(
                  MarketUtil.marketLabel(entry.key),
                  weight(entry.value),
                  sensitive: true,
                ),
            ],
          ),
        ),
      ],
    ];
    final breakdown = [
      _heading(L10n.t('analysisProfitBreakdown')),
      _panel(
        Column(
          spacing: AppLayout.listItemGap,
          children: [
            _line(
              L10n.t('assetFloatProfitLabel'),
              _total(profit, signed: true),
              sensitive: true,
              color: profit.amount.abs() < .005
                  ? AppColors.textSecondary
                  : profit.amount > 0
                  ? AppColors.rise
                  : AppColors.fall,
            ),
            _line(
              L10n.t('cumulativeDividends'),
              _total(dividends),
              sensitive: true,
              color: AppColors.warning,
            ),
            _line(
              L10n.t('analysisFees'),
              _total(fees, fee: true),
              sensitive: true,
            ),
          ],
        ),
      ),
      OrderedNotes([
        if (total.missing > 0 ||
            profit.missing > 0 ||
            fees.missing > 0 ||
            dividends.missing > 0)
          L10n.t('analysisPartialData'),
        L10n.t('analysisHoldingsNotice'),
      ]),
    ];
    final allocation = [_heading(L10n.t('incomeAllocation')), weights];
    if (wide) {
      return _sections(
        wide,
        [
          stack([...overview, ...allocation]),
        ],
        [
          stack([...breakdown, ?scenario]),
        ],
      );
    }
    return PortfolioPanes(
      onRefresh: _refreshAll,
      showRefreshStatus: _analysisRefreshes > 0,
      slivers: _sectionSlivers([
        stack([...overview, ...breakdown, ...allocation, ?scenario]),
      ]),
    );
  }

  Future<void> _showDetail(StockModel stock, DividendAnnouncement row) =>
      showDividendAnnouncementDetails(
        context,
        stock: stock,
        row: row,
        records: widget.operations[stock.positionKey] ?? [],
        dividends: _receipts(stock),
        currency: widget.currency,
        initialEstimate: row.estimateIn(
          _overrides,
          positionId: stock.positionId,
        ),
        onRegister: widget.onRegister,
      );

  /// 有对应公告时打开同一份派息详情，否则展示已登记记录本身。
  void _openRecord(StockModel stock, DividendRecord row) {
    for (final (target, event) in _announcements) {
      if (target.positionKey != stock.positionKey) continue;
      final linked = row.announcementId != null
          ? row.announcementId == event.id ||
                row.announcementId == event.paymentId
          : dividendAlreadyRecorded(event, [row]);
      if (!linked) continue;
      _showDetail(target, event);
      return;
    }
    showDividendRecordDetails(context, stock: stock, record: row);
  }

  void showAddDividendPicker() {
    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => AppActionSheet(
        title: L10n.t('dividendAddTitle'),
        child: AppOptionList(
          children: [
            for (final stock in widget.stocks)
              appOptionTile(
                leading: StockCardIdentity.logo(stock),
                title: Text(
                  stock.companyName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyles.smallBold.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                subtitle: Text(
                  withAccount(stock.symbol, stock),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyles.caption,
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onRegister(stock, null);
                },
              ),
          ],
        ),
      ),
    );
  }
}
