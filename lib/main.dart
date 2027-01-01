import 'services/research_sync.dart';
import 'ai/storage/research_database.dart';
import 'services/market_calendar_service.dart';
import 'ai/research/research_desk.dart';
import 'ai/storage/research_store.dart';
import 'ai/core/research_plan.dart';
import 'models/stock_model.dart';
import 'widgets/explore/explore_unread_badge.dart';
import 'widgets/explore/report_resume.dart';
import 'widgets/common/app_system_bars.dart';
import 'widgets/common/app_glass.dart';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;

import 'services/asset_history.dart';
import 'services/stock_close_backfill.dart';
import 'services/overview_diagnostics.dart';
import 'services/overview_refresh.dart';
import 'services/sample_write_result.dart';
import 'services/icloud_storage.dart';
import 'services/deposit_reminders.dart';
import 'services/first_use.dart';
import 'services/app_review.dart';
import 'services/demo/demo_portfolio.dart';
import 'config/portfolio_region.dart';
import 'widgets/pro/pro_page.dart';
import 'services/demo/demo_sources.dart';
import 'widgets/usage_guide.dart';
import 'widgets/explore/explore_page.dart';
import 'widgets/common/demo_scope.dart';
import 'utils/center_toast.dart';
import 'widgets/common/operation_feedback_anchor.dart';

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:workmanager/workmanager.dart';

import 'config/app_config.dart';
import 'widgets/analysis/analysis_page.dart';
import 'widgets/common/app_colors.dart';
import 'widgets/common/app_theme.dart';
import 'widgets/common/floating_bottom_bar.dart';
import 'l10n/l10n.dart';
import 'l10n/hong_kong_dates.dart';
import 'services/settings_service.dart';
import 'services/dividend_announcement_service.dart';
import 'services/privacy_service.dart';
import 'services/widget_snapshot_service.dart';
import 'services/asset_data_manager.dart';
import 'services/pro_service.dart';
import 'services/platform/platform_services.dart';
import 'services/crypto/crypto_store.dart';
import 'services/exchange_rate_service.dart';
import 'utils/asset_calculator.dart';
import 'widgets/crypto/crypto_page.dart';
import 'utils/logo_cacher.dart';
import 'widgets/stock/stock_portfolio_page.dart';
import 'widgets/asset/assets_page.dart';
import 'widgets/common/section_title.dart';
import 'widgets/common/currency_selector.dart';
import 'widgets/common/app_ui.dart';
import 'widgets/common/privacy_gate.dart';
import 'task/profit_task.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isIOS) await AppGlass.bindTransparency();
  final fresh = await FirstUse.claim();
  await LogoCacher.ensureInit();
  await MarketCalendarService.shared.restore();
  final info = await PackageInfo.fromPlatform();
  AppConfig.appVersion = info.version;

  L10n.deviceLocale = WidgetsBinding.instance.platformDispatcher.locale;
  final preferredLanguage = await SettingsService.getPreferredLanguage();
  L10n.applyLanguage(preferredLanguage);
  AppTheme.apply(await SettingsService.getThemeMode());
  AppColors.applyMarketColorPreference(
    await SettingsService.getRedUpGreenDown(deviceLocale: L10n.deviceLocale),
  );
  await PrivacyService.instance.initialize();
  await ResearchSync.finishImport();
  await ResearchDesk.shared.install();
  if (Platform.isIOS) {
    ResearchDatabase.onWrite = IcloudStorage.scheduleResearchSync;
    IcloudStorage.scheduleResearchSync();
  }

  await Workmanager().initialize(callbackDispatcher);
  await Workmanager().registerPeriodicTask(
    'profit-snapshot',
    'profitSnapshot',
    frequency: Duration(minutes: Platform.isAndroid ? 15 : 10),
    constraints: Constraints(
      networkType: NetworkType.connected,
      requiresBatteryNotLow: false,
      requiresCharging: false,
      requiresDeviceIdle: false,
      requiresStorageNotLow: false,
    ),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );

  if (Platform.isIOS || Platform.isAndroid) {
    await Workmanager().registerPeriodicTask(
      stockCloseHistoryTask,
      stockCloseHistoryTask,
      frequency: const Duration(hours: 1),
      initialDelay: const Duration(hours: 1),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  }

  unawaited(ProService.instance.initialize());
  runApp(MyApp(firstUse: fresh));
}

