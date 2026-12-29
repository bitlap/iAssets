import '../services/market_calendar_service.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:workmanager/workmanager.dart';

import '../ai/research/research_desk.dart';
import '../config/app_config.dart';
import '../l10n/l10n.dart';
import '../models/stock_model.dart';
import '../models/stock_search_models.dart';
import '../services/asset_data_manager.dart';
import '../services/asset_history.dart';
import '../services/corporate_action_service.dart';
import '../services/crypto/crypto_store.dart';
import '../services/pro_service.dart';
import '../services/sample_write_result.dart';
import '../services/serde/stock_snapshot.dart';
import '../services/settings_service.dart';
import '../services/stock_data_manager.dart';
import '../services/stock_close_backfill.dart';
import '../services/overview_diagnostics.dart';
import '../services/icloud_storage.dart';
import '../services/stock_quote_service.dart';
import '../services/exchange_rate_service.dart';
import '../utils/stock_calculator.dart';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      if (task == exploreRefreshTask) {
        if (Platform.isAndroid) {
          L10n.deviceLocale = PlatformDispatcher.instance.locale;
          L10n.applyLanguage(await SettingsService.getPreferredLanguage());
          await ResearchDesk.shared.catchUp(background: true);
        }
        return true;
      }
      await MarketCalendarService.shared.restore();
      if (task == stockCloseHistoryTask) {
        // Sync or provider failures wait for the next scheduled attempt.
        await StockCloseBackfill().check(hourly: true);
        return true;
      }
      final result = await runBackgroundSampling(
        (first) => updateBackgroundProfit(
          writeStock: !(first?.stocks.accepted ?? false),
          writeOverview: !(first?.overview.accepted ?? false),
          loadOverviewCrypto: Platform.isIOS || Platform.isAndroid
              ? _loadOverviewCrypto
              : null,
        ),
      );
      debugPrint(
        '[WorkManager] stocks=${result.stocks.name}/${result.stockSkip?.name}, '
        'overview=${result.overview.name}/${result.overviewSkip?.name}',
      );
      return result.stocks != SampleWriteResult.failed &&
          result.overview != SampleWriteResult.failed;
    } catch (error) {
      debugPrint('[WorkManager] sampling failed: ${error.runtimeType}');
      return false;
    }
  });
}

/// Retry only a transient skip, once within the current background budget.
Future<BackgroundSamples> runBackgroundSampling(
  Future<BackgroundSamples> Function(BackgroundSamples?) sample, {
  Duration retryDelay = const Duration(seconds: 2),
  Duration retryBudget = const Duration(seconds: 8),
  DateTime Function()? clock,
}) async {
  final now = clock ?? DateTime.now;
  final startedAt = now();
  final elapsed = Stopwatch()..start();
  final first = await sample(null);
  if (!(first.stockSkip?.retryable ?? false) &&
      !(first.overviewSkip?.retryable ?? false)) {
    return first;
  }
  if (elapsed.elapsed + retryDelay >= retryBudget) return first;
  await Future<void>.delayed(retryDelay);
  final retryAt = now();
  if (elapsed.elapsed >= retryBudget ||
      !isCurrentPortfolioSample(startedAt, retryAt)) {
    return first;
  }
  final second = await sample(first);
  return (
    stocks: first.stocks.accepted ? first.stocks : second.stocks,
    overview: first.overview.accepted ? first.overview : second.overview,
    stockSkip: first.stocks.accepted ? null : second.stockSkip,
    overviewSkip: first.overview.accepted ? null : second.overviewSkip,
  );
}

/// 前后台共用行情币种换算和持仓校正口径；校正差额不得成为后台收益。
typedef BackgroundSamples = ({
  SampleWriteResult stocks,
  SampleWriteResult overview,
  SamplingSkip? stockSkip,
  SamplingSkip? overviewSkip,
});

enum SamplingSkip {
  cloudOrRevision,
  missingPositions,
  noHoldings,
  companyActionReview,
  companyActionUnavailable,
  quotesUnavailable,
  ratesUnavailable,
  cryptoUnavailable,
  cryptoAccess;

  bool get retryable =>
      this == companyActionUnavailable ||
      this == quotesUnavailable ||
      this == ratesUnavailable ||
      this == cryptoUnavailable;
}

typedef _SampleResult = ({SampleWriteResult outcome, SamplingSkip? skip});
_SampleResult _outcome(SampleWriteResult result) => (
  outcome: result,
  skip: result == SampleWriteResult.skippedIncomplete
      ? SamplingSkip.cloudOrRevision
      : null,
);
_SampleResult _skip(SamplingSkip reason) =>
    (outcome: SampleWriteResult.skippedIncomplete, skip: reason);

class _CryptoSampleUnavailable implements Exception {
  final SamplingSkip reason;
  const _CryptoSampleUnavailable(this.reason);
}

