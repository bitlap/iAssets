import '../../ai/research/research_desk.dart';
import '../../services/closed_profit.dart';
import '../asset/institution_picker.dart';
import 'trading_account.dart';
import '../../utils/date_time_util.dart';
import '../../services/serde/reliable_profit_store.dart';
import '../../services/asset_history.dart';
import '../common/confirm_delete_dialog.dart';
import '../common/demo_scope.dart';
import '../explore/stock_explore_action.dart';
import '../common/portfolio_panes.dart';
import '../../services/serde/closed_position.dart';
import 'closed_positions_page.dart';
import '../../models/dividend_announcement.dart';
import '../../services/dividend_announcement_service.dart';
import '../../utils/dividend_analysis.dart';
import '../../utils/income_review.dart';
import '../dividend/dividend_announcement_sheet.dart';
import 'company_action_carousel.dart';
import 'company_action_notice.dart' show CompanyActionNotice;
import '../../services/serde/converters.dart' show recordsToJson;
import '../../services/serde/replicated_document.dart' show storageFingerprint;
import '../../models/corporate_action.dart';
import '../../services/corporate_action_service.dart';
import '../../utils/corporate_action_policy.dart';
import 'corporate_action_sheet.dart';
import '../../utils/custom_stock_image.dart';
import '../../services/serde/stock_snapshot.dart';
import '../../l10n/l10n.dart';
import 'position_adjustment_sheet.dart';
import '../../utils/stock_calculator.dart';
import '../../services/icloud_storage.dart';
import '../../services/app_review.dart';
import '../common/sliver_empty_state.dart';
import '../common/floating_bottom_bar.dart';
import '../common/action_sheet.dart';
import '../common/app_popup_menu.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../models/stock_model.dart';
import '../../models/stock_search_models.dart';
import '../../utils/market_hours.dart';
import '../../utils/exchange_session.dart';
import '../../models/calculator_models.dart';
import '../../config/app_config.dart';
import '../common/app_colors.dart';
import '../../utils/center_toast.dart';
import '../../utils/market_util.dart';
import '../../utils/currency_util.dart';
import '../../services/stock_quote_service.dart';
import '../../services/exchange_rate_service.dart';
import '../../services/settings_service.dart';
import '../../services/stock_data_manager.dart';
import '../../services/sample_write_result.dart';
import '../../services/stock_name_service.dart';
import '../../utils/stock_name.dart';
import '../common/empty_state_widget.dart';
import '../common/app_ui.dart';
import 'stock_card.dart';
import 'stock_list_header.dart';
import '../records/records_dialog.dart';
import 'edit_delete_dialogs.dart';
import 'search_stock_dialog.dart';
import 'add_stock_sheet.dart';
import 'stock_header_card.dart';
import '../common/backup_dialog.dart';
import '../settings_page.dart';
import 'trade_entry_sheet.dart';
import '../../services/pro_service.dart';
import '../pro/pro_page.dart';

/// 股票持仓主页 - 仅负责状态管理和页面组装
class StockPortfolioPage extends StatefulWidget {
  final bool active;
  final ValueChanged<StockModel>? onResearch;
  final VoidCallback? onGuide;
  final ValueChanged<bool>? onFirstTrade;
  final String selectedCurrency;
  final CorporateActionService? corporateActionService;
  final StockQuoteService? quoteService;
  final ResearchDesk? researchDesk;
  final DividendAnnouncementService? dividendService;
  final FutureOr<void> Function(String)? onCurrencyChanged;
  final VoidCallback? onHeaderChanged;
  final VoidCallback? onFreshValuation;
  final ValueChanged<bool>? onRefreshingChanged;

  @visibleForTesting
  final DateTime Function()? profitClock;

  const StockPortfolioPage({
    this.active = true,
    this.profitClock,
    super.key,
    this.corporateActionService,
    this.quoteService,
    this.researchDesk,
    this.onResearch,
    this.onGuide,
    this.onFirstTrade,
    this.dividendService,
    this.selectedCurrency = AppConfig.defaultCurrency,
    this.onCurrencyChanged,
    this.onHeaderChanged,
    this.onFreshValuation,
    this.onRefreshingChanged,
  });

  @override
  StockPortfolioPageState createState() => StockPortfolioPageState();
}