class MyApp extends StatefulWidget {
  final DividendAnnouncementService? dividendService;
  final bool firstUse;
  const MyApp({super.key, this.dividendService, this.firstUse = false});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    setState(() {});
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (locales == null || locales.isEmpty) return;
    if (L10n.deviceLocale == locales.first) return;
    L10n.deviceLocale = locales.first;
    if (L10n.followSystem || L10n.currentLang == L10n.langZhHant) {
      L10n.applyLanguage(
        L10n.followSystem ? L10n.langSystem : L10n.currentLang,
      );
    }
    // In system mode the region can change without changing the UI language.
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppColors.marketColorNotifier,
      builder: (context, redUpGreenDown, _) {
        return ValueListenableBuilder<String>(
          valueListenable: AppTheme.notifier,
          builder: (context, themeMode, _) {
            final effectiveBrightness = switch (AppTheme.mode) {
              ThemeMode.light => Brightness.light,
              ThemeMode.dark => Brightness.dark,
              ThemeMode.system =>
                WidgetsBinding.instance.platformDispatcher.platformBrightness,
            };
            AppColors.applyBrightness(effectiveBrightness);
            return ValueListenableBuilder<String>(
              valueListenable: L10n.notifier,
              builder: (context, lang, _) => MaterialApp(
                title: AppConfig.appName,
                debugShowCheckedModeBanner: false,
                locale: L10n.currentLocale,
                localizationsDelegates: const [
                  HongKongDates(),
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                supportedLocales: L10n.supportedLocales,
                theme: AppTheme.data(Brightness.light),
                darkTheme: AppTheme.data(Brightness.dark),
                themeMode: AppTheme.mode,
                builder: (context, child) => AppSystemBars(
                  child: PrivacyGate(
                    onFirstReady: () {
                      if (DemoScope.read(context) != null) return;
                      unawaited(AppReview.instance.start());
                      unawaited(DepositReminders.instance.start());
                    },
                    child: Listener(
                      onPointerDown: (_) => AppReview.instance.cancel(),
                      child: PlatformServices.isInternal
                          ? Banner(
                              message: L10n.t('internalPro'),
                              location: BannerLocation.topEnd,
                              child: child ?? const SizedBox.shrink(),
                            )
                          : child ?? const SizedBox.shrink(),
                    ),
                  ),
                ),
                home: _AppShell(
                  dividendService: widget.dividendService,
                  firstUse: widget.firstUse,
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _AppShell extends StatefulWidget {
  final DividendAnnouncementService? dividendService;
  final bool firstUse;
  final String? demoCurrency;
  final ProReason? preview;
  const _AppShell({
    this.dividendService,
    this.firstUse = false,
    this.demoCurrency,
    this.preview,
  });

  @override
  State<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<_AppShell> with WidgetsBindingObserver {
  static const _widgetNavigation = MethodChannel(
    'org.bitlap.assets/widget-navigation',
  );
  static const _researchIndex = 0;
  static const _analysisIndex = 1;
  static const _stockIndex = 2;
  int _currentIndex = _stockIndex;
  int _tabTransition = 0;
  bool _isTabAnimating = false;
  final GlobalKey<StockPortfolioPageState> _stockKey = GlobalKey();
  final GlobalKey<AssetsPageState> _assetKey = GlobalKey();
  final GlobalKey<CryptoPageState> _cryptoKey = GlobalKey();
  final GlobalKey<AnalysisPageState> _analysisKey = GlobalKey();
  late final _demo = DemoScope.read(context);
  late final CryptoStore _crypto = _demo?.crypto ?? CryptoStore.instance;
  bool get _showCrypto => _demo != null || ProService.instance.isPro;
  final _researchKey = GlobalKey<ExplorePageState>();
  bool _visitedResearch = false;
  bool _creatingStock = false;
  bool _walletCrypto = false;
  bool _walletSelected = false;

  Future<void> _restoreWallet() async {
    final crypto = await SettingsService.walletShowsCrypto();
    if (mounted && !_walletSelected && crypto) {
      setState(() => _walletCrypto = true);
    }
  }

  Future<void> _selectWallet(bool crypto) async {
    _walletSelected = true;
    setState(() => _walletCrypto = crypto);
    if (_demo != null) return;
    try {
      await SettingsService.setWalletShowsCrypto(crypto);
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    }
  }

  Future<void> _openWallet(bool crypto) async {
    unawaited(_selectWallet(crypto));
    if (_currentIndex != 3) await _onTabChanged(3);
  }

  String? _holdingName(ResearchStock s) => _stockKey.currentState?.stocks
      .where(
        (h) =>
            !h.isCustom &&
            h.shares > 0 &&
            (h.secid == s.id || (h.secid.isEmpty && h.symbol == s.code)),
      )
      .firstOrNull
      ?.companyName;

  Future<void> _researchStock(StockModel stock) async {
    if (_creatingStock || _currentIndex != _stockIndex) return;
    _creatingStock = true;
    try {
      if (_demo == null &&
          !await ensurePro(
            context,
            reason: ProReason.explore,
            isActive: () => mounted && _currentIndex == _stockIndex,
          )) {
        return;
      }
      if (!mounted || _currentIndex != _stockIndex) return;
      await _onTabChanged(_researchIndex);
      final transition = _tabTransition;
      bool active() =>
          mounted &&
          _currentIndex == _researchIndex &&
          transition == _tabTransition;
      await WidgetsBinding.instance.endOfFrame;
      if (!active()) return;
      final opened = await _researchKey.currentState?.openStock(
        ResearchStock(
          stock.secid,
          stock.symbol,
          stock.originalCompanyName,
          stock.englishName ?? '',
        ),
        stock.companyName,
        active,
      );
      if (active() && opened == false) await _onTabChanged(_stockIndex);
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    } finally {
      _creatingStock = false;
    }
  }

  late final _demoResearchTab = ExplorePage.preview(
    key: _researchKey,
    home: true,
    holdingName: _holdingName,
  );

  Widget _researchTab(BuildContext context) {
    if (!_visitedResearch && _currentIndex != _researchIndex) {
      return const SizedBox.shrink();
    }
    if (_demo == null && !ProService.instance.isPro) {
      return const ProGate.explore();
    }
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(
          bottom: FloatingBottomBar.contentInset(context),
        ),
      ),
      child: _demo != null
          ? _demoResearchTab
          : ExplorePage(
              key: _researchKey,
              home: true,
              creatingStock: _creatingStock,
              active: _currentIndex == _researchIndex,
              onReady: () {
                if (mounted) setState(() {});
              },
              store: const SqliteResearchStore(),
              holdingName: _holdingName,
            ),
    );
  }

  bool _startingRates = true;
  bool _stockRefreshPending = true;
  Future<bool>? _cryptoRefresh;
  int _automaticSamplesInFlight = 0;

  ValuationStatus get _valuationStatus {
    if (_demo == null) {
      final pro = ProService.instance;
      if (pro.loading) return ValuationStatus.checkingAccess;
      if (!pro.portfolioAccessKnown) return ValuationStatus.accessFailed;
    }
    if (_showCrypto && (!_crypto.initialized || _crypto.incomplete)) {
      return _crypto.errors.values.any((error) => error.code == 'timeout')
          ? ValuationStatus.cryptoTimeout
          : ValuationStatus.cryptoIncomplete;
    }
    final stock = _stockKey.currentState;
    if (stock == null || !stock.isLoaded) return ValuationStatus.unavailable;
    if (stock.quoteTimedOut) return ValuationStatus.stockTimeout;
    if (stock.quoteRefreshFailed) return ValuationStatus.stockIncomplete;
    return ValuationStatus.ready;
  }

  bool get _dashboardLoading =>
      _startingRates ||
      _stockKey.currentState?.portfolioReady == null ||
      (_demo == null && ProService.instance.loading) ||
      (_showCrypto && (_cryptoRefresh != null || _crypto.syncing));

  bool _widgetDestination = false;
  bool _guided = false;
  late final _dividendService =
      widget.dividendService ??
      (_demo == null
          ? DividendAnnouncementService()
          : DemoDividends(_demo.market));
  late final _demoActions = DemoActions(_demo!.market);
  Timer? _cryptoTimer;
  Timer? _closeBackfillTimer;
  final _closeBackfill = StockCloseBackfill();

  void _scheduleCloseBackfill([Duration delay = Duration.zero]) {
    if (_demo != null ||
        !(Platform.isIOS || Platform.isAndroid) ||
        !mounted ||
        !_foreground ||
        _closeBackfillTimer?.isActive == true) {
      return;
    }
    _closeBackfillTimer = Timer(delay, () async {
      if (!mounted || !_foreground) return;
      var done = false;
      try {
        done = await _closeBackfill.check();
        if (done && mounted) setState(() => _portfolioHistoryRevision++);
      } catch (error) {
        debugPrint('[CloseBackfill] ${error.runtimeType}');
      }
      if (!done && mounted && _foreground) {
        _scheduleCloseBackfill(const Duration(seconds: 30));
      }
    });
  }

  Timer? _widgetSnapshotTimer;
  int _widgetSnapshotGeneration = 0;
  bool _foreground = true;
  bool _lastProScope = false;
  final PageController _pageController = PageController(
    initialPage: _stockIndex,
  );
  double _previousPage = _stockIndex.toDouble();

  // 从股票或投研拖回分析时，在分析首帧露出前定位总览。
  void _prepareAnalysisOnSwipe() {
    final page = _pageController.page;
    if (page == null) return;
    final enteringAnalysis =
        (_currentIndex == _stockIndex &&
            _previousPage >= _stockIndex &&
            page < _stockIndex) ||
        (_currentIndex == _researchIndex &&
            _previousPage <= _researchIndex &&
            page > _researchIndex);
    _previousPage = page;
    if (enteringAnalysis && !_isTabAnimating) {
      _analysisKey.currentState?.showOverview();
    }
  }

  String _selectedCurrency = AppConfig.defaultCurrency;
  double _stockTotalValue = 0;
  DateTime? _analysisUpdatedAt;

  @override
  void initState() {
    super.initState();
    _pageController.addListener(_prepareAnalysisOnSwipe);
    _crypto.addListener(_refreshHeader);
    ExchangeRateService().addListener(_refreshHeader);
    unawaited(
      ExchangeRateService().fetchRates().whenComplete(() {
        if (mounted) setState(() => _startingRates = false);
      }),
    );
    if (_demo != null) {
      _walletCrypto = widget.preview == ProReason.crypto;
      _selectedCurrency = widget.demoCurrency ?? AppConfig.defaultCurrency;
      unawaited(_refreshCrypto());
      // Mount the stock page once so the overview receives the demo snapshot.
      if (widget.demoCurrency != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _tabTransition != 0) return;
          if (widget.preview == ProReason.forecast) {
            _analysisKey.currentState?.showForecastPreview();
          }
          unawaited(
            _onTabChanged(
              widget.preview == ProReason.crypto
                  ? 3
                  : widget.preview == ProReason.explore
                  ? _researchIndex
                  : _analysisIndex,
            ),
          );
        });
      }
      return;
    }
    unawaited(_restoreWallet());
    _loadDefaultCurrency();
    unawaited(MarketCalendarService.shared.refresh());
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      unawaited(ResearchDesk.shared.catchUp());
    }
    _lastProScope = _showCrypto;
    WidgetsBinding.instance.addObserver(this);
    ProService.instance.addListener(_onProChanged);
    PrivacyService.instance.hideAmounts.addListener(_scheduleWidgetSnapshot);
    PrivacyService.instance.biometricLock.addListener(_scheduleWidgetSnapshot);
    L10n.notifier.addListener(_scheduleWidgetSnapshot);
    _widgetNavigation.setMethodCallHandler((call) async {
      if (call.method == 'openDestination') {
        _reportResume.overrideDestination();
        await _consumeWidgetDestination();
      }
    });
    IcloudStorage.dataRevision.addListener(_incomeChanged);
    IcloudStorage.assetRevision.addListener(_onAssetRevision);
    L10n.notifier.addListener(DepositReminders.instance.refresh);
    unawaited(_startNavigation());
    _scheduleCloseBackfill(const Duration(seconds: 2));
    unawaited(_refreshCrypto());
    _cryptoTimer = Timer.periodic(
      const Duration(seconds: AppConfig.refreshIntervalSec),
      (_) {
        _refreshCryptoIfDue();
        if (_foreground) {
          unawaited(ResearchDesk.shared.catchUp(reschedule: false));
        }
      },
    );
  }

  void _incomeChanged() {
    DepositReminders.instance.refresh();
    if (mounted && _currentIndex == _analysisIndex) {
      _analysisKey.currentState?.reloadTerms();
    }
  }

  bool _assetSamplePending = false;

  void _onAssetRevision() {
    _incomeChanged();
    _assetSamplePending = true;
    _sampleChangedAssets();
  }

  void _sampleChangedAssets() {
    if (!_assetSamplePending || !_foreground || _automaticSamplesInFlight > 0) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _assetSamplePending &&
          _foreground &&
          _automaticSamplesInFlight == 0) {
        _assetSamplePending = false;
        unawaited(_sampleOverviewFromCurrentInputs());
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _finishAutomaticSample() {
    if (!mounted) return;
    setState(() => _automaticSamplesInFlight--);
    _sampleChangedAssets();
  }

  Future<void> _startNavigation() async {
    await _consumeWidgetDestination();
    if (!mounted) return;
    if (!widget.firstUse ||
        _widgetDestination ||
        !await FirstUse.isEmptyAfterSync()) {
      return;
    }
    if (!mounted ||
        _tabTransition != 0 ||
        _currentIndex != _stockIndex ||
        _widgetDestination ||
        PrivacyService.instance.biometricLock.value ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    await _guide(first: true);
  }

  Future<void> _guide({bool first = false}) async {
    final currency = first
        ? await SettingsService.getDefaultCurrency() ?? PortfolioRegion.currency
        : _selectedCurrency;
    if (!mounted) return;
    final choice = await showUsageGuide(context, currency, first: first);
    if (!mounted || choice == null) return;
    if (choice.action == GuideAction.explore) {
      final start = await showResearchPreview(context);
      if (mounted && start) await _openExplore();
      return;
    }
    if (choice.action == GuideAction.demo) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => _DemoRoute(currency: choice.currency),
        ),
      );
      if (mounted) CenterToast.success(context, L10n.t('demoCleared'));
      return;
    }
    if (choice.currency != _selectedCurrency) {
      try {
        await _changeCurrency(choice.currency, notify: false);
      } catch (error) {
        if (mounted) CenterToast.failure(context, error);
        return;
      }
    }
    if (!mounted) return;
    if (choice.action == GuideAction.cash) {
      await _openCash();
    } else {
      _guided = true;
      if (_currentIndex != _stockIndex) await _onTabChanged(_stockIndex);
      if (mounted) _stockKey.currentState?.showAddStockMenu();
    }
  }

  Future<void> _openCash() async {
    await _openWallet(false);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted && _currentIndex == 3) {
      await _assetKey.currentState?.showAddCash();
    }
  }

  void _onProChanged() {
    _refreshHeader();
    final current = ProService.instance.isPro;
    if (_lastProScope == current) return;
    _lastProScope = current;
    unawaited(_sampleOverviewFromCurrentInputs(refreshCrypto: current));
  }

  void _refreshCryptoIfDue() {
    if (_foreground && _showCrypto && _crypto.isRefreshDue) {
      unawaited(_sampleOverviewFromCurrentInputs(refreshCrypto: true));
    }
  }

  Future<bool> _refreshCrypto({bool force = false}) {
    if (_demo == null && !ProService.instance.isPro) {
      return Future.value(true);
    }
    if (_cryptoRefresh case final inFlight?) return inFlight;
    if (_demo == null && !force && !_crypto.isRefreshDue) {
      return Future.value(true);
    }
    final future =
        () async {
          final complete = await _crypto.refresh(force: force || _demo != null);
          if (_demo == null &&
              _crypto.connections.isNotEmpty &&
              _selectedCurrency != 'USD') {
            await ExchangeRateService().fetchRates();
          }
          return complete;
        }().whenComplete(() {
          _cryptoRefresh = null;
          _refreshHeader();
        });
    if (mounted) {
      setState(() {
        _cryptoRefresh = future;
      });
    }
    return future;
  }

  final _reportResume = ReportResume();

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (locales != null && locales.isNotEmpty) _scheduleWidgetSnapshot();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (Platform.isIOS && _demo == null) {
      _reportResume.transition(state, () {
        if (!mounted || !_foreground) return;
        final target = ResearchDesk.shared.continuedDestination;
        if (target != null) {
          unawaited(_openExplore(alert: target, returning: true));
        }
      });
    }
    AppReview.instance.cancel();
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      if (_demo == null) {
        IcloudStorage.scheduleResearchSync();
        unawaited(MarketCalendarService.shared.refresh());
        unawaited(ResearchDesk.shared.catchUp());
      }
      setState(() => _portfolioHistoryRevision++);
      _incomeChanged();
      unawaited(ProService.instance.refresh());
      _refreshCryptoIfDue();
      _sampleChangedAssets();
      _scheduleCloseBackfill();
    } else {
      _closeBackfillTimer?.cancel();
    }
  }

  Future<void> _loadDefaultCurrency() async {
    final saved = await SettingsService.getDefaultCurrency();
    if (saved != null && mounted) {
      setState(() => _selectedCurrency = saved);
      _scheduleWidgetSnapshot();
    }
  }

  void _scheduleWidgetSnapshot() {
    if (_demo != null || !mounted) return;
    final generation = ++_widgetSnapshotGeneration;
    _widgetSnapshotTimer?.cancel();
    _widgetSnapshotTimer = Timer(const Duration(milliseconds: 350), () {
      unawaited(_publishWidgetSnapshot(generation));
    });
  }

  Future<void> _openExplore({
    ResearchAlert? alert,
    bool returning = false,
  }) async {
    if (alert == null && !returning) {
      await _onTabChanged(_researchIndex);
      return;
    }
    await _onTabChanged(_stockIndex);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted && _currentIndex == _stockIndex) {
      if (returning) {
        if (!_foreground || !_reportResume.canOpen) return;
        alert = ResearchDesk.shared.continuedDestination;
        if (alert == null) return;
      }
      await _stockKey.currentState?.openExplore(alert: alert);
    }
  }

  Future<void> _consumeWidgetDestination() async {
    try {
      final destination = await _widgetNavigation.invokeMethod<String>(
        'consumePendingDestination',
      );
      if (destination == 'assets') _openAssetsFromWidget();
      final alert = parseResearchAlert(destination ?? '');
      if (destination == 'explore' || alert != null) {
        _widgetDestination = true;
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted || _demo != null) return;
          // Push above any open editor so Back preserves the draft.
          await _openExplore(alert: alert);
        });
        WidgetsBinding.instance.scheduleFrame();
      }
      if (destination != null && destination.startsWith('income:')) {
        _widgetDestination = true;
        final targets = destination.substring(7).split(',').toSet();
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted || targets.isEmpty) return;
          // Leave an existing form on the navigator so a draft survives.
          await _onTabChanged(_analysisIndex);
          await WidgetsBinding.instance.endOfFrame;
          if (mounted) await _analysisKey.currentState?.openMaturities(targets);
        });
        WidgetsBinding.instance.scheduleFrame();
      }
    } on MissingPluginException {
      // 非 iOS 平台不处理原生小组件的页面跳转。
    }
  }

  void _openAssetsFromWidget() {
    _widgetDestination = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openWallet(false);
    });
  }

  int _portfolioHistoryRevision = 0;
  DateTime? _lastAutomaticPortfolioAttempt;

  void _recordOverviewAfterStockRefresh() {
    final now = DateTime.now();
    final last = _lastAutomaticPortfolioAttempt;
    final hasListedHoldings =
        _stockKey.currentState?.stocks.any(
          (stock) => stock.shares > 0 && !stock.isCustom,
        ) ??
        false;
    if (!hasListedHoldings &&
        last != null &&
        DateUtils.isSameDay(last, now) &&
        now.difference(last) <
            const Duration(minutes: AppConfig.quoteCacheTTLMin)) {
      return;
    }
    _lastAutomaticPortfolioAttempt = now;
    setState(() => _automaticSamplesInFlight++);
    unawaited(
      _recordOverview()
          .then<void>((result) {
            if (!result.accepted && _lastAutomaticPortfolioAttempt == now) {
              _lastAutomaticPortfolioAttempt = null;
            }
            debugPrint('[AssetHistory] stocks refresh: ${result.name}');
          })
          .whenComplete(_finishAutomaticSample),
    );
  }

  Future<bool> _refreshOverview() => _refreshAndSampleOverview(
    forceStocks: true,
    forceCrypto: true,
    reuseStocks: false,
  );

  Future<bool> _refreshAndSampleOverview({
    required bool forceStocks,
    required bool forceCrypto,
    required bool reuseStocks,
  }) async {
    if (!mounted || !_foreground) return false;
    final stock = _stockKey.currentState;
    final failure = await refreshOverviewInputs(
      refreshStocks: () async =>
          stock != null &&
          await stock.refreshForOverview(
            force: forceStocks,
            reuseFresh: reuseStocks,
          ),
      resolveAccess: () async {
        if (_demo != null) return true;
        final pro = ProService.instance;
        if (pro.loading || !pro.portfolioAccessKnown) await pro.refresh();
        return mounted && _foreground && pro.portfolioAccessKnown;
      },
      includeCrypto: () => _showCrypto,
      refreshCrypto: () => _refreshCrypto(force: forceCrypto),
    );
    if (failure != null ||
        !mounted ||
        !_foreground ||
        stock != _stockKey.currentState) {
      if (_demo == null) {
        unawaited(
          OverviewDiagnostics.record(failure?.name ?? 'revisionChanged'),
        );
      }
      return false;
    }
    if (_demo != null) return true;
    return (await _recordOverview(cryptoReady: true)).accepted;
  }

  Future<void>? _automaticOverview;

  Future<void> _refreshCryptoAndOverview() =>
      _sampleOverviewFromCurrentInputs(refreshCrypto: true, forceCrypto: true);

  Future<void> _sampleOverviewFromCurrentInputs({
    bool refreshCrypto = false,
    bool forceCrypto = false,
  }) {
    if (_demo != null) {
      return _refreshCrypto().then<void>((_) {});
    }
    if (_automaticOverview case final running?) return running;
    if (!mounted || !_foreground) return Future.value();
    setState(() => _automaticSamplesInFlight++);
    final future =
        () async {
          try {
            await _refreshAndSampleOverview(
              forceStocks: !refreshCrypto || forceCrypto,
              forceCrypto: forceCrypto,
              reuseStocks: true,
            );
          } catch (error) {
            unawaited(OverviewDiagnostics.record('failed'));
            debugPrint(
              '[AssetHistory] portfolio refresh: failed (${error.runtimeType})',
            );
          }
        }().whenComplete(() {
          _automaticOverview = null;
          _finishAutomaticSample();
        });
    return _automaticOverview = future;
  }

  Future<SampleWriteResult> _recordOverview({bool cryptoReady = false}) async {
    try {
      return await _writeOverview(cryptoReady: cryptoReady);
    } catch (error) {
      unawaited(OverviewDiagnostics.record("failed"));
      return IcloudStorage.classifySampleFailure(error);
    }
  }

  Future<SampleWriteResult> _writeOverview({required bool cryptoReady}) async {
    SampleWriteResult skip(String reason) {
      unawaited(OverviewDiagnostics.record(reason));
      return SampleWriteResult.skippedIncomplete;
    }

    final stock = _stockKey.currentState;
    if (stock == null || !mounted || !_foreground) {
      return skip('notActive');
    }
    final positions = stock.stocks;
    final startedAt = DateTime.now();
    final quoteStartedAt = stock.lastFreshValuationStartedAt;
    final stockSource = stock.lastFreshStockSource;
    if (quoteStartedAt == null || stockSource == null) {
      return skip('quotesUnavailable');
    }
    final dataRevision = IcloudStorage.dataRevision.value;
    final requestedScope = _showCrypto;
    final pro = ProService.instance;
    // 复用启动中的权益查询，避免先按免费版采样，或错过本轮有效行情。
    if (pro.loading) await pro.refresh();
    if (!mounted || !_foreground || !pro.portfolioAccessKnown) {
      return skip('accessFailed');
    }
    final includeCrypto = _showCrypto;
    if (cryptoReady && requestedScope != includeCrypto) {
      return skip('revisionChanged');
    }
    if (!cryptoReady && !await _refreshCrypto()) {
      return skip('cryptoUnavailable');
    }
    final cryptoCoverage = includeCrypto ? _crypto.valuationCoverage : null;
    final cryptoUsd = includeCrypto ? _crypto.totalUsd.toDouble() : 0.0;

    final assetRevision = IcloudStorage.assetRevision.value;
    final (assets, categories) = await AssetDataManager.loadCategoryState();
    final fx = ExchangeRateService();
    if (!fx.canSample &&
        (assets.any(
              (asset) => ExchangeRateService.requiresExchangeRate(
                asset.currency,
                'USD',
              ),
            ) ||
            ExchangeRateService.requiresExchangeRate(
              _selectedCurrency,
              'USD',
            ))) {
      await fx.fetchRates();
    }
    final now = DateTime.now();
    final observation = PortfolioDay.current(
      assets,
      categories,
      positions,
      cryptoUsd,
      cryptoIncluded: includeCrypto,
      cryptoCoverage: cryptoCoverage,
      cryptoConfigured: includeCrypto ? _crypto.connections.isNotEmpty : null,
      now: now,
    );
    final assetSource = IcloudStorage.assetSnapshotFor(assets);
    if (observation == null || assetSource == null) {
      return skip('ledgerUnavailable');
    }
    final needsRates = observation.amounts.keys.any(
      (key) => ExchangeRateService.requiresExchangeRate(key.currency, 'USD'),
    );
    bool isCurrent() =>
        mounted &&
        _foreground &&
        identical(stock.stocks, positions) &&
        stock.lastFreshValuationStartedAt == quoteStartedAt &&
        identical(stock.lastFreshStockSource, stockSource) &&
        _showCrypto == includeCrypto &&
        _valuationStatus == ValuationStatus.ready &&
        (!includeCrypto ||
            (_crypto.initialized &&
                !_crypto.syncing &&
                !_crypto.incomplete &&
                cryptoUsd == _crypto.totalUsd.toDouble() &&
                cryptoCoverage == _crypto.valuationCoverage)) &&
        (!needsRates ||
            (fx.canSample &&
                observation.fetched == fx.lastUpdatedAt?.toUtc() &&
                observation.source == fx.sourceUpdatedAt?.toUtc())) &&
        isCurrentPortfolioSample(quoteStartedAt, DateTime.now()) &&
        IcloudStorage.assetRevision.value == assetRevision &&
        IcloudStorage.dataRevision.value == dataRevision;
    if (!isCurrent()) {
      return skip(
        needsRates && !fx.canSample
            ? 'ratesUnavailable'
            : _valuationStatus != ValuationStatus.ready
            ? _valuationStatus.name
            : 'revisionChanged',
      );
    }
    final result = await IcloudStorage.recordPortfolioSample(
      observation,
      startedAt,
      assetSource: assetSource,
      quoteStartedAt: quoteStartedAt,
      stockSource: stockSource,
      isCurrent: isCurrent,
    );
    if (!result.accepted) {
      unawaited(
        OverviewDiagnostics.record(
          result == SampleWriteResult.failed ? 'failed' : 'cloudOrRevision',
        ),
      );
    }
    if (mounted && result.accepted) setState(() => _portfolioHistoryRevision++);
    return result;
  }

  Future<void> _publishWidgetSnapshot(int generation) async {
    final stock = _stockKey.currentState;
    if (stock == null || !stock.isLoaded || stock.lastRefreshedAt == null) {
      return;
    }
    try {
      final (assets, categories) = await AssetDataManager.loadCategoryState();
      if (!mounted || generation != _widgetSnapshotGeneration) return;
      final other = AssetCalculator.calculateTotalAssets(
        assets,
        0,
        _selectedCurrency,
      );
      final stocks = stock.totalAssets;
      await WidgetSnapshotService.publishPortfolio(
        stocks: stocks,
        other: other,
        currency: _selectedCurrency,
        dividends: [
          ...stock.dividendRecords.values.expand((items) => items),
          ...stock.closedPositions.expand((position) => position.dividends),
        ],
        stockUpdatedAt: stock.lastRefreshedAt!,
        cryptoStore: _crypto,
        pro: ProService.instance,
      );
    } catch (error) {
      // 本地或 iCloud 读取失败时，不得发布会误导用户的零资产总额。
      debugPrint('[WidgetSnapshot] Could not publish: $error');
    }
  }

  void _syncStockTotalValue() {
    final v = _stockKey.currentState?.totalAssets;
    if (v != null) _stockTotalValue = v;
  }

  void _refreshHeader() {
    _syncStockTotalValue();
    _scheduleWidgetSnapshot();
    if (mounted) setState(() {});
  }

  Future<void> _changeCurrency(String currency, {bool notify = true}) async {
    try {
      if (_demo == null) await SettingsService.setDefaultCurrency(currency);
      if (!mounted) return;
      final stock = _stockKey.currentState;
      if (stock != null) {
        stock.setState(() => stock.selectedCurrency = currency);
      }
      setState(() {
        _selectedCurrency = currency;
        _syncStockTotalValue();
      });
      _scheduleWidgetSnapshot();
      if (notify && _demo == null) CenterToast.saved(context);
    } catch (error) {
      if (!notify) rethrow;
      if (mounted) CenterToast.failure(context, error);
    }
  }

  BottomAddAction get _addAction => switch (_currentIndex) {
    _researchIndex => BottomAddAction.agent,
    _analysisIndex when _stockKey.currentState?.stocks.isNotEmpty == true =>
      BottomAddAction.dividend,
    _analysisIndex || _stockIndex => BottomAddAction.stock,
    _ => _walletCrypto ? BottomAddAction.exchange : BottomAddAction.asset,
  };

  Future<void> _quickAdd(BottomAddAction action) async {
    if (action == BottomAddAction.dividend &&
        _stockKey.currentState?.stocks.isNotEmpty != true) {
      return;
    }
    if (_demo != null && action.pro) {
      CenterToast.info(
        context,
        L10n.t(action == BottomAddAction.agent ? "guideDemo" : "demoCrypto"),
      );
      return;
    }
    if (action.pro) {
      final origin = _currentIndex;
      final revision = _tabTransition;
      bool active() =>
          mounted && _currentIndex == origin && _tabTransition == revision;
      if (!await ensurePro(
            context,
            isActive: active,
            reason: action == BottomAddAction.agent
                ? ProReason.explore
                : ProReason.crypto,
          ) ||
          !mounted ||
          !active()) {
        return;
      }
    }
    final target = switch (action) {
      BottomAddAction.agent => _researchIndex,
      BottomAddAction.stock => _stockIndex,
      BottomAddAction.dividend => _analysisIndex,
      BottomAddAction.exchange || BottomAddAction.asset => 3,
    };
    // PageView 按需挂载。快捷操作先定位到对应页面，复用原有权限和表单。
    if (target == 3 && _walletCrypto != (action == BottomAddAction.exchange)) {
      unawaited(_selectWallet(action == BottomAddAction.exchange));
    }
    final transition = _tabTransition + (target == _currentIndex ? 0 : 1);
    if (target != _currentIndex) await _onTabChanged(target);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted ||
        _currentIndex != target ||
        transition != _tabTransition ||
        ModalRoute.isCurrentOf(context) == false ||
        _addAction != action) {
      return;
    }
    _runAdd(action);
  }

  void _runAdd(BottomAddAction action) {
    switch (action) {
      case BottomAddAction.dividend:
        _analysisKey.currentState?.showAddDividendPicker();
      case BottomAddAction.stock:
        _stockKey.currentState?.showAddStockMenu();
      case BottomAddAction.agent:
        if (_demo != null) {
          CenterToast.success(context, L10n.t('guideDemo'));
          return;
        }
        if (!ProService.instance.isPro) {
          unawaited(showProPage(context, reason: ProReason.explore));
          return;
        }
        unawaited(_researchKey.currentState?.addAgent());
      case BottomAddAction.exchange:
        _cryptoKey.currentState?.addConnection();
      case BottomAddAction.asset:
        _assetKey.currentState?.showAddAssetPicker();
    }
  }

  Future<void> _onTabChanged(int index) async {
    AppReview.instance.cancel();
    final transition = ++_tabTransition;
    _syncStockTotalValue();
    setState(() {
      if (index == _researchIndex) _visitedResearch = true;
      _currentIndex = index;
      _isTabAnimating = true;
    });
    try {
      if (MediaQuery.disableAnimationsOf(context)) {
        _pageController.jumpToPage(index);
      } else {
        await _pageController.animateToPage(
          index,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
      }
    } finally {
      // 跨页动画会经过中间页，导航保持点击目标；快速连点只结算最后一次。
      if (mounted && transition == _tabTransition) {
        setState(() {
          _isTabAnimating = false;
          _currentIndex = _pageController.page?.round() ?? index;
        });
      }
    }
  }

  @override
  void dispose() {
    if (widget.dividendService == null) _dividendService.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _cryptoTimer?.cancel();
    _closeBackfillTimer?.cancel();
    _widgetSnapshotTimer?.cancel();
    _crypto.removeListener(_refreshHeader);
    ExchangeRateService().removeListener(_refreshHeader);
    if (_demo == null) {
      ProService.instance.removeListener(_onProChanged);
      PrivacyService.instance.hideAmounts.removeListener(
        _scheduleWidgetSnapshot,
      );
      PrivacyService.instance.biometricLock.removeListener(
        _scheduleWidgetSnapshot,
      );
      L10n.notifier.removeListener(_scheduleWidgetSnapshot);
      IcloudStorage.dataRevision.removeListener(_incomeChanged);
      IcloudStorage.assetRevision.removeListener(_onAssetRevision);
      L10n.notifier.removeListener(DepositReminders.instance.refresh);
      DepositReminders.instance.stop();
      _reportResume.overrideDestination();
      _widgetNavigation.setMethodCallHandler(null);
    }
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PortfolioPreview(
      open: (reason) {
        if (_demo != null) return;
        Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) =>
                _DemoRoute(currency: _selectedCurrency, preview: reason),
          ),
        );
      },
      child: ValueListenableBuilder<String>(
        valueListenable: AppTheme.notifier,
        builder: (context, themeMode, _) {
          return ValueListenableBuilder<String>(
            valueListenable: L10n.notifier,
            builder: (context, lang, _) => Scaffold(
              resizeToAvoidBottomInset: false,
              backgroundColor: AppColors.surface,
              body: SafeArea(
                // 悬浮导航自行处理底部手势留白，避免整页安全区将导航额外托高。
                bottom: false,
                child: Column(
                  children: [
                    AnimatedBuilder(
                      animation: Listenable.merge([
                        _pageController,
                        if (_currentIndex == _researchIndex)
                          _researchKey.currentState?.updates,
                      ]),
                      builder: (context, _) => AnimatedHomeHeader(
                        page:
                            (_pageController.hasClients
                                ? (_pageController.page ??
                                      _currentIndex.toDouble())
                                : _currentIndex.toDouble()) -
                            1,
                        onExitDemo: widget.demoCurrency == null
                            ? null
                            : () => Navigator.of(
                                context,
                                rootNavigator: true,
                              ).pop(),
                        analysisTitle: L10n.t('analysisTitle'),
                        onSelectCurrency: (ctx) => CurrencySelector.show(
                          context: ctx,
                          selectedCurrency: _selectedCurrency,
                          onOpen: _currentIndex == _stockIndex
                              ? _stockKey.currentState?.collapseExpandedStock
                              : null,
                          onCurrencyChanged: _changeCurrency,
                        ),
                        analysisUpdatedAt: _analysisUpdatedAt,
                        stockTitle: StockConfig.tabStock,
                        stockUpdatedAt: _stockKey.currentState?.lastRefreshedAt,
                        researchActions: _researchKey.currentState?.homeActions,
                        researchUpdatedAt:
                            _researchKey.currentState?.lastUpdatedAt,
                        showCrypto: _walletCrypto,
                        onSwitchWallet: () => _selectWallet(!_walletCrypto),
                        cryptoTitle: L10n.t('cryptoTitle'),
                        cryptoUpdatedAt: _crypto.oldestUpdate,
                        assetTitle: StockConfig.tabAsset,
                        assetUpdatedAt: ExchangeRateService().lastUpdatedAt,
                        onBackup: () =>
                            _stockKey.currentState?.showBackupDialog(),
                        onSettings: () =>
                            _stockKey.currentState?.showSettingsPage(),
                        onPrivacy: () async {
                          final service = PrivacyService.instance;
                          try {
                            await service.setHideAmounts(
                              !service.hideAmounts.value,
                            );
                            if (context.mounted) CenterToast.saved(context);
                          } catch (error) {
                            if (context.mounted) {
                              CenterToast.failure(
                                context,
                                error,
                                message: L10n.t('privacySaveFailed'),
                              );
                            }
                          }
                        },
                      ),
                    ),
                    SizedBox(
                      height: _currentIndex == _researchIndex
                          ? 0
                          : AppLayout.listItemGap,
                    ),
                    Expanded(
                      child: Stack(
                        children: [
                          PageView(
                            key: const ValueKey('app-pages'),
                            controller: _pageController,
                            onPageChanged: (i) {
                              _syncStockTotalValue();
                              if (!_isTabAnimating) {
                                setState(() {
                                  if (i == _researchIndex) {
                                    _visitedResearch = true;
                                  }
                                  _currentIndex = i;
                                });
                              }
                            },
                            children: [
                              _researchTab(context),
                              // Keep the intermediate page quiet when moving between Stocks and Research.
                              TickerMode(
                                enabled: _currentIndex == _analysisIndex,
                                child: AnalysisPage(
                                  key: _analysisKey,
                                  onAddStock: () => _stockKey.currentState
                                      ?.showAddStockMenu(),
                                  stockValuationIssue: () =>
                                      _stockKey.currentState?.valuationIssue,
                                  dashboard: (
                                    load:
                                        _demo?.loadCategoryState ??
                                        AssetDataManager.loadCategoryState,
                                    stockValue: _stockTotalValue,
                                    cryptoUsd: _showCrypto
                                        ? _crypto.totalUsd.toDouble()
                                        : 0.0,
                                    includeCrypto: _showCrypto,
                                    status: _valuationStatus,
                                    loading: _dashboardLoading,
                                    sampling:
                                        _demo == null &&
                                        (_automaticSamplesInFlight > 0 ||
                                            (_stockRefreshPending &&
                                                _stockKey
                                                        .currentState
                                                        ?.portfolioReady !=
                                                    false)),
                                    demo: _demo != null,
                                    historyRevision: _portfolioHistoryRevision,
                                    loadHistory: () =>
                                        IcloudStorage.portfolioDaysForDisplay(
                                          _showCrypto ||
                                              !ProService
                                                  .instance
                                                  .portfolioAccessKnown,
                                        ),
                                    refresh: _refreshOverview,
                                  ),
                                  currencyInHeader: true,
                                  stockLedger:
                                      _stockKey.currentState?.stockLedger,
                                  loadAnnualCloses:
                                      _demo?.loadDailyProfitHistory ??
                                      IcloudStorage.loadDailyProfitHistory,
                                  stockRecordsReady:
                                      _stockKey.currentState?.portfolioReady,
                                  loadTerms:
                                      _demo?.loadDepositTerms ??
                                      IcloudStorage.loadDepositTerms,
                                  onCrypto: () => _openWallet(true),
                                  onDeposit: (id) async {
                                    await _openWallet(false);
                                    await WidgetsBinding.instance.endOfFrame;
                                    if (mounted && _currentIndex == 3) {
                                      await _assetKey.currentState?.revealAsset(
                                        id,
                                      );
                                    }
                                  },
                                  service: _dividendService,
                                  onRefreshRecords: () =>
                                      _stockKey.currentState?.refreshData() ??
                                      Future<void>.value(),
                                  onDataUpdated: (time) {
                                    if (mounted) {
                                      setState(() => _analysisUpdatedAt = time);
                                    }
                                  },
                                  closed:
                                      _stockKey.currentState?.closedPositions ??
                                      const [],
                                  stocks: _stockKey.currentState?.stocks ?? [],
                                  operations:
                                      _stockKey
                                          .currentState
                                          ?.operationRecords ??
                                      {},
                                  dividends:
                                      _stockKey.currentState?.dividendRecords ??
                                      {},
                                  currency: _selectedCurrency,
                                  active: _currentIndex == _analysisIndex,
                                  onCurrencyChanged: _changeCurrency,
                                  onRegister: (stock, initial) => _stockKey
                                      .currentState
                                      ?.showDividendEntry(stock, initial),
                                ),
                              ),
                              StockPortfolioPage(
                                active: _currentIndex == _stockIndex,
                                key: _stockKey,
                                onResearch: _researchStock,
                                corporateActionService: _demo == null
                                    ? null
                                    : _demoActions,
                                onGuide: _demo != null ? null : () => _guide(),
                                onFirstTrade: (closed) {
                                  if (!_guided) return;
                                  _stockKey.currentState?.showGuideHint(
                                    closed: closed,
                                    onTap: closed
                                        ? _openCash
                                        : () async {
                                            await _onTabChanged(_analysisIndex);
                                            if (mounted &&
                                                _currentIndex ==
                                                    _analysisIndex) {
                                              _analysisKey.currentState
                                                  ?.showCalendar();
                                            }
                                          },
                                  );
                                  if (closed) _guided = false;
                                },
                                dividendService: _dividendService,
                                selectedCurrency: _selectedCurrency,
                                onHeaderChanged: _refreshHeader,
                                onFreshValuation: _demo == null
                                    ? _recordOverviewAfterStockRefresh
                                    : null,
                                onRefreshingChanged: (refreshing) {
                                  if (mounted) {
                                    setState(
                                      () => _stockRefreshPending = refreshing,
                                    );
                                  }
                                },
                                onCurrencyChanged: (currency) =>
                                    _changeCurrency(currency, notify: false),
                              ),
                              IndexedStack(
                                index: _walletCrypto ? 1 : 0,
                                children: [
                                  AssetsPage(
                                    key: _assetKey,
                                    stockCount:
                                        _stockKey.currentState?.stocks.length ??
                                        0,
                                    onRefreshValuation: () =>
                                        _sampleOverviewFromCurrentInputs(),
                                    currency: _selectedCurrency,
                                    onHeaderChanged: _refreshHeader,
                                  ),
                                  CryptoPage(
                                    key: _cryptoKey,
                                    onRefresh: _refreshCryptoAndOverview,
                                    store: _crypto,
                                    currency: _selectedCurrency,
                                  ),
                                ],
                              ),
                            ],
                          ),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: OperationFeedbackAnchor(
                              child: _buildBottomTabBar(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildBottomTabBar() => FloatingBottomBar(
    action: _addAction,
    researchBadge: _demo != null
        ? null
        : ListenableBuilder(
            listenable: ResearchDesk.shared,
            builder: (_, _) {
              final count = ProService.instance.isPro
                  ? ResearchDesk.shared.unreadSourceCount
                  : 0;
              return count > 0
                  ? ExploreUnreadBadge(count)
                  : const SizedBox.shrink();
            },
          ),
    selectedIndex: _currentIndex,
    labels: [
      L10n.stockResearchLabel,
      L10n.t('analysisTitle'),
      StockConfig.tabStock,
      StockConfig.tabAsset,
      AppConfig.btnAdd,
    ],
    onSelected: (index) {
      // 仅重置底部导航入口，提醒和操作引导仍能直达收益日历。
      if (index == _analysisIndex) _analysisKey.currentState?.showOverview();
      unawaited(_onTabChanged(index));
    },
    hasHoldings: _stockKey.currentState?.stocks.isNotEmpty == true,
    pro: _demo != null || ProService.instance.isPro,
    onAdd: () => _runAdd(_addAction),
    onQuickAdd: _quickAdd,
  );
}

/// A separate navigator keeps every demo form, detail page and overlay scoped
/// to the same in-memory portfolio, even while the app is backgrounded.
class _DemoRoute extends StatefulWidget {
  final String currency;
  final ProReason? preview;
  const _DemoRoute({required this.currency, this.preview});
  @override
  State<_DemoRoute> createState() => _DemoRouteState();
}

class _DemoRouteState extends State<_DemoRoute> {
  final portfolio = DemoPortfolio(DateTime.now());
  final _key = GlobalKey<NavigatorState>();
  @override
  void dispose() {
    portfolio.crypto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DemoScope(
    portfolio: portfolio,
    child: NavigatorPopHandler(
      onPopWithResult: (result) => _key.currentState?.maybePop(),
      child: Navigator(
        key: _key,
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) =>
              _AppShell(demoCurrency: widget.currency, preview: widget.preview),
        ),
      ),
    ),
  );
}