Future<BackgroundSamples> updateBackgroundProfit({
  StockQuoteService? quoteService,
  CorporateActionService? corporateActionService,
  Future<OverviewCryptoSample?> Function()? loadOverviewCrypto,
  bool writeStock = true,
  bool writeOverview = true,
  DateTime Function()? clock,
}) async {
  final readClock = clock ?? DateTime.now;
  final startedAt = readClock();
  // 先读取本机同步开关，再初始化后台引擎的存储。
  final cryptoRefresh = _readCryptoForOverview(
    writeOverview ? loadOverviewCrypto : null,
  );
  final StockSnapshot data;
  try {
    await SettingsService.getSyncSettings();
    data = await IcloudStorage.loadStockSnapshot();
  } catch (error) {
    final status = IcloudStorage.classifySampleFailure(error);
    await cryptoRefresh;
    final skip = _outcome(status).skip;
    if (writeOverview) {
      await OverviewDiagnostics.record(
        skip?.name ?? 'failed',
        background: true,
      );
    }
    return (
      stocks: status,
      overview: status,
      stockSkip: skip,
      overviewSkip: skip,
    );
  }
  final (stockResult, cryptoResult) = await (
    _refreshStockProfit(
      data,
      startedAt,
      quoteService,
      corporateActionService,
      allowEmpty: loadOverviewCrypto != null,
      write: writeStock,
      clock: readClock,
    ).catchError(
      (Object error) => (
        null as List<StockModel>?,
        _outcome(IcloudStorage.classifySampleFailure(error)),
      ),
    ),
    cryptoRefresh,
  ).wait;
  final (stocks, stockOutcome) = stockResult;
  final (crypto, cryptoOutcome) = cryptoResult;
  _SampleResult overall;
  if (!writeOverview) {
    overall = _outcome(SampleWriteResult.deduplicated);
  } else if (stocks == null || crypto == null) {
    overall = cryptoOutcome.outcome == SampleWriteResult.failed
        ? cryptoOutcome
        : (stocks == null ? stockOutcome : cryptoOutcome);
  } else {
    try {
      overall = await _writeOverview(
        data,
        stocks,
        crypto,
        startedAt,
        readClock,
      );
    } catch (error) {
      overall = _outcome(IcloudStorage.classifySampleFailure(error));
    }
  }
  if (writeOverview && !overall.outcome.accepted) {
    await OverviewDiagnostics.record(
      overall.skip?.name ?? overall.outcome.name,
      background: true,
    );
  }
  return (
    stocks: stockOutcome.outcome,
    stockSkip: stockOutcome.skip,
    overview: overall.outcome,
    overviewSkip: overall.skip,
  );
}

Future<(OverviewCryptoSample?, _SampleResult)> _readCryptoForOverview(
  Future<OverviewCryptoSample?> Function()? load,
) async {
  try {
    return (
      await load?.call(),
      _skip(
        load == null
            ? SamplingSkip.cryptoAccess
            : SamplingSkip.cryptoUnavailable,
      ),
    );
  } on _CryptoSampleUnavailable catch (error) {
    return (null, _skip(error.reason));
  } catch (error) {
    return (null, _outcome(IcloudStorage.classifySampleFailure(error)));
  }
}

Future<_SampleResult> _writeOverview(
  StockSnapshot data,
  List<StockModel> stocks,
  OverviewCryptoSample crypto,
  DateTime startedAt,
  DateTime Function() clock,
) async {
  final (assets, categories, _) = await AssetDataManager.loadCategoryState();
  final observation = PortfolioDay.current(
    assets,
    categories,
    stocks,
    crypto.usd,
    cryptoIncluded: crypto.included,
    cryptoCoverage: crypto.coverage,
    cryptoConfigured: crypto.included && crypto.coverage != null
        ? crypto.coverage != CryptoStore.emptyValuationCoverage
        : null,
  );
  final assetSource = IcloudStorage.assetSnapshotFor(assets);
  if (observation == null || assetSource == null) {
    return _skip(SamplingSkip.cloudOrRevision);
  }
  final fx = ExchangeRateService();
  final needsRates = observation.amounts.keys.any(
    (key) => ExchangeRateService.requiresExchangeRate(key.currency, 'USD'),
  );
  bool ratesCurrent() =>
      !needsRates ||
      (fx.canSample &&
          observation.fetched == fx.lastUpdatedAt?.toUtc() &&
          observation.source == fx.sourceUpdatedAt?.toUtc());
  if (!ratesCurrent()) return _skip(SamplingSkip.ratesUnavailable);
  return _outcome(
    await IcloudStorage.recordPortfolioSample(
      observation,
      startedAt,
      stockSource: data,
      assetSource: assetSource,
      isCurrent: () =>
          ratesCurrent() &&
          !StockDataManager.marketOpenedSince(stocks, startedAt, clock()),
    ),
  );
}

typedef OverviewCryptoSample = ({double usd, bool included, String? coverage});