class StockPortfolioPageState extends State<StockPortfolioPage>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  late final _demo = DemoScope.read(context);
  late final _readStocks =
      _demo?.loadStockSnapshot ?? IcloudStorage.loadStockSnapshot;
  late final _commit = _demo?.commitStocks ?? IcloudStorage.commitStocks;
  late final _saveOperations =
      _demo?.saveOperationRecords ?? IcloudStorage.saveOperationRecords;
  late final _saveDividends =
      _demo?.saveDividendRecords ?? IcloudStorage.saveDividendRecords;
  CompanyActionItem? _hint;
  void showGuideHint({required bool closed, required VoidCallback onTap}) {
    if (!mounted) return;
    void dismiss() => setState(() => _hint = null);
    setState(
      () => _hint = CompanyActionItem(
        id: 'guide',
        date: DateTime.now(),
        color: AppColors.accent,
        icon: closed
            ? Icons.account_balance_wallet_outlined
            : Icons.calendar_month_outlined,
        title: L10n.t(closed ? 'titleAddCash' : 'analysisCalendar'),
        subtitle: L10n.t(closed ? 'entryCashHint' : 'guideDividend'),
        onTap: () {
          dismiss();
          onTap();
        },
        onDismiss: dismiss,
      ),
    );
  }

  // 状态
  List<StockModel> _stocks = [];
  String? _account;
  bool get _hasAccounts => stocks.any((s) => s.institutionId != null);
  List<StockModel> get _accountStocks => _account == null
      ? stocks
      : stocks.where((s) => (s.institutionId ?? '') == _account).toList();
  Set<String> get _heldMarkets => {
    for (final s in _accountStocks)
      if (s.shares > 0) s.marketType,
  };
  void _switchAccount(String? id) => setState(() {
    _account = id;
    _filterMarket = null;
    _expandedPositionKey = null;
  });
  final _exploreNavigator = GlobalKey<NavigatorState>();
  Widget? _explore;
  bool _canSplitExplore = false;

  bool _openingExplore = false;
  ResearchAlert? _pendingReportTap;

  Future<void> openExplore({ResearchAlert? alert}) async {
    if (!widget.active) return;
    if (_openingExplore) {
      if (alert?.taskId != null) _pendingReportTap = alert;
      return;
    }
    final existingPane = _exploreNavigator.currentState;
    if (_explore != null && existingPane == null) return;
    setState(() => _openingExplore = true);
    try {
      await StockExploreAction(stocks).openExplore(
        context,
        existingPane: existingPane,
        alert: alert,
        isActive: () => widget.active,
        present: (page) {
          if (!_canSplitExplore) return false;
          if (_explore == null) setState(() => _explore = page);
          return true;
        },
      );
    } finally {
      if (mounted) {
        setState(() => _openingExplore = false);
        final pending = _pendingReportTap;
        _pendingReportTap = null;
        if (pending != null && pending != alert) {
          await openExplore(alert: pending);
        }
      }
    }
  }

  List<StockModel> get stocks => _stocks;
  set stocks(List<StockModel> value) {
    _stocks = value;
    if (!_hasAccounts ||
        !value.any((s) => (s.institutionId ?? '') == _account)) {
      _account = null;
    }
    // 平仓、删除或同步后，已消失的市场不能继续过滤其他持仓。
    if (!_heldMarkets.contains(_filterMarket)) _filterMarket = null;
  }

  bool _stocksLoaded = false;
  bool _initialLoadFailed = false;
  StockSnapshot? _storageBase;
  List<ClosedPosition> get closedPositions => _storageBase?.closed ?? const [];
  List<DividendRecord> _allReceipts(StockModel stock) => [
    ...?_dividendRecords[stock.positionKey],
    for (final p in closedPositions)
      if (_security(p.stock) == _security(stock) &&
          p.stock.institutionId == stock.institutionId)
        ...p.dividends,
  ];
  bool _positionSaving = false;
  late final _corporateService =
      widget.corporateActionService ?? CorporateActionService();
  final _corporateEvents = <String, List<CorporateAction>>{};
  late final _dividendService =
      widget.dividendService ?? DividendAnnouncementService();
  final _dividendEvents = <String, List<DividendAnnouncement>>{};
  late final StreamSubscription<(String, DividendAnnouncementResult)>
  _dividendUpdates;
  bool _loadingDividend = false;
  late final _estimateRevision =
      _demo?.dividendEstimatesRevision ??
      SettingsService.dividendEstimatesRevision;
  Map<String, DividendEstimateOverride> _estimates = {};
  Future<void> _loadEstimates() async {
    final values =
        _demo?.estimates ?? await SettingsService.getDividendEstimates();
    if (mounted) setState(() => _estimates = values);
  }

  static final _security = DividendAnnouncementService.securityKey;

  void _acceptDividend(String key, DividendAnnouncementResult result) {
    if (!mounted ||
        identical(_dividendEvents[key], result.announcements) ||
        result.status == DividendSourceStatus.failed ||
        result.status == DividendSourceStatus.unsupported) {
      return;
    }
    setState(() => _dividendEvents[key] = result.announcements);
  }

  void _queryCompanyActions({
    bool force = false,
    bool includeDividends = true,
  }) {
    final securities = StockModel.actionGroups(stocks).map((g) => g.first);
    final queue = securities.toList();
    final previous = _corporateLoad;
    _corporateLoad = () async {
      // 新持仓加载后仍需核对本轮证券，不能只等待旧列表的查询。
      try {
        await previous;
      } catch (_) {
        // 上轮异常不阻止本轮重新查询。
      }
      // A forced price refresh does not invalidate verified split history.
      if (mounted) await _loadCorporateActions(queue);
    }();
    unawaited(_corporateLoad);
    if (includeDividends) {
      unawaited(_loadDividendActions(securities.toList(), force: force));
    }
  }

  Future<void> _loadDividendActions(
    List<StockModel> queue, {
    required bool force,
  }) async {
    if (_loadingDividend || !mounted) return;
    _loadingDividend = true;
    try {
      Future<void> worker() async {
        while (queue.isNotEmpty && mounted) {
          final stock = queue.removeLast();
          final result = await _dividendService.fetch(stock, force: force);
          _acceptDividend(_security(stock), result);
        }
      }

      await Future.wait(List.generate(3, (_) => worker()));
    } finally {
      _loadingDividend = false;
    }
  }

  List<CompanyActionItem> _companyActions(StockModel stock) {
    final records = _operationRecords[stock.positionKey] ?? [];
    final splits = CorporateActionPolicy.pending(
      stock,
      records,
      _corporateEvents[_security(stock)] ?? [],
    );
    final now = DateTime.now();
    final dividends = stockDividendActions(
      stock,
      records,
      _allReceipts(stock),
      _dividendEvents[_security(stock)] ?? [],
      now: now,
      estimates: _estimates,
    );
    return [
      for (final event in splits)
        if (stockSplitInWindow(event.date, now))
          CompanyActionItem.forSplit(
            event,
            () => _showCorporateAction(stock, event),
          ),
      for (final event in dividends)
        CompanyActionItem.forDividend(
          event,
          () => _showDividendAction(stock, event),
          review: IncomeRange.initial.includesPastDividend(event, now),
          estimate: event.estimateIn(_estimates, positionId: stock.positionId),
        ),
    ]..sort((a, b) {
      final date = a.date.compareTo(b.date);
      return date == 0 ? a.id.compareTo(b.id) : date;
    });
  }

  Future<void> _showDividendAction(
    StockModel stock,
    DividendAnnouncement row,
  ) => showDividendAnnouncementDetails(
    context,
    stock: stock,
    row: row,
    records: _operationRecords[stock.positionKey] ?? [],
    dividends: _allReceipts(stock),
    currency: selectedCurrency,
    initialEstimate: row.estimateIn(_estimates, positionId: stock.positionId),
    onRegister: showDividendEntry,
  );
  bool _loadingCorporate = false;
  Future<void>? _corporateLoad;
  final _corporateConflicts = <String, Set<String>>{};
  final _verifiedCorporate = <String, DateTime>{};
  bool _verified(StockModel stock) {
    final at = _verifiedCorporate[_security(stock)];
    return at != null &&
        CorporateActionService.verificationCurrent(stock, at, DateTime.now());
  }

  Future<void> _loadCorporateActions(List<StockModel> queue) async {
    if (_loadingCorporate || !mounted) return;
    _loadingCorporate = true;
    try {
      Future<void> worker() async {
        while (queue.isNotEmpty && mounted) {
          final stock = queue.removeLast();
          CorporateActionResult result;
          try {
            result = await _corporateService.fetch(stock);
          } catch (_) {
            result = const CorporateActionResult([], unavailable: true);
          }
          if (!mounted) return;
          final key = _security(stock);
          if (!result.canVerifyHistory) {
            _verifiedCorporate.remove(key);
          } else {
            _verifiedCorporate[key] = result.requestedAt ?? DateTime.now();
          }
          if (!result.unavailable) {
            setState(() {
              _corporateEvents[key] = result.events;
              _corporateConflicts[key] = result.conflictingIds;
            });
          }
        }
      }

      await Future.wait(List.generate(3, (_) => worker()));
    } finally {
      _loadingCorporate = false;
    }
  }

  CorporateAction? _pendingCorporate(StockModel stock) {
    final pending = CorporateActionPolicy.pending(
      stock,
      _operationRecords[stock.positionKey] ?? [],
      _corporateEvents[_security(stock)] ?? [],
    );
    return pending.isEmpty ? null : pending.first;
  }

  void _showCorporateAction(StockModel stock, CorporateAction event) {
    final openedRecords = List<OperationRecord>.of(
      _operationRecords[stock.positionKey] ?? [],
    );
    showAppBottomSheet<void>(
      context: context,
      builder: (_) => CorporateActionSheet(
        stock: stock,
        records: openedRecords,
        sourceConflict:
            _corporateConflicts[_security(stock)]?.contains(event.id) ?? false,
        event: event,
        onResolve: (applied) =>
            _resolveCorporateAction(stock, event, applied, openedRecords),
      ),
    );
  }

  Future<void> _resolveCorporateAction(
    StockModel original,
    CorporateAction event,
    bool applied,
    List<OperationRecord> openedRecords,
  ) async {
    if (_positionSaving) throw PositionChangedException();
    _positionSaving = true;
    try {
      await _refreshInFlight;
      await _saveAll();
      final latest = await _readStocks();
      final matches = latest.stocks.where(
        (s) => s.positionKey == original.positionKey,
      );
      if (matches.length != 1) throw PositionChangedException();
      final stock = matches.single;
      final records = latest.operations[stock.positionKey] ?? [];
      final currentEvents = (_corporateEvents[_security(stock)] ?? []).where(
        (e) => e.id == event.id,
      );
      if (currentEvents.length != 1 ||
          currentEvents.single.factor != event.factor ||
          currentEvents.single.effectiveAt != event.effectiveAt ||
          (applied &&
              (_corporateConflicts[_security(stock)]?.contains(event.id) ??
                  false)) ||
          storageFingerprint(
                recordsToJson({stock.positionKey: openedRecords}),
              ) !=
              storageFingerprint(recordsToJson({stock.positionKey: records}))) {
        _publishCommitted(latest);
        throw PositionChangedException();
      }
      if (records.any((r) => r.corporateAction?.event.id == event.id)) {
        throw PositionChangedException();
      }
      if (stock.hasTradeConflict ||
          event.security != stock.securityKey ||
          !event.isDue(DateTime.now()) ||
          (applied &&
              (CorporateActionPolicy.needsReview(stock, records, event) ||
                  !CorporateActionPolicy.pending(stock, records, [
                    event,
                  ]).contains(event)))) {
        throw PositionChangedException();
      }
      if (stock.shares != original.shares ||
          StockCalculator.calculateRecordStats(records).netCost !=
              StockCalculator.calculateRecordStats(
                _operationRecords[stock.positionKey] ?? [],
              ).netCost) {
        throw PositionChangedException();
      }
      final record = CorporateActionPolicy.resolution(
        event,
        applied: applied,
        now: DateTime.now(),
      );
      final committed = await _saveOperations({
        ...latest.operations,
        stock.positionKey: [record, ...records],
      }, base: latest);
      if (mounted) _publishCommitted(committed);
    } finally {
      _positionSaving = false;
    }
  }

  String selectedCurrency = AppConfig.defaultCurrency;
  String? _expandedPositionKey;
  // 每只股票的操作记录
  final Map<String, List<OperationRecord>> _operationRecords = {};
  // 每只股票的派息记录
  final Map<String, List<DividendRecord>> _dividendRecords = {};
  Map<String, List<DividendRecord>> get dividendRecords =>
      Map.unmodifiable(_dividendRecords);
  Map<String, List<OperationRecord>> get operationRecords =>
      Map.unmodifiable(_operationRecords);

  /// 所有派息登记共用表单、权益检查及原子保存。
  void showDividendEntry(StockModel stock, DividendRecord? initial) {
    if (!_canUseStock(stock)) return;
    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => TradeEntrySheet(
        stock: stock,
        mode: TradeEntryMode.dividend,
        initialDividend: initial,
        canSelectCurrency: true,
        onDividend: (record) async {
          if (!_canUseStock(stock)) return;
          if (record.announcementId != null &&
              _allReceipts(stock)
                  .any((r) => r.announcementId == record.announcementId)) {
            return;
          }
          try {
            await _refreshInFlight;
            await _saveAll();
            if (!mounted || !_canUseStock(stock)) return;
            final updated = [...?_dividendRecords[stock.positionKey], record];
            final committed = await _saveDividends({
              ..._dividendRecords,
              stock.positionKey: updated,
            }, base: _storageBase);
            if (!mounted) return;
            _publishCommitted(committed);
            widget.onHeaderChanged?.call();
            CenterToast.saved(context, message: StockConfig.dividendSuccess);
            if (ctx.mounted) Navigator.pop(ctx);
            AppReview.instance.afterSave(context, entries: stocks.length);
          } catch (error) {
            if (ctx.mounted) {
              CenterToast.failure(
                ctx,
                error,
                message: AssetConfig.assetSaveFailed,
              );
            }
          }
        },
      ),
    );
  }

  // 行情服务实例和定时刷新
  late final StockQuoteService _quoteService =
      widget.quoteService ?? StockQuoteService();
  final ExchangeRateService _exchangeRateService = ExchangeRateService();
  Timer? _priceRefreshTimer;
  bool _isForeground = true;
  Future<bool>? _refreshInFlight;
  int _manualRefreshes = 0;
  bool get _manualRefreshing => _manualRefreshes > 0;
  DateTime? _lastFullQuoteRequest;
  bool _quoteTimedOut = false;
  bool get quoteTimedOut => _quoteTimedOut;
  bool _usingEnglishNames = usesEnglishStockNames;
  bool _backfillAfterLoad = false;

  TodayProfitSeries? _today;
  int _loadGeneration = 0;
  bool _correctingProfit = false;
  DateTime _profitNow() => widget.profitClock?.call() ?? DateTime.now();

  TodayProfitSeries? get _currentSeries {
    final session = _today?.latest?.session;
    final now = _profitNow();
    if (session != null) {
      return StockSession.isCurrent(session, now) ? _today : null;
    }
    return _today?.day == localPortfolioDay(now) ? _today : null;
  }

  // 排序状态
  String _sortColumn = 'holdings'; // 排序字段：name（代码）、holdings（持仓价值）。
  bool _sortAscending = false;
  // 市场筛选
  String? _filterMarket;

  /// 数据是否有变更（脏标记），用于异步写入本地与 iCloud
  bool _dataDirty = false;

  /// 是否正在保存，防止并发写入交错
  bool _saving = false;

  /// 当前进行中的保存任务（供并发调用等待）
  Future<void> _saveInFlight = Future.value();

  // 汇总采用现有行情中最早的请求时间，避免部分刷新掩盖旧行情。
  DateTime? get _lastRefreshTime {
    if (_demo != null) return _demo.now;
    if (_quoteRefreshFailed) return null;
    final times =
        stocks
            .where((stock) => !stock.isCustom)
            .map((stock) => _quoteService.requestedAt(stock.secid))
            .whereType<DateTime>()
            .toList()
          ..sort();
    return times.isEmpty ? null : times.first;
  }

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _estimateRevision.addListener(_loadEstimates);
    _dividendUpdates = _dividendService.updates.listen((update) {
      if (stocks.any((stock) => _security(stock) == update.$1)) {
        _acceptDividend(update.$1, update.$2);
      }
    });
    if (_demo != null) {
      selectedCurrency = widget.selectedCurrency;
      _reloadAfterRecovery();
      return;
    }
    WidgetsBinding.instance.addObserver(this);
    MarketHours.revision.addListener(_hoursChanged);
    L10n.notifier.addListener(_onLanguageChanged);
    IcloudStorage.dataRevision.addListener(_reloadAfterRecovery);
    StockDataManager.loadSettings()
        .then((_) {
          _loadSavedCurrency();
          _loadSortSettings();
        })
        .catchError((Object error) {
          if (mounted) CenterToast.failure(context, error);
        });
    _reloadAfterRecovery();
    _startRefresh();
  }

  @override
  void didUpdateWidget(StockPortfolioPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedCurrency != selectedCurrency) {
      selectedCurrency = widget.selectedCurrency;
    }
  }

  /// 从本地存储加载默认货币
  Future<void> _loadSavedCurrency() async {
    final saved = await SettingsService.getDefaultCurrency();
    if (saved != null && mounted) {
      setState(() => selectedCurrency = saved);
    }
  }

  /// 加载排序设置
  Future<void> _loadSortSettings() async {
    final column = await SettingsService.getSortColumn();
    final ascending = await SettingsService.getSortAscending();
    if (mounted) {
      setState(() {
        _sortColumn = column;
        _sortAscending = ascending;
      });
    }
  }

  /// 从本地加载股票和记录，并尝试从 iCloud 拉取最新
  void _reloadAfterRecovery() {
    unawaited(_loadEstimates());
    if (_initialLoadFailed) setState(() => _initialLoadFailed = false);
    final load = _syncStockData();
    final generation = _loadGeneration;
    unawaited(
      load.catchError((Object error) {
        if (!mounted || generation != _loadGeneration) return;
        if (!_stocksLoaded) setState(() => _initialLoadFailed = true);
        CenterToast.failure(context, error);
      }),
    );
  }

  void _onLanguageChanged() {
    if (_usingEnglishNames == usesEnglishStockNames) return;
    _usingEnglishNames = usesEnglishStockNames;
    _backfillAfterLoad = _usingEnglishNames && !_stocksLoaded;
    if (_usingEnglishNames && _stocksLoaded) unawaited(_backfillNames());
  }

  Future<void> _backfillNames() async {
    try {
      final names = await StockNameService.instance.lookupMissingNames(stocks);
      if (names.isEmpty) return;
      await _refreshInFlight;
      if (_saving) await _saveInFlight;
      if (!mounted || !usesEnglishStockNames || _positionSaving || _dataDirty) {
        return;
      }
      final current = stocks;
      // 按证券身份补名，不能把查询前的价格、交易或已清仓的股票写回。
      final saved = await IcloudStorage.fillStockEnglishNames(names);
      if (!mounted ||
          !identical(stocks, current) ||
          _positionSaving ||
          _saving ||
          _dataDirty) {
        return;
      }
      _publishCommitted(saved);
    } catch (error) {
      // 名称为可选数据，后续行情刷新可重试。
      debugPrint('[股票名称] 补取未完成: ${error.runtimeType}');
    }
  }

  void _publishCommitted(StockSnapshot saved) {
    if (!mounted) return;
    setState(() {
      _storageBase = saved;
      stocks = saved.stocks;
      _stocksLoaded = true;
      _operationRecords
        ..clear()
        ..addAll(saved.operations);
      _dividendRecords
        ..clear()
        ..addAll(saved.dividends);
    });
    widget.onHeaderChanged?.call();
  }

  Future<void> _syncStockData() async {
    final generation = ++_loadGeneration;
    final snapshot = await _readStocks();
    final data = (snapshot.stocks, snapshot.operations, snapshot.dividends);
    TodayProfitSeries? series;
    if (_demo == null) {
      try {
        series = await IcloudStorage.loadLocalTodayProfit(
          now: _profitNow(),
          stocks: snapshot,
        );
      } catch (error) {
        // A damaged history must not prevent loading the portfolio.
        if (mounted && generation == _loadGeneration) {
          CenterToast.failure(context, error);
        }
      }
    }
    if (!mounted || generation != _loadGeneration) return;
    _storageBase = snapshot;
    setState(() {
      _today = series;
      stocks = data.$1;
      _stocksLoaded = true;
      _operationRecords
        ..clear()
        ..addAll(data.$2);
      _dividendRecords
        ..clear()
        ..addAll(data.$3);
      if (_demo != null) {
        stocks = stocks
            .map(
              (s) => StockDataManager.recalculateStock(
                s,
                _operationRecords[s.positionKey],
              ),
            )
            .toList();
      }
    });
    widget.onHeaderChanged?.call();
    if (_backfillAfterLoad) {
      _backfillAfterLoad = false;
      unawaited(_backfillNames());
    }
    _queryCompanyActions();
  }

  Future<void> _correctToday({ProfitSnapshot? point}) async {
    final series = _currentSeries;
    final baseline = series?.baseline;
    if (_demo != null ||
        _correctingProfit ||
        series == null ||
        baseline == null) {
      return;
    }
    final openedGeneration = _loadGeneration;
    final reset = point == null;
    final title = L10n.t(reset ? 'profitResetToday' : 'profitRemovePoint');
    final confirmed = await ConfirmDeleteDialog.show(
      context,
      title: title,
      content: reset
          ? L10n.t('profitResetTodayHint')
          : "${AppDateTime.timestamp(point.time, seconds: true)}\n${L10n.t('profitRemovePointHint')}",
      icon: reset ? Icons.restart_alt : Icons.delete_outline,
      confirmText: reset ? title : AppConfig.btnDelete,
    );
    if (!confirmed || !mounted || _correctingProfit) return;
    _correctingProfit = true;
    try {
      await _refreshInFlight;
      if (!mounted) return;
      final current = _currentSeries;
      if (openedGeneration != _loadGeneration ||
          current?.day != series.day ||
          current?.baseline != baseline) {
        CenterToast.warning(context, L10n.t('analysisUnavailable'));
        return;
      }
      final generation = ++_loadGeneration;
      final saved = reset
          ? await IcloudStorage.clearLocalTodayProfit(
              series.day,
              baseline,
              at: _profitNow(),
            )
          : await IcloudStorage.removeTodayPoint(
              point,
              baseline,
              localDay: true,
              at: _profitNow(),
            );
      if (!mounted || generation != _loadGeneration) return;
      setState(() => _today = saved);
      CenterToast.success(context, L10n.t('operationCompleted'));
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    } finally {
      _correctingProfit = false;
    }
  }

  /// 标记数据已变更，并立即异步保存到本地（同步 iCloud 由内部处理）
  void _markDirty() {
    _dataDirty = true;
    widget.onHeaderChanged?.call();
    unawaited(
      _saveAll().catchError((Object error) {
        _dataDirty = true;
        if (mounted) CenterToast.failure(context, error);
      }),
    );
  }

  /// 真正写入本地（同步到 iCloud 由内部按配置处理）
  /// 若已有保存进行中，则等待其完成后再处理新产生的脏数据，避免并发交错
  Future<void> _saveAll() async {
    while (_saving) {
      await _saveInFlight;
    }
    if (!_dataDirty) return;
    _saving = true;
    final completer = Completer<void>();
    _saveInFlight = completer.future;
    unawaited(_saveInFlight.catchError((Object _) {}));
    try {
      // 循环处理：保存期间的任何新编辑会重新置脏，确保不丢失
      while (_dataDirty) {
        _dataDirty = false;
        final committed = await _commit(
          stocks,
          _operationRecords,
          _dividendRecords,
          base: _storageBase,
        );
        _publishCommitted(committed);
      }
      completer.complete();
    } catch (e) {
      _dataDirty = true;
      completer.completeError(e);
      rethrow;
    } finally {
      _saving = false;
    }
  }

  void _hoursChanged() {
    if (!mounted) return;
    final held = stocks.where((s) => s.shares > 0);
    if (held.any((s) => ExchangeSession.exchangeZone(s) == null)) return;
    final recent = _profitNow().subtract(const Duration(days: 30));
    final relevant = held.followedBy(
      _storageBase?.closed
              .where(
                (p) => !(p.sale.executedAt ?? p.sale.date).isBefore(recent),
              )
              .map((p) => p.stock) ??
          const <StockModel>[],
    );
    if (!relevant.any(
      (s) => MarketHours.changed(ExchangeSession.exchangeZone(s)),
    )) {
      return;
    }
    _lastFullQuoteRequest = null;
    setState(() => _today = null);
    unawaited(_refreshAll(forceQuotes: true));
  }

  @override
  void dispose() {
    MarketHours.revision.removeListener(_hoursChanged);
    L10n.notifier.removeListener(_onLanguageChanged);
    IcloudStorage.dataRevision.removeListener(_reloadAfterRecovery);
    WidgetsBinding.instance.removeObserver(this);
    _priceRefreshTimer?.cancel();
    _estimateRevision.removeListener(_loadEstimates);
    _dividendUpdates.cancel();
    _corporateService.dispose();
    if (widget.dividendService == null) _dividendService.dispose();
    super.dispose();
  }

  /// 应用生命周期监听：进入后台时写入 iCloud，回到前台时拉取
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _isForeground = false;
      if (_dataDirty) _saveAll();
      unawaited(_recordProfitOnPaused());
    } else if (state == AppLifecycleState.resumed) {
      _isForeground = true;
      unawaited(_refreshAll());
    }
  }

  void _startRefresh() {
    Future.delayed(Duration(seconds: AppConfig.refreshInitialDelaySec), () {
      if (mounted) _refreshAll();
    });
    _priceRefreshTimer = Timer.periodic(
      Duration(seconds: AppConfig.refreshIntervalSec),
      (_) {
        if (mounted) _refreshAll();
      },
    );
  }

  // A concurrent overview must not enqueue another forced quote batch or
  // cause a second stock sample. A cached batch alone cannot satisfy a pull.
  Future<bool> refreshForOverview({
    required bool force,
    required bool reuseFresh,
  }) async {
    if (_demo != null) return refreshQuotes(publishOverview: false);
    final active = _refreshInFlight;
    if (active != null) {
      final ready = await active;
      if (ready || !force || !_lastBatchCached) return ready;
      if (!mounted) return false;
      if (_refreshInFlight case final next?) return next;
    }
    if (reuseFresh && lastFreshValuationStartedAt != null) return true;
    return refreshQuotes(publishOverview: false, forceQuotes: force);
  }

  bool _lastBatchCached = false;
  bool _overviewRequestedQuotes = false;
  VoidCallback? _joinedPull;

  /// Returns whether the requested quotes are fresh for this refresh.
  Future<bool> refreshQuotes({
    bool publishOverview = true,
    bool forceQuotes = true,
    VoidCallback? onQuotesReady,
  }) async {
    if (_demo != null) {
      await _syncStockData();
      return true;
    }
    return _refreshAll(
      forceQuotes: forceQuotes,
      publishOverview: publishOverview,
      onQuotesReady: onQuotesReady,
    );
  }

  bool _pullPending = false;
  Future<void> _pullToRefresh() {
    if (_pullPending) {
      if (_pricesUpdated && _loadingCorporate && widget.active) {
        CenterToast.info(context, L10n.t('profitVerifying'));
      }
      return Future.value();
    }
    _pullPending = true;
    final visible = Completer<void>();
    void finish() {
      if (!visible.isCompleted) visible.complete();
    }

    unawaited(
      _manualRefresh(onQuotesReady: finish).whenComplete(() {
        _pullPending = false;
        finish();
      }),
    );
    if (_demo == null && StockExploreAction.supported) {
      unawaited((widget.researchDesk ?? ResearchDesk.shared).checkStockNews());
    }
    return visible.future;
  }

  Future<void> _manualRefresh({VoidCallback? onQuotesReady}) async {
    setState(() => _manualRefreshes++);
    Timer? verification;
    var showing = true;
    void stop() {
      if (!showing) return;
      showing = false;
      if (mounted) setState(() => _manualRefreshes--);
    }

    try {
      final complete = await refreshQuotes(
        onQuotesReady: onQuotesReady == null
            ? null
            : () {
                stop();
                onQuotesReady();
                verification = Timer(const Duration(milliseconds: 900), () {
                  if (mounted && widget.active && _loadingCorporate) {
                    CenterToast.info(context, L10n.t('profitVerifying'));
                  }
                });
              },
      );
      if (!mounted || !widget.active) return;
      final held = stocks.any((stock) => stock.shares > 0);
      if (_demo != null || (complete && !held)) {
        CenterToast.success(context, L10n.t('operationCompleted'));
      } else if (complete && _lastProfitWrite.accepted) {
        final note = _todayNote;
        if (note != null) {
          CenterToast.info(context, note);
        } else {
          CenterToast.success(context, L10n.t('operationCompleted'));
        }
      } else {
        CenterToast.warning(context, _sampleProblem);
      }
    } catch (error) {
      if (mounted && widget.active) CenterToast.failure(context, error);
    } finally {
      verification?.cancel();
      stop();
    }
  }

  bool _pricesUpdated = false;
  String get _sampleProblem {
    final reason = !_quoteTimedOut && _missingQuotes.isNotEmpty
        ? _quoteNote('quoteUnavailable', _missingQuotes)
        : _refreshProblem();
    return _pricesUpdated ? '${L10n.t("profitNotUpdated")}\n$reason' : reason;
  }

  Set<String> _missingQuotes = {}, _missingPrevious = {}, _reusedQuotes = {};

  String _quoteNote(String key, Set<String> symbols) =>
      [L10n.t(key), ...symbols.take(3)].join(' · ');

  String? get valuationIssue {
    if (_demo != null || _refreshInFlight != null || !_stocksLoaded) {
      return null;
    }
    if (_missingQuotes.isNotEmpty) {
      return _quoteNote('quoteUnavailable', _missingQuotes);
    }
    if (_quoteRefreshFailed || !_canRecordCorporatePerformance) {
      return _sampleProblem;
    }
    return null;
  }

  String? get _todayNote {
    if (_demo != null) return null;
    if (_refreshInFlight != null) {
      return _pricesUpdated && _loadingCorporate
          ? L10n.t('profitVerifying')
          : null;
    }
    if (valuationIssue case final problem?) return problem;
    if (_missingPrevious.isNotEmpty && !_usesLocalBaseline) {
      return _quoteNote('previousCloseMissing', _missingPrevious);
    }
    if (_pricesUpdated && !_lastProfitWrite.accepted) return _sampleProblem;
    if (_currentSeries?.baseline == null || _currentSeries?.latest == null) {
      if (_lastProfitWrite == SampleWriteResult.failed) {
        return L10n.t('operationStorageError');
      }
      final now = _profitNow();
      final prior = _usesLocalBaseline && _currentSeries?.baseline == null;
      final date = prior ? DateTime(now.year, now.month, now.day - 1) : now;
      return '${AppDateTime.date(date)} · ${L10n.t("valuationMissing")}';
    }
    if (_reusedQuotes.isNotEmpty) {
      return _quoteNote('recentQuoteUsed', _reusedQuotes);
    }
    return null;
  }

  bool get _usesLocalBaseline => stocks.any(
    (s) => s.shares > 0 && ExchangeSession.exchangeZone(s) == null,
  );

  String _refreshProblem() {
    if (_quoteTimedOut) return L10n.t('operationTimeout');
    if (stocks.any((s) => s.hasTradeConflict)) {
      return L10n.t('syncTradeConflict');
    }
    if (!StockDataManager.hasCompletePositionHistory(
      stocks,
      _operationRecords,
    )) {
      return L10n.t('corporateReview');
    }
    if (_quoteRefreshFailed) {
      if (!_exchangeRateService.canSample &&
          stocks.any(
            (s) =>
                s.shares > 0 &&
                ExchangeRateService.requiresExchangeRate(
                  s.currency,
                  AppConfig.defaultCurrency,
                ),
          )) {
        return L10n.t('exchangeRateIncomplete');
      }
      return L10n.t('analysisCached');
    }
    if (!_canRecordCorporatePerformance) {
      final missing = stocks.where(
        (s) => !s.isCustom && s.shares > 0 && !_verified(s),
      );
      if (missing.any(
        (s) => _corporateConflicts[_security(s)]?.isNotEmpty == true,
      )) {
        return L10n.t('corporateSourceConflict');
      }
      return [
        L10n.t('corporateActions'),
        if (missing.isEmpty)
          L10n.t('corporateDue')
        else ...[
          L10n.t('aiRefreshFailed'),
          ...missing.map((s) => s.symbol).toSet().take(3),
        ],
      ].join(' · ');
    }
    if (_lastProfitWrite == SampleWriteResult.failed) {
      return L10n.t('operationStorageError');
    }
    return L10n.t('analysisCached');
  }

  Future<bool> _refreshAll({
    bool forceQuotes = false,
    bool publishOverview = true,
    VoidCallback? onQuotesReady,
  }) {
    if (_demo != null ||
        !_isForeground ||
        !mounted ||
        _positionSaving ||
        _correctingProfit) {
      return Future.value(false);
    }
    if (_refreshInFlight != null) {
      if (_overviewRequestedQuotes && onQuotesReady != null) {
        if (_pricesUpdated && _loadingCorporate) {
          onQuotesReady();
        } else {
          _joinedPull = onQuotesReady;
        }
        return _refreshInFlight!;
      }
      if (!forceQuotes) return _refreshInFlight!;
      return _refreshInFlight!.then(
        (_) => _refreshAll(
          forceQuotes: true,
          publishOverview: publishOverview,
          onQuotesReady: onQuotesReady,
        ),
      );
    }
    _pricesUpdated = false;
    _lastBatchCached = false;
    _overviewRequestedQuotes = !publishOverview && forceQuotes;
    final future = _performRefresh(
      onQuotesReady: onQuotesReady,
      forceQuotes: forceQuotes,
      publishOverview: publishOverview,
    );
    setState(() {
      _refreshInFlight = future;
    });
    widget.onRefreshingChanged?.call(true);
    return future.whenComplete(() {
      _overviewRequestedQuotes = false;
      _joinedPull = null;
      if (!mounted) {
        _refreshInFlight = null;
        return;
      }
      setState(() => _refreshInFlight = null);
      widget.onRefreshingChanged?.call(false);
    });
  }

  Future<void> _refreshRates() async {
    try {
      await StockDataManager.fetchExchangeRates(_exchangeRateService);
    } catch (error) {
      // Only conversions that need a missing rate block a sample.
      debugPrint('[Rates] ${error.runtimeType}');
    }
  }

  Future<bool> _performRefresh({
    required bool forceQuotes,
    required bool publishOverview,
    VoidCallback? onQuotesReady,
  }) async {
    collapseExpandedStock();

    await StockDataManager.loadSettings();
    if (_dataDirty) await _saveAll();
    final rates = _refreshRates();
    final generation = _loadGeneration;
    final data = await StockDataManager.loadStocks();
    if (!mounted || generation != _loadGeneration) return false;
    // Keep changes made while awaiting disk/iCloud.
    if (!_dataDirty) {
      setState(() {
        stocks = data.$1;
        _stocksLoaded = true;
        _operationRecords
          ..clear()
          ..addAll(data.$2);
        _dividendRecords
          ..clear()
          ..addAll(data.$3);
      });
    }
    _queryCompanyActions(force: forceQuotes);
    final ready = await _refreshQuotesAndRecord(
      generation,
      rates: rates,
      onQuotesReady: onQuotesReady,
      forceQuotes: forceQuotes,
    );
    if (!mounted || generation != _loadGeneration) return false;
    widget.onHeaderChanged?.call();
    if (ready && publishOverview) widget.onFreshValuation?.call();
    return ready;
  }

  Future<bool> _refreshQuotesAndRecord(
    int generation, {
    Future<void>? rates,
    VoidCallback? onQuotesReady,
    bool forceQuotes = false,
  }) async {
    final startedAt = DateTime.now();
    final original = stocks;
    bool isCurrent() =>
        mounted &&
        generation == _loadGeneration &&
        !_positionSaving &&
        !_correctingProfit;
    // Co-expire the sampling batch so quotes fetched seconds apart cannot
    // keep alternating between fresh and cached across automatic refreshes.
    final lastFullRequest = _lastFullQuoteRequest;
    final hasListedHoldings = original.any((s) => s.shares > 0 && !s.isCustom);
    // A pre-open cache cannot supply the new session's previous close.
    final fetchFullBatch =
        forceQuotes ||
        (hasListedHoldings &&
            (lastFullRequest == null ||
                StockDataManager.marketOpenedSince(
                  original,
                  lastFullRequest,
                  startedAt,
                ) ||
                localPortfolioDay(lastFullRequest) !=
                    localPortfolioDay(startedAt) ||
                startedAt.difference(lastFullRequest) >=
                    const Duration(minutes: AppConfig.quoteCacheTTLMin)));
    if (fetchFullBatch && hasListedHoldings) _lastFullQuoteRequest = startedAt;
    var quotes = <String, StockQuote?>{};
    var batch = QuoteBatch.incomplete;
    Set<String> missing = {}, previous = {}, reused = {};
    var timedOut = false;
    final updated = await StockDataManager.fetchQuotesAndSave(
      _quoteService,
      original,
      _operationRecords,
      _dividendRecords,
      forceQuotes: fetchFullBatch,
      rates: rates,
      onTimeout: (secid) {
        if (original.any(
          (s) => s.shares > 0 && !s.isCustom && s.secid == secid,
        )) {
          timedOut = true;
        }
      },
      onBatch: (value) => batch = value,
      onQuoteStatus: (m, p, r) {
        missing = m;
        previous = p;
        reused = r;
      },
      onFreshQuotes: (value) => quotes = value,
      isCurrent: () => isCurrent() && identical(stocks, original),
    );
    if (!isCurrent() || !identical(stocks, original)) return false;
    _missingQuotes = missing;
    _missingPrevious = previous;
    _reusedQuotes = reused;
    _lastBatchCached = batch == QuoteBatch.cached;
    var ready = batch == QuoteBatch.fresh;
    _quoteRefreshFailed = batch == QuoteBatch.incomplete;
    _quoteTimedOut = _quoteRefreshFailed && timedOut;
    // A recovered price keeps its original expiry. Retry on the next pass.
    if (_quoteRefreshFailed || reused.isNotEmpty) _lastFullQuoteRequest = null;
    setState(() => stocks = updated);
    _pricesUpdated = ready && hasListedHoldings;
    // The list can show prices immediately. The sample transaction still
    // waits for verified share units, even after pull-to-refresh finishes.
    if (_pricesUpdated && _loadingCorporate) {
      onQuotesReady?.call();
      _joinedPull?.call();
    }
    // Missing or cached quotes cannot produce a sample, even with verified actions.
    if (ready) await _corporateLoad;
    if (!isCurrent() || !identical(stocks, updated)) return false;
    bool sampleCurrent() {
      final now = DateTime.now();
      return isCurrent() &&
          identical(stocks, updated) &&
          _canRecordCorporatePerformance &&
          now.difference(startedAt) <
              const Duration(minutes: AppConfig.quoteCacheTTLMin) &&
          !now.isBefore(startedAt) &&
          !StockDataManager.marketOpenedSince(original, startedAt, now) &&
          StockDataManager.canSample(
            original,
            quotes,
            allowEmpty: true,
            now: now,
          );
    }

    ready = ready && sampleCurrent();
    final hasHoldings = updated.any((stock) => stock.shares > 0);
    final source = ready ? await IcloudStorage.loadStockSnapshot() : null;
    if (!isCurrent() || !identical(stocks, updated)) return false;
    if (source != null && source.valuationKey != _valuationIdentity) {
      ready = false;
      _lastFullQuoteRequest = null;
    }
    final finalClose = source?.hasConfirmedFinalClose(startedAt) ?? false;
    if (ready && (hasHoldings || finalClose)) {
      const currency = AppConfig.defaultCurrency;
      final summary = StockDataManager.calculateAssetSummary(
        updated,
        _operationRecords,
        _dividendRecords,
        currency,
      );
      _lastProfitWrite = await IcloudStorage.recordProfitIfNeeded(
        summary.totalProfit -
            StockCalculator.performanceAdjustment(
              updated,
              _operationRecords,
              currency,
            ),
        currency,
        holdingProfit: summary.totalProfit,
        holdingDividends: summary.holdingDividends.total,
        finalClose: finalClose,
        stockSource: source,
        sessionQuotes: quotes,
        quoteService: _quoteService,
        valuationStocks: updated,
        startedAt: startedAt,
        localDay: true,
        isCurrent: sampleCurrent,
      );
      if (!_lastProfitWrite.accepted) {
        _lastFullQuoteRequest = null;
      }
      debugPrint('[ProfitHistory] ${_lastProfitWrite.name}');
    } else {
      _lastProfitWrite = SampleWriteResult.skippedIncomplete;
    }
    if (!isCurrent()) return false;
    if (!identical(stocks, updated)) return false;
    ready = ready && sampleCurrent();
    if (ready) {
      _lastFreshValuationStartedAt = startedAt;
      lastFreshStockSource = source;
    }
    try {
      final series = await IcloudStorage.loadLocalTodayProfit(
        stocks: source,
        now: _profitNow(),
      );
      if (!isCurrent() || !identical(stocks, updated)) return false;
      setState(() => _today = series);
    } catch (error) {
      debugPrint('[ProfitHistory] read: ${error.runtimeType}');
    }
    return ready;
  }

  DateTime? _lastFreshValuationStartedAt;
  StockSnapshot? lastFreshStockSource;
  SampleWriteResult _lastProfitWrite = SampleWriteResult.skippedIncomplete;
  String get _valuationIdentity =>
      StockSnapshot(stocks, _operationRecords, _dividendRecords).valuationKey;
  DateTime? get lastFreshValuationStartedAt {
    final started = _lastFreshValuationStartedAt;
    final now = DateTime.now();
    if (started == null ||
        _quoteRefreshFailed ||
        StockDataManager.marketOpenedSince(stocks, started, now) ||
        !_canRecordCorporatePerformance ||
        lastFreshStockSource?.valuationKey != _valuationIdentity ||
        !DateUtils.isSameDay(started, now) ||
        now.difference(started).isNegative ||
        now.difference(started) >=
            const Duration(minutes: AppConfig.quoteCacheTTLMin)) {
      return null;
    }
    if (_reusedQuotes.isNotEmpty) {
      for (final stock in stocks) {
        if (stock.shares <= 0 ||
            stock.isCustom ||
            !_reusedQuotes.contains(stock.symbol)) {
          continue;
        }
        final quote = _quoteService.getCachedQuote(stock.secid);
        final at = _quoteService.requestedAt(stock.secid);
        if (quote == null ||
            at == null ||
            !StockDataManager.reusableQuote(stock, quote, at, now)) {
          return null;
        }
      }
    }
    return started;
  }

  // A quote may switch units before the user confirms the matching split.
  // Keep existing performance history and baseline until units are reconciled.
  bool get _canRecordCorporatePerformance =>
      !_loadingCorporate &&
      stocks.every((stock) {
        if (stock.isCustom || stock.shares <= 0) return true;
        final key = _security(stock);
        return _verified(stock) &&
            !CorporateActionPolicy.pending(
              stock,
              _operationRecords[stock.positionKey] ?? [],
              _corporateEvents[key] ?? [],
            ).any((event) => event.isDue(DateTime.now()));
      });

  Future<void> _recordProfitOnPaused() async {
    // iOS can send inactive and paused for one transition.
    if (_demo != null ||
        !_stocksLoaded ||
        _positionSaving ||
        _correctingProfit ||
        _refreshInFlight != null) {
      return;
    }
    final generation = _loadGeneration;
    if (!_loadingCorporate &&
        stocks.any((s) => s.shares > 0 && !s.isCustom && !_verified(s))) {
      _queryCompanyActions(includeDividends: false);
    }
    final future = _refreshQuotesAndRecord(generation, rates: _refreshRates());
    _refreshInFlight = future;
    try {
      await future;
    } catch (error) {
      debugPrint('Paused profit refresh failed: ${error.runtimeType}');
    } finally {
      _refreshInFlight = null;
    }
  }

  // 计算属性
  AssetSummary get _assetSummary => StockDataManager.calculateAssetSummary(
    stocks,
    _operationRecords,
    _dividendRecords,
    selectedCurrency,
  );
  bool get usesExchangeRates => stocks.any(
    (s) =>
        s.shares > 0 &&
        (s.totalValue != 0 || s.profitLossAmount != 0) &&
        ExchangeRateService.requiresExchangeRate(s.currency, selectedCurrency),
  );
  double get totalAssets => _assetSummary.totalAssets;
  bool _quoteRefreshFailed = false;
  bool get quoteRefreshFailed => _quoteRefreshFailed;
  StockSnapshot? get stockLedger => _storageBase;
  bool get isLoaded => _stocksLoaded;
  bool? get portfolioReady =>
      _stocksLoaded || _initialLoadFailed ? _stocksLoaded : null;
  DateTime? get lastRefreshedAt => _lastRefreshTime;
  double get totalMarketValue => _assetSummary.totalMarketValue;
  double get totalCost => _assetSummary.totalCost;
  double get totalProfit => _assetSummary.totalProfit;
  // 累计持仓盈亏保留校正后成本口径，日收益及曲线剔除校正账面差额。
  double get performanceProfit =>
      totalProfit -
      StockCalculator.performanceAdjustment(
        stocks,
        _operationRecords,
        selectedCurrency,
      );
  double get totalAfterTaxDividends => _assetSummary.totalAfterTaxDividends;
  Future<void> refreshData() => _manualRefresh();
  void showBackupDialog() => _showBackupDialog();
  void showSettingsPage() => _showSettingsPage();
  double get totalSellAmount => _assetSummary.totalSellAmount;
  double get totalRealizedPL => _assetSummary.totalRealizedPL;
  double get totalProfitPercent => _assetSummary.totalProfitPercent;

  /// 今日盈亏取最新已记录的采样与基线；当前列表可以显示部分更新的行情。
  double get todayProfit {
    if (_demo case final demo?) {
      return performanceProfit -
          CurrencyUtil.convertCurrency(
            demo.todayBaseline,
            AppConfig.defaultCurrency,
            selectedCurrency,
          );
    }
    final series = _currentSeries;
    final baseline = series?.baseline;
    final amount = series?.latest?.totalProfit;
    if (baseline == null || amount == null) return 0;
    return CurrencyUtil.convertCurrency(
      amount - baseline,
      AppConfig.defaultCurrency,
      selectedCurrency,
    );
  }

  /// 还原今日已移出持仓的平仓净额，避免清仓后分母变为零。
  double get todayProfitPercent {
    final session = _currentSeries?.latest?.session;
    if (session != null) {
      return session.capital > 0 ? session.amount / session.capital * 100 : 0;
    }
    final baseAssets =
        totalAssets +
        ClosedProfitTimeline.todayNet(
          _storageBase,
          _currentSeries?.latest?.time ?? _profitNow(),
          selectedCurrency,
        ) -
        todayProfit;
    if (baseAssets <= 0) return 0;
    return todayProfit / baseAssets * 100;
  }

  double get exchangeRate =>
      _exchangeRateService.effectiveRates[selectedCurrency] ?? double.nan;
  List<StockModel> get _filteredStocks => _filterMarket == null
      ? _accountStocks
      : _accountStocks
            .where((s) => MarketUtil.matchesFilter(_filterMarket, s.marketType))
            .toList();

  List<StockModel> get _sortedStocks => StockDataManager.sortStocks(
    _filteredStocks,
    _sortColumn,
    _sortAscending,
    selectedCurrency,
  );

  void _onColumnTap(String column) {
    collapseExpandedStock();
    setState(() {
      if (_sortColumn == column) {
        _sortAscending = !_sortAscending;
      } else {
        _sortColumn = column;
        _sortAscending = false;
      }
    });
  }

  // 事件处理
  void _onStockTap(StockModel stock) {
    setState(() {
      _expandedPositionKey = _expandedPositionKey == stock.positionKey
          ? null
          : stock.positionKey;
    });
  }

  /// 收缩已展开的股票卡片（仅收缩，不切换）
  void collapseExpandedStock() {
    if (_expandedPositionKey != null) {
      setState(() => _expandedPositionKey = null);
    }
  }

  bool _canUseStock(StockModel stock) {
    if (_demo != null || !stock.isCustom || ProService.instance.isPro) {
      return true;
    }
    unawaited(showProPage(context, reason: ProReason.customStock));
    return false;
  }

  Future<void> _recordConfirmedClose(StockSnapshot snapshot) async {
    final startedAt = DateTime.now();
    if (_demo != null || !snapshot.hasConfirmedFinalClose(startedAt)) return;
    final result = await IcloudStorage.recordProfitIfNeeded(
      0,
      AppConfig.defaultCurrency,
      holdingProfit: 0,
      holdingDividends: 0,
      finalClose: true,
      stockSource: snapshot,
      sessionQuotes: const {},
      quoteService: _quoteService,
      startedAt: startedAt,
      localDay: true,
      isCurrent: () => mounted && identical(_storageBase, snapshot),
    );
    if (!result.accepted || !mounted) return;
    try {
      final today = await IcloudStorage.loadLocalTodayProfit(now: _profitNow());
      if (mounted && identical(_storageBase, snapshot)) {
        setState(() => _today = today);
      }
    } catch (error) {
      debugPrint('[ProfitHistory] close read: ${error.runtimeType}');
    }
  }

  /// 先保存候选状态，再发布到界面；失败由调用表单显示，不能提前报成功。
  Future<void> _commitStockState(
    List<StockModel> nextStocks,
    Map<String, List<OperationRecord>> nextOperations,
    Map<String, List<DividendRecord>> nextDividends, {
    List<ClosedPosition>? closed,
  }) async {
    if (_positionSaving) throw StateError('Position save in progress');
    final base = _storageBase;
    _positionSaving = true;
    try {
      await _refreshInFlight;
      await _saveAll();
      final firstOpen =
          stocks.isEmpty && closedPositions.isEmpty && nextStocks.isNotEmpty;
      final firstClose = closedPositions.isEmpty && closed?.isNotEmpty == true;
      final committed = await _commit(
        nextStocks,
        nextOperations,
        nextDividends,
        closed: closed,
        base: base,
      );
      if (!mounted) return;
      setState(() {
        _storageBase = committed;
        stocks = committed.stocks;
        if (!committed.stocks.any(
          (stock) => stock.positionKey == _expandedPositionKey,
        )) {
          _expandedPositionKey = null;
        }
        _operationRecords
          ..clear()
          ..addAll(committed.operations);
        _dividendRecords
          ..clear()
          ..addAll(committed.dividends);
      });
      widget.onHeaderChanged?.call();
      if (firstOpen || firstClose) widget.onFirstTrade?.call(firstClose);
    } finally {
      _positionSaving = false;
    }
  }

  Future<void> _onEditStock(
    StockModel updatedStock,
    OperationRecord? record,
    bool isClosed,
  ) async {
    if (!_canUseStock(updatedStock)) return;
    final nextStocks = List<StockModel>.of(stocks);
    final nextOperations = Map<String, List<OperationRecord>>.of(
      _operationRecords,
    );
    final nextDividends = Map<String, List<DividendRecord>>.of(
      _dividendRecords,
    );
    ClosedPosition? archive;
    if (isClosed) {
      final original = stocks.singleWhere(
        (s) => s.positionKey == updatedStock.positionKey,
      );
      if (original.hasTradeConflict ||
          record == null ||
          (record.shares - original.shares).abs() > 1e-9) {
        throw StateError('Position changed');
      }
      final saleTime = record.executedAt ?? record.date;
      Map<String, double>? rates;
      if (localPortfolioDay(saleTime) == localPortfolioDay(record.date)) {
        rates = _exchangeRateService.effectiveRates;
      } else if (_demo == null) {
        // Backdated entries use a known historical rate when available.
        try {
          final day = localPortfolioDay(saleTime);
          rates = (await IcloudStorage.portfolioDays())
              .where((e) => e.day == day)
              .firstOrNull
              ?.rates;
        } catch (_) {
          // An unavailable optional rate must not prevent recording a trade.
        }
      }
      archive = ClosedPosition(
        saleRates: rates == null || rates['USD'] != 1
            ? null
            : Map.unmodifiable(rates),
        stock: original.copyWith(
          shares: 0,
          totalValue: 0,
          profitLossAmount: 0,
          profitLossPercent: 0,
        ),
        operations: [
          record.copyWith(
            date: record.date.toUtc(),
            operationTime: record.operationTime,
          ),
          ...?nextOperations[original.positionKey],
        ],
        dividends: nextDividends[original.positionKey] ?? [],
      );
      nextStocks.removeWhere((s) => s.positionKey == updatedStock.positionKey);
      nextOperations.remove(updatedStock.positionKey);
      nextDividends.remove(updatedStock.positionKey);
    } else {
      final index = nextStocks.indexWhere(
        (s) => s.positionKey == updatedStock.positionKey,
      );
      if (index < 0) throw StateError('Position unavailable');
      final records = [?record, ...?nextOperations[updatedStock.positionKey]];
      nextOperations[updatedStock.positionKey] = records;
      nextStocks[index] = StockDataManager.recalculateStock(
        updatedStock,
        records,
      );
    }
    await _commitStockState(
      nextStocks,
      nextOperations,
      nextDividends,
      closed: archive == null ? null : [archive, ...closedPositions],
    );
    if (!mounted) return;
    Navigator.pop(context);
    final committed = _storageBase;
    if (isClosed && committed != null) {
      if (committed.stocks.any((s) => s.shares > 0)) {
        unawaited(refreshQuotes());
      } else {
        unawaited(_recordConfirmedClose(committed));
      }
    }
    CenterToast.saved(
      context,
      message: L10n.t(switch (record?.action) {
        TradeAction.close => 'resultCloseSuccess',
        TradeAction.reduce => 'resultReduceSuccess',
        TradeAction.open => 'resultOpenSuccess',
        _ => 'resultAddSuccess',
      }),
    );
    AppReview.instance.afterSave(context, entries: stocks.length);
  }

  bool _hasCurrentArchive(ClosedPosition position) {
    final current = closedPositions
        .where((p) => p.id == position.id)
        .firstOrNull;
    return current != null &&
        (identical(current, position) ||
            storageFingerprint(current.toJson()) ==
                storageFingerprint(position.toJson()));
  }

  int _historyGeneration = 0;
  void _showHistory({bool allAccounts = false}) async {
    collapseExpandedStock();
    final opened = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => _historyPage(allAccounts: allAccounts)),
    );
    if (opened == true) _didReopen();
  }

  void _didReopen() {
    if (!mounted) return;
    CenterToast.saved(context, message: L10n.t('resultOpenSuccess'));
    AppReview.instance.afterSave(context, entries: stocks.length);
  }

  // 旧账本可能只剩交易或股息，新开仓不能覆盖或继承这些记录。
  bool _positionKeyInUse(String key) =>
      stocks.any((s) => s.positionKey == key) ||
      (_operationRecords[key]?.isNotEmpty ?? false) ||
      (_dividendRecords[key]?.isNotEmpty ?? false);

  ClosedPositionsPage _historyPage({
    bool embedded = false,
    bool allAccounts = false,
  }) => ClosedPositionsPage(
    key: ValueKey(_historyGeneration),
    initialAccount: allAccounts ? null : _account,
    onInlineReopen: embedded ? _didReopen : null,
    positions: () => closedPositions,
    canEdit: _canUseStock,
    canOpen: (stock) => _canUseStock(stock) && _canAddStock(),
    holdings: () => stocks,
    held: _positionKeyInUse,
    onChange: (position, rows) async {
      if (!_hasCurrentArchive(position)) {
        throw StateError('Position changed');
      }
      await _commitStockState(
        stocks,
        _operationRecords,
        _dividendRecords,
        closed: [
          for (final p in closedPositions)
            if (p.id != position.id)
              p
            else if (rows != null)
              p.withDividends(rows),
        ],
      );
      return closedPositions.where((p) => p.id == position.id).firstOrNull;
    },
    onOpen: (position, stock, record) async {
      if (!_hasCurrentArchive(position) ||
          positionExists(stocks, stock.symbol, stock.institutionId) ||
          _positionKeyInUse(stock.positionKey) ||
          !_canUseStock(stock) ||
          !_canAddStock()) {
        throw StateError('Position unavailable');
      }
      await _commitStockState(
        [
          ...stocks,
          StockDataManager.recalculateStock(stock, [record]),
        ],
        {
          ..._operationRecords,
          stock.positionKey: [record],
        },
        _dividendRecords,
      );
      if (mounted) setState(() => _filterMarket = null);
    },
  );

  Future<void> _onDeleteStock(StockModel stock) async {
    try {
      await _commitStockState(
        stocks.where((s) => s.positionKey != stock.positionKey).toList(),
        Map.of(_operationRecords)..remove(stock.positionKey),
        Map.of(_dividendRecords)..remove(stock.positionKey),
      );
      if (mounted) {
        CenterToast.saved(context, message: StockConfig.resultDeleteSuccess);
      }
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    }
  }

  void _showRecordsDialog(StockModel stock, BuildContext anchor) {
    if (_demo == null && stock.isCustom && !ProService.instance.isPro) {
      unawaited(showProPage(context, reason: ProReason.customStock));
      return;
    }
    showAnchoredPanel<void>(
      context: anchor,
      withinPane: true,
      constraints: AppActionSheet.anchoredConstraints,
      child: StockRecordsMenu(
        anchored: true,
        stock: stock,
        onSelect: (kind) => _showRecordList(stock, kind),
      ),
    );
  }

  void _showRecordList(StockModel stock, StockRecordKind kind) {
    if (!mounted) return;
    final records = _operationRecords[stock.positionKey] ?? [];
    final divRecords = _dividendRecords[stock.positionKey] ?? [];
    showAppBottomSheet<void>(
      context: context,
      builder: (_) => RecordsDialog(
        stock: stock,
        kind: kind,
        operationRecords: records,
        dividendRecords: divRecords,
        onDeleteDividendRecord: (symbol, index) async {
          if (!_canUseStock(stock)) throw StateError('Position unavailable');
          final records = List<DividendRecord>.of(
            _dividendRecords[symbol] ?? [],
          );
          if (index < 0 || index >= records.length) {
            throw StateError('Dividend unavailable');
          }
          records.removeAt(index);
          final next = {..._dividendRecords, symbol: records};
          final committed = await _saveDividends(next, base: _storageBase);
          if (mounted) {
            _publishCommitted(committed);
            widget.onHeaderChanged?.call();
          }
        },
        onEditDividendRecord: (symbol, index, updated) async {
          if (!_canUseStock(stock)) throw StateError('Position unavailable');
          await _refreshInFlight;
          await _saveAll();
          final list = List<DividendRecord>.of(_dividendRecords[symbol] ?? []);
          if (index < 0 || index >= list.length) {
            throw StateError('Dividend unavailable');
          }
          list[index] = updated;
          final committed = await _saveDividends({
            ..._dividendRecords,
            symbol: list,
          }, base: _storageBase);
          if (!mounted) return;
          _publishCommitted(committed);
          widget.onHeaderChanged?.call();
        },
      ),
    );
  }

  void _showMoreOptions(StockModel stock, BuildContext anchor) {
    if (_demo == null && stock.isCustom && !ProService.instance.isPro) {
      unawaited(showProPage(context, reason: ProReason.customStock));
      return;
    }
    final pending = _pendingCorporate(stock);
    final now = DateTime.now();
    showAnchoredPanel<void>(
      context: anchor,
      withinPane: true,
      constraints: AppActionSheet.anchoredConstraints,
      child: MoreOptionsDialog(
        onResearch: widget.onResearch == null || stock.isCustom
            ? null
            : () => widget.onResearch!(stock),
        onOlderSplit:
            pending != null &&
                IncomeRange.all.includesPast(pending.date, now) &&
                !IncomeRange.initial.includesPast(pending.date, now)
            ? () => _showCorporateAction(stock, pending)
            : null,
        anchored: true,
        stock: stock,
        onDelete: () => _showDeleteDialog(stock),
        onChangeAccount: () => _changeSecuritiesAccount(stock),
        onAdjust: () => _showPositionAdjustment(stock),
      ),
    );
  }

  void _changeSecuritiesAccount(StockModel stock) {
    final initial = StockCalculator.calculateRecordStats(
      _operationRecords[stock.positionKey] ?? [],
    );
    showAppBottomSheet<String>(
      context: context,
      builder: (_) => InstitutionPicker(
        selected: stock.institutionId,
        subtitle: '${stock.symbol} · ${accountName(stock.institutionId)}',
        recent: recentTradingInstitutions(stock.institutionId, stocks),
        onSubmit: (account) async {
          if (positionExists(
            stocks,
            stock.symbol,
            account,
            except: stock.positionKey,
          )) {
            return duplicatePositionMessage(stock.symbol, account);
          }
          try {
            await _savePositionAdjustment(
              stock,
              initial.netCost,
              stock.shares,
              initial.netCost,
              account,
            );
            if (mounted) CenterToast.saved(context);
            return null;
          } on PositionChangedException {
            return L10n.t('positionAdjustmentStale');
          } catch (error) {
            return CenterToast.failureText(error);
          }
        },
      ),
    );
  }

  void _showPositionAdjustment(StockModel stock) {
    final initial = StockCalculator.calculateRecordStats(
      _operationRecords[stock.positionKey] ?? [],
    );
    showAppBottomSheet<void>(
      context: context,
      builder: (_) => PositionAdjustmentSheet(
        stock: stock,
        initialCost: initial.netCost,
        holdings: stocks,
        onSave: (shares, cost, account) => _savePositionAdjustment(
          stock,
          initial.netCost,
          shares,
          cost,
          account,
        ),
      ),
    );
  }

  Future<void> _savePositionAdjustment(
    StockModel original,
    double initialCost,
    double shares,
    double cost,
    String? account,
  ) async {
    if (_positionSaving || !_canUseStock(original)) {
      throw StateError('Position unavailable');
    }
    _positionSaving = true;
    try {
      // 等待正在进行的刷新及保存，防止旧行情回写覆盖新校正。
      await _refreshInFlight;
      await _saveAll();
      if (!mounted) throw StateError('Page disposed');
      final index = stocks.indexWhere(
        (s) => s.positionKey == original.positionKey,
      );
      if (index < 0) throw PositionChangedException();
      final current = stocks[index];
      final records = _operationRecords[current.positionKey] ?? [];
      final stats = StockCalculator.calculateRecordStats(records);
      if (current.shares != original.shares ||
          stats.netCost != initialCost ||
          current.institutionId != original.institutionId ||
          positionExists(
            stocks,
            current.symbol,
            account,
            except: current.positionKey,
          )) {
        throw PositionChangedException();
      }
      final correction = PositionAdjustment(
        beforeInstitution: current.institutionId,
        afterInstitution: account,
        beforeShares: stats.currentShares,
        beforeCost: stats.netCost,
        shares: shares,
        cost: cost,
        referencePrice: current.currentPrice,
      );
      if (!correction.isValid) {
        throw const FormatException('Invalid position adjustment');
      }
      final now = DateTime.now();
      final record = OperationRecord(
        date: now,
        operationTime: now,
        type: 'positionAdjustment',
        description: '',
        action: TradeAction.adjust,
        amount: 0,
        shares: 0,
        adjustment: correction,
      );
      final updatedRecords = [record, ...records];
      final next = List.of(stocks);
      next[index] = current.copyWith(institutionId: account ?? '');
      final committed = await _commit(
        next,
        {..._operationRecords, current.positionKey: updatedRecords},
        null,
        base: _storageBase,
      );
      if (!mounted) return;
      _publishCommitted(committed);
    } finally {
      _positionSaving = false;
    }
  }

  void _showDividendDialog(StockModel stock) {
    if (_demo == null && stock.isCustom && !ProService.instance.isPro) {
      unawaited(showProPage(context, reason: ProReason.customStock));
      return;
    }
    showDividendEntry(stock, null);
  }

  void _showEditDialog(StockModel stock, {required bool isAdd}) {
    if (_demo == null && stock.isCustom && !ProService.instance.isPro) {
      unawaited(showProPage(context, reason: ProReason.customStock));
      return;
    }
    final records = _operationRecords[stock.positionKey] ?? [];
    showAppBottomSheet(
      context: context,
      useRootNavigator: false,
      builder: (_) => EditStockDialog(
        stock: stock,
        onSave: _onEditStock,
        isAdd: isAdd,
        operationRecords: records,
      ),
    );
  }

  Future<void> _showDeleteDialog(StockModel stock) async {
    final confirmed = await confirmStockDeletion(
      context,
      stock: stock,
      hasDividends: _dividendRecords[stock.positionKey]?.isNotEmpty ?? false,
    );
    if (mounted && confirmed) await _onDeleteStock(stock);
  }

  bool _canAddStock() {
    if (!_stocksLoaded) return false;
    if (_demo != null ||
        ProService.instance.access.canAddStock(stocks.length)) {
      return true;
    }
    unawaited(showProPage(context, reason: ProReason.stockLimit));
    return false;
  }

  Future<bool> _resumeAfterUpgrade() async {
    if (_demo != null ||
        ProService.instance.access.canAddStock(stocks.length)) {
      return true;
    }
    return await ensurePro(context, reason: ProReason.stockLimit) && mounted;
  }

  Future<void> showAddStockMenu() async {
    if (!await _resumeAfterUpgrade() || !mounted) return;
    collapseExpandedStock();
    final method = await showAddStockMethodSheet(context);
    if (!mounted || method == null) return;
    switch (method) {
      case AddStockMethod.search:
        showSearchStockDialog();
      case AddStockMethod.custom:
        await _showCustomStockSheet();
    }
  }

  Future<void> _showCustomStockSheet() async {
    if ((_demo == null &&
            !await ensurePro(context, reason: ProReason.customStock)) ||
        !mounted) {
      return;
    }
    await showCustomStockSheet(
      context,
      initialCurrency: selectedCurrency,
      holdings: stocks,
      onSave: _addCustomStock,
    );
  }

  Future<void> _addCustomStock(CustomStockDraft draft) async {
    if ((_demo == null &&
            !await ensurePro(context, reason: ProReason.customStock)) ||
        !mounted ||
        !_canAddStock()) {
      return;
    }
    final id = draft.stockCode.trim().toUpperCase();
    final hasConflict = positionExists(stocks, id, draft.institutionId);
    if (hasConflict) {
      CenterToast.warning(
        context,
        StockConfig.customStockCodeConflict.replaceAll('{code}', id),
      );
      return;
    }
    // 图片与股票在同一文档提交，失败时草稿仍可重试。
    final customLogo = draft.imageBytes == null
        ? null
        : await CustomStockImage.encode(draft.imageBytes!);
    if (!mounted ||
        (_demo == null && !ProService.instance.isPro) ||
        !_canAddStock()) {
      return;
    }

    final stock = StockModel(
      symbol: id,
      companyName: draft.companyName,
      currentPrice: draft.currentPrice,
      shares: draft.shares,
      totalValue: draft.currentPrice * draft.shares,
      profitLossPercent: 0,
      profitLossAmount: 0,
      isPositive: true,
      marketType: MarketUtil.customMarket,
      currency: draft.currency,
      secid: 'CUSTOM.$id',
      isCustom: true,
      customLogo: customLogo,
      customLogoSpecified: true,
    ).openIn(draft.institutionId, separate: _positionKeyInUse(id));
    final savedAt = DateTime.now();
    final record = OperationRecord(
      date: savedAt,
      operationTime: savedAt,
      executedAt: draft.executedAt,
      type: StockConfig.opBuyType,
      description: '${StockConfig.opOpenPosition} $id',
      action: TradeAction.open,
      amount: draft.currentPrice,
      shares: draft.shares,
    );

    await _commitStockState(
      [...stocks, stock],
      {
        ..._operationRecords,
        stock.positionKey: [record],
      },
      Map.of(_dividendRecords),
    );
    if (mounted) {
      CenterToast.saved(context, message: StockConfig.resultAddStockSuccess);
      AppReview.instance.afterSave(context, entries: stocks.length);
    }
  }

  void showSearchStockDialog() {
    if (_demo == null &&
        !ProService.instance.access.canAddStock(stocks.length)) {
      unawaited(
        _resumeAfterUpgrade().then((ok) {
          if (ok && mounted) showSearchStockDialog();
        }),
      );
      return;
    }
    collapseExpandedStock();

    showAppBottomSheet(
      context: context,
      useRootNavigator: false,
      builder: (_) => SearchStockDialog(
        holdings: stocks,
        canAddStock: _canAddStock,
        onStockAdded: (newStock, buyRecord) async {
          if (positionExists(stocks, newStock.symbol, newStock.institutionId)) {
            throw PositionChangedException();
          }
          final position = _positionKeyInUse(newStock.positionKey)
              ? newStock.openIn(newStock.institutionId, separate: true)
              : newStock;
          final recalculated = StockDataManager.recalculateStock(position, [
            buyRecord,
          ]);
          await _commitStockState(
            [...stocks, recalculated],
            {
              ..._operationRecords,
              position.positionKey: [buyRecord],
            },
            Map.of(_dividendRecords),
          );
          if (mounted) {
            CenterToast.saved(
              context,
              message: StockConfig.resultAddStockSuccess,
            );
            AppReview.instance.afterSave(context, entries: stocks.length);
          }
        },
      ),
    );
  }

  // 设置页面显示币种变更回调
  Future<void> _onCurrencyChanged(
    String newCurrency, {
    bool notify = true,
  }) async {
    if (selectedCurrency == newCurrency) return;
    try {
      if (_demo == null) await SettingsService.setDefaultCurrency(newCurrency);
      await widget.onCurrencyChanged?.call(newCurrency);
      if (!mounted) return;
      collapseExpandedStock();
      setState(() => selectedCurrency = newCurrency);
      _markDirty();
      if (notify) CenterToast.saved(context);
    } catch (error) {
      if (!notify) rethrow;
      if (mounted) CenterToast.failure(context, error);
    }
  }

  /// 设置页面排序变更回调
  Future<void> _onSortChanged(String column, {bool notify = true}) async {
    try {
      await SettingsService.setSortColumn(column);
      await SettingsService.setSortAscending(false);
      if (!mounted) return;
      setState(() {
        _sortColumn = column;
        _sortAscending = false;
      });
      _markDirty();
      if (notify) CenterToast.saved(context);
    } catch (error) {
      if (!notify) rethrow;
      if (mounted) CenterToast.failure(context, error);
    }
  }

  Future<void> _onSortDirectionChanged(
    bool ascending, {
    bool notify = true,
  }) async {
    try {
      await SettingsService.setSortAscending(ascending);
      if (!mounted) return;
      setState(() => _sortAscending = ascending);
      _markDirty();
      if (notify) CenterToast.saved(context);
    } catch (error) {
      if (!notify) rethrow;
      if (mounted) CenterToast.failure(context, error);
    }
  }

  /// 同步开关被切换
  Future<void> _onSyncToggled() async {
    if (stocks.isNotEmpty) {
      if (_dataDirty) await _saveAll();
    } else {
      await _syncStockData();
    }
  }

  /// 打开数据备份弹窗
  Future<void> _showBackupDialog() async {
    if (_demo != null) return;
    collapseExpandedStock();
    await BackupDialog.show(context);
  }

  /// 打开全屏设置页面
  void _showSettingsPage() {
    if (_demo != null) return;
    collapseExpandedStock();
    Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (settingsContext) => SettingsPage(
          onGuide: widget.onGuide == null
              ? null
              : () => Navigator.pop(settingsContext, true),
          currentCurrency: selectedCurrency,
          onCurrencyChanged: (currency) =>
              _onCurrencyChanged(currency, notify: false),
          onSortChanged: (column) => _onSortChanged(column, notify: false),
          onSortDirectionChanged: (ascending) =>
              _onSortDirectionChanged(ascending, notify: false),
          onSyncToggled: _onSyncToggled,
          onSettingsChanged: () => StockDataManager.saveSettings(),
        ),
      ),
    ).then((guide) {
      if (guide == true && mounted) widget.onGuide?.call();
      // 从设置页返回后重新加载设置
      if (mounted) {
        _loadSortSettings();
      }
    });
  }

  // 页面组装（仅股票内容，不含外壳和底部标签栏）

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = PortfolioPanes.fits(context, constraints);
        // Portrait iPads can fit two compact columns even below the history breakpoint.
        _canSplitExplore =
            wide ||
            (constraints.maxWidth >= 740 &&
                constraints.maxHeight >= 540 &&
                MediaQuery.textScalerOf(context).scale(14) <= 20);
        final page = _explore;
        final split = page != null && _canSplitExplore;
        return Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: page != null && !split,
              child: _buildStockTab(wide, split: split),
            ),
            if (page != null)
              PositionedDirectional(
                top: 0,
                bottom: 0,
                start: split ? (constraints.maxWidth + 1) / 2 : 0,
                end: 0,
                child: StockExplorePane(
                  navigator: _exploreNavigator,
                  active: widget.active,
                  page: page,
                  onClose: () => setState(() => _explore = null),
                ),
              ),
          ],
        );
      },
    );
  }

  /// 股票标签页内容
  Widget _buildStockTab(bool wide, {required bool split}) {
    if (!_stocksLoaded) {
      return PortfolioPanes(
        history: split ? const SizedBox.shrink() : null,
        onRefresh: _pullToRefresh,
        reading: !_initialLoadFailed,
        showRefreshStatus: _manualRefreshing,
        slivers: [
          SliverEmptyState(
            bottomInset: FloatingBottomBar.contentInset(context),
            child: Center(
              child: _initialLoadFailed
                  ? TextButton(
                      onPressed: _reloadAfterRecovery,
                      child: Text(L10n.t('activityRetry')),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      );
    }

    final sorted = _sortedStocks;
    // 与加密货币页一致，账户和市场只筛选列表，顶部始终汇总全部账户。
    final summary = _assetSummary;
    return GestureDetector(
      behavior: HitTestBehavior.deferToChild,
      onTap: collapseExpandedStock,
      child: PortfolioPanes(
        onRefresh: _pullToRefresh,
        showRefreshStatus: _manualRefreshing,
        history: wide
            ? Offstage(offstage: split, child: _historyPage(embedded: true))
            : split
            ? const SizedBox.shrink()
            : null,
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StockHeaderCard(
                  wide: wide || split,
                  usesExchangeRates: usesExchangeRates,
                  selectedCurrency: selectedCurrency,
                  totalAssets: summary.totalAssets,
                  totalMarketValue: summary.totalMarketValue,
                  totalCost: summary.totalCost,
                  totalProfit: summary.totalProfit,
                  totalRealizedPL: summary.totalRealizedPL,
                  ledger: _storageBase,
                  onClosedHistory: () {
                    if (!mounted) return;
                    if (wide) {
                      setState(() {
                        _account = null;
                        _filterMarket = null;
                        _explore = null;
                        _historyGeneration++;
                      });
                    } else {
                      _showHistory(allAccounts: true);
                    }
                  },
                  holdingProfits: summary.holdingProfits,
                  holdingInvestment: summary.holdingInvestment,
                  totalProfitPercent: summary.totalProfitPercent,
                  todaySeries: _demo != null
                      ? null
                      : _currentSeries ??
                            const (
                              day: '',
                              baseline: null,
                              latest: null,
                              points: <ProfitSnapshot>[],
                            ),
                  onResetToday:
                      _demo == null &&
                          (_currentSeries?.baseline != null &&
                              (_currentSeries?.points.isNotEmpty ?? false))
                      ? () => _correctToday()
                      : null,
                  onRemovePoint: _demo == null
                      ? (point) => _correctToday(point: point)
                      : null,
                  todayProfit: todayProfit,
                  todayProfitNote: _todayNote,
                  todayProfitAvailable:
                      _demo != null ||
                      (_currentSeries?.baseline != null &&
                          _currentSeries?.latest != null),
                  todayProfitPercent: todayProfitPercent,
                  holdingDividends: summary.holdingDividends,
                  totalSellAmount: summary.totalSellAmount,
                ),
                if (_quoteRefreshFailed && _refreshInFlight == null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      16,
                      AppLayout.sectionGap,
                      16,
                      0,
                    ),
                    child: Text(
                      [
                        if (_quoteTimedOut) L10n.t('operationTimeout'),
                        L10n.t('analysisCached'),
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                if (_hint case final hint?)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      16,
                      AppLayout.sectionGap,
                      16,
                      0,
                    ),
                    child: CompanyActionNotice(item: hint),
                  ),
                if (stocks.isNotEmpty)
                  const SizedBox(height: AppLayout.portfolioControlGap),
                StockListHeader(
                  emptyPortfolio: stocks.isEmpty,
                  accountFilter: _hasAccounts
                      ? TradingAccountFilter(
                          value: _account,
                          holdings: stocks,
                          onChanged: _switchAccount,
                        )
                      : null,
                  onHistory: wide ? null : _showHistory,
                  sortColumn: _sortColumn,
                  sortAscending: _sortAscending,
                  onColumnTap: _onColumnTap,
                  filterMarket: _filterMarket,
                  onMarketChanged: (market) => setState(() {
                    _filterMarket = market;
                    _expandedPositionKey = null;
                  }),
                  heldMarkets: _heldMarkets,
                  stockCount: sorted.length,
                ),
              ],
            ),
          ),
          if (sorted.isEmpty)
            SliverEmptyState(
              bottomInset: FloatingBottomBar.contentInset(context),
              child: stocks.isEmpty
                  ? EmptyAddAction(
                      label: L10n.t('addStockMethodTitle'),
                      onAdd: showAddStockMenu,
                      child: EmptyStateWidget(
                        icon: Icons.candlestick_chart_outlined,
                        title: StockConfig.homeEmptyTitle,
                        padding: EdgeInsets.zero,
                      ),
                    )
                  : EmptyStateWidget(
                      icon: Icons.candlestick_chart_outlined,
                      title: StockConfig.homeEmptyTitle,
                    ),
            )
          else ...[
            SliverToBoxAdapter(
              child: Column(
                children: [
                  for (final (index, stock) in sorted.indexed) ...[
                    if (index > 0)
                      const SizedBox(height: AppLayout.listItemGap),
                    StockCard(
                      key: ValueKey(stock.positionKey),
                      showAccount: _account == null,
                      stock: stock,
                      isExpanded: _expandedPositionKey == stock.positionKey,
                      onExpandTap: () => _onStockTap(stock),
                      onAdd: () => _showEditDialog(stock, isAdd: true),
                      onReduce: () => _showEditDialog(stock, isAdd: false),
                      onDividend: () => _showDividendDialog(stock),
                      onRecordTap: (anchor) =>
                          _showRecordsDialog(stock, anchor),
                      onMoreTap: (anchor) => _showMoreOptions(stock, anchor),
                      companyActions: _companyActions(stock),
                      onCorporateActionTap: () {
                        final event = _pendingCorporate(stock);
                        if (event != null) {
                          _showCorporateAction(stock, event);
                        }
                      },
                    ),
                  ],
                ],
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                key: const ValueKey('portfolio-content-inset'),
                height: FloatingBottomBar.contentInset(context),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