Future<OverviewCryptoSample?> _loadOverviewCrypto() async {
  final pro = ProService.instance;
  await pro.refresh();
  if (!pro.portfolioAccessKnown) {
    throw const _CryptoSampleUnavailable(SamplingSkip.cryptoAccess);
  }
  if (!pro.isPro) return (usd: 0.0, included: false, coverage: null);
  final crypto = CryptoStore.instance;
  if (!await crypto.refresh(force: true) ||
      !crypto.initialized ||
      crypto.incomplete) {
    final errors = crypto.errors.values;
    final retryable =
        crypto.storageError == null &&
        errors.isNotEmpty &&
        errors.every(
          (error) => const {
            'network',
            'networkConnection',
            'timeout',
          }.contains(error.code),
        );
    throw _CryptoSampleUnavailable(
      retryable ? SamplingSkip.cryptoUnavailable : SamplingSkip.cryptoAccess,
    );
  }
  return pro.isPro
      ? (
          usd: crypto.totalUsd.toDouble(),
          included: true,
          coverage: crypto.valuationCoverage,
        )
      : null;
}

Future<(List<StockModel>?, _SampleResult)> _refreshStockProfit(
  StockSnapshot data,
  DateTime startedAt,
  StockQuoteService? quoteService,
  CorporateActionService? corporateActionService, {
  required bool allowEmpty,
  required bool write,
  required DateTime Function() clock,
}) async {
  final records = data.operations;
  final stocks = data.stocks;
  if (!StockDataManager.hasCompletePositionHistory(stocks, records)) {
    return (null, _skip(SamplingSkip.missingPositions));
  }
  final hasHoldings = stocks.any((s) => s.shares > 0);
  final finalClose = data.hasConfirmedFinalClose(startedAt);
  if (!hasHoldings && !finalClose && !allowEmpty) {
    return (null, _skip(SamplingSkip.noHoldings));
  }
  final actions = corporateActionService ?? CorporateActionService();
  try {
    final (actionStatus, _, quotes) = await (
      actions.performanceStatus(stocks, records),
      ExchangeRateService().fetchRates(),
      StockDataManager.fetchQuotes(
        quoteService ?? StockQuoteService(),
        stocks,
        force: true,
        forSampling: true,
      ),
    ).wait;
    if (actionStatus != CorporatePerformanceStatus.ready) {
      return (
        null,
        _skip(
          actionStatus == CorporatePerformanceStatus.needsReview
              ? SamplingSkip.companyActionReview
              : SamplingSkip.companyActionUnavailable,
        ),
      );
    }
    if (StockDataManager.marketOpenedSince(stocks, startedAt, clock()) ||
        !StockDataManager.canSample(
          stocks,
          quotes,
          allowEmpty: true,
          now: clock(),
        )) {
      final missingRates =
          !ExchangeRateService().canSample &&
          stocks.any(
            (stock) =>
                stock.shares > 0 &&
                (ExchangeRateService.requiresExchangeRate(
                      stock.currency,
                      AppConfig.defaultCurrency,
                    ) ||
                    (quotes[stock.secid] != null &&
                        ExchangeRateService.requiresExchangeRate(
                          stock.currency,
                          quotes[stock.secid]!.currency,
                        ))),
          );
      return (
        null,
        _skip(
          missingRates
              ? SamplingSkip.ratesUnavailable
              : SamplingSkip.quotesUnavailable,
        ),
      );
    }
    final refreshed = StockDataManager.applyQuotes(stocks, quotes, records);
    final outcome = !write
        ? _outcome(SampleWriteResult.deduplicated)
        : !hasHoldings && !finalClose
        ? _skip(SamplingSkip.noHoldings)
        : _outcome(
            await _recordStockProfit(
              data,
              refreshed,
              quotes,
              quoteService,
              startedAt,
              finalClose: finalClose,
              clock: clock,
            ),
          );
    return (refreshed, outcome);
  } finally {
    if (corporateActionService == null) actions.dispose();
  }
}

Future<SampleWriteResult> _recordStockProfit(
  StockSnapshot data,
  List<StockModel> stocks,
  Map<String, StockQuote?> quotes,
  StockQuoteService? quoteService,
  DateTime startedAt, {
  required bool finalClose,
  required DateTime Function() clock,
}) async {
  final records = data.operations;
  const currency = AppConfig.defaultCurrency;
  final summary = StockCalculator.calculateAssetSummary(
    stocks,
    records,
    data.dividends,
    currency,
  );
  return IcloudStorage.recordProfitIfNeeded(
    summary.totalProfit -
        StockCalculator.performanceAdjustment(stocks, records, currency),
    currency,
    stockSource: data,
    sessionQuotes: quotes,
    quoteService: quoteService,
    valuationStocks: stocks,
    holdingProfit: summary.totalProfit,
    holdingDividends: summary.holdingDividends.total,
    startedAt: startedAt,
    finalClose: finalClose,
    localDay: true,
    isCurrent: () =>
        !StockDataManager.marketOpenedSince(stocks, startedAt, clock()) &&
        StockDataManager.canSample(
          data.stocks,
          quotes,
          allowEmpty: true,
          now: clock(),
        ),
    clock: clock,
  );
}
