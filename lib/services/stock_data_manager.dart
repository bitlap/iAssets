import '../../config/app_config.dart';
import '../../models/stock_model.dart';
import '../../models/stock_search_models.dart';
import '../../models/calculator_models.dart';
import '../../services/stock_quote_service.dart';
import 'stock_name_service.dart';
import 'sample_write_result.dart';
import '../../services/exchange_rate_service.dart';
import '../../services/icloud_storage.dart';
import '../../utils/stock_calculator.dart';
import '../../utils/exchange_session.dart';
import '../../utils/market_util.dart';

enum QuoteBatch { fresh, cached, incomplete }

class StockDataManager {
  /// 根据操作记录重算单只股票的股数、总金额、盈亏
  static StockModel recalculateStock(
    StockModel stock,
    List<OperationRecord>? records,
  ) {
    if (records == null || records.isEmpty) {
      return stock.copyWith(
        shares: 0,
        totalValue: 0,
        profitLossAmount: 0,
        profitLossPercent: 0,
        isPositive: true,
      );
    }
    return StockCalculator.recalculateFromRecords(stock, records);
  }

  /// 将行情数据应用到股票列表，返回更新后的列表（非可变）
  static List<StockModel> applyQuotes(
    List<StockModel> stocks,
    Map<String, StockQuote?> quotes,
    Map<String, List<OperationRecord>> operationRecords,
  ) {
    final result = List<StockModel>.from(stocks);
    for (final (index, stock) in stocks.indexed) {
      final secid = stock.secid;
      final quote = quotes[secid];
      if (quote != null &&
          quote.currentPrice.isFinite &&
          quote.currentPrice > 0) {
        // 新持仓使用原报价币种；旧持仓保留已记录的成本和派息币种。
        final rate = ExchangeRateService().cachedConversionRate(
          quote.currency,
          stock.currency,
        );
        if (rate == null) continue;

        result[index] = stock.copyWith(
          currentPrice: quote.currentPrice * rate,
          changePercent: quote.changePercent,
        );
        result[index] = recalculateStock(
          result[index],
          operationRecords[stock.positionKey],
        );
      }
    }
    return result;
  }

  /// 构建行情查询参数列表
  static List<StockSearchResult> buildSearchResults(List<StockModel> stocks) {
    final seen = <String>{};
    return stocks
        .where((stock) => !stock.isCustom && seen.add(stock.secid))
        .map(
          (stock) => StockSearchResult(
            code: stock.symbol,
            name: stock.originalCompanyName,
            englishName: stock.englishName,
            market:
                ExchangeSession.zoneForMarket(stock.marketType) == null &&
                    MarketUtil.hasUSSecurityId(stock.secid)
                ? MarketUtil.searchMarketUS
                : stock.marketType,
            secid: stock.secid,
          ),
        )
        .toList();
  }

  /// 拉取汇率并更新缓存
  static Future<void> fetchExchangeRates(ExchangeRateService service) async {
    await service.fetchRates();
  }

  /// 拉取行情
  static Future<Map<String, StockQuote?>> fetchQuotes(
    StockQuoteService quoteService,
    List<StockModel> stocks, {
    bool force = false,
    bool forSampling = false,
    void Function(String secid)? onTimeout,
    void Function(String secid)? onRecovered,
  }) async {
    final searchResults = buildSearchResults(stocks);
    final requested = DateTime.now();
    final result = await quoteService.getStockQuotesBatch(
      searchResults,
      force: force,
      forSampling: forSampling,
      onTimeout: onTimeout,
    );
    if (!forSampling || !force) return result;
    final listed = stocks.where((s) => !s.isCustom && s.shares > 0);
    if (listed.every((s) => result[s.secid] != null)) return result;
    // A failed refresh must not advance history using only cached quotes.
    final now = DateTime.now();
    if (!listed.any(
      (s) =>
          result[s.secid]?.canSampleAt(now) == true &&
          (quoteService.requestedAt(s.secid)?.isBefore(requested) == false),
    )) {
      return result;
    }
    final filled = Map.of(result);
    for (final stock in listed) {
      final id = stock.secid;
      if (filled[id] != null) continue;
      final cached = quoteService.getCachedQuote(id);
      final at = quoteService.requestedAt(id);
      if (cached == null ||
          at == null ||
          !reusableQuote(stock, cached, at, now)) {
        continue;
      }
      filled[id] = cached;
      onRecovered?.call(id);
    }
    return filled;
  }

  static bool reusableQuote(
    StockModel stock,
    StockQuote quote,
    DateTime requested,
    DateTime now,
  ) {
    final zone = ExchangeSession.exchangeZone(stock);
    final time = quote.marketTime;
    if (zone == null ||
        !quote.fromProvider ||
        time == null ||
        !quote.currentPrice.isFinite ||
        quote.currentPrice <= 0 ||
        !quote.hasPreviousClose ||
        quote.code != stock.symbol ||
        quote.currency != stock.currency ||
        requested.isAfter(now) ||
        now.difference(requested) >=
            const Duration(minutes: AppConfig.quoteCacheTTLMin) ||
        !quote.canSampleAt(now)) {
      return false;
    }
    final session = StockSession.at(zone, now);
    if (requested.isBefore(session.open) ||
        time.isBefore(session.open) ||
        time.isAfter(session.close) ||
        time.isAfter(now)) {
      return false;
    }
    if (!now.isBefore(session.close)) {
      return time.isAtSameMomentAs(session.close);
    }
    return now.difference(time) <
        const Duration(minutes: AppConfig.quoteCacheTTLMin);
  }

  static bool hasCompletePositionHistory(
    Iterable<StockModel> stocks,
    Map<String, List<OperationRecord>> records,
  ) => stocks.every(
    (stock) =>
        stock.shares <= 0 || (records[stock.positionKey]?.isNotEmpty ?? false),
  );

  // Recheck after asynchronous work, including the final storage transaction.
  static bool marketOpenedSince(
    List<StockModel> stocks,
    DateTime started,
    DateTime now,
  ) => stocks
      .where((s) => s.shares > 0 && !s.isCustom)
      .map(ExchangeSession.exchangeZone)
      .whereType<String>()
      .toSet()
      .any(
        (zone) =>
            StockSession.at(zone, now).open.isAfter(started) ||
            StockSession.at(zone, now, official: true).open.isAfter(started),
      );

  // 只有全部持仓均可估值时才允许采样。
  static bool canSample(
    List<StockModel> stocks,
    Map<String, StockQuote?> quotes, {
    bool allowEmpty = false,
    DateTime? now,
  }) {
    if (!allowEmpty && !stocks.any((s) => s.shares > 0)) return false;
    final sampleTime = now ?? DateTime.now();
    for (final stock in stocks) {
      if (stock.hasTradeConflict ||
          !stock.shares.isFinite ||
          stock.shares < 0) {
        return false;
      }
      if (stock.shares == 0) continue;
      final fx = ExchangeRateService();
      if (ExchangeRateService.requiresExchangeRate(
            stock.currency,
            AppConfig.defaultCurrency,
          ) &&
          (!fx.canSample ||
              fx.cachedConversionRate(
                    stock.currency,
                    AppConfig.defaultCurrency,
                  ) ==
                  null)) {
        return false;
      }
      if (stock.isCustom) {
        if (!stock.currentPrice.isFinite || stock.currentPrice <= 0) {
          return false;
        }
        continue;
      }
      final quote = quotes[stock.secid];
      if (quote == null ||
          !quote.canSampleAt(sampleTime) ||
          !quote.currentPrice.isFinite ||
          quote.currentPrice <= 0 ||
          (ExchangeRateService.requiresExchangeRate(
                quote.currency,
                stock.currency,
              ) &&
              !fx.canSample) ||
          fx.cachedConversionRate(quote.currency, stock.currency) == null) {
        return false;
      }
    }
    return true;
  }

  /// 拉取行情 → 应用 → 存盘，返回更新后的股票列表
  static Future<List<StockModel>> fetchQuotesAndSave(
    StockQuoteService quoteService,
    List<StockModel> stocks,
    Map<String, List<OperationRecord>> operationRecords,
    Map<String, List<DividendRecord>> dividendRecords, {
    StockNameService? nameService,
    Future<void>? rates,
    bool forceQuotes = false,
    void Function(String secid)? onTimeout,
    void Function(QuoteBatch)? onBatch,
    void Function(
      Set<String> missing,
      Set<String> previous,
      Set<String> reused,
    )?
    onQuoteStatus,
    void Function(Map<String, StockQuote?>)? onFreshQuotes,
    bool Function()? isCurrent,
  }) async {
    if (stocks.isEmpty) {
      onBatch?.call(QuoteBatch.fresh);
      return stocks;
    }
    if (onBatch != null &&
        !hasCompletePositionHistory(stocks, operationRecords)) {
      onBatch(QuoteBatch.incomplete);
      return stocks;
    }
    // 名称与行情并行查询；英文名不作为行情更新时间，也不改写成本或记录。
    final names = nameService ?? StockNameService.instance;
    final namesFuture = names
        .fillMissing(stocks)
        .catchError((Object _, StackTrace _) => stocks);
    final requestedAfter = DateTime.now();
    final recovered = <String>{};
    var quotes = await fetchQuotes(
      quoteService,
      stocks,
      force: forceQuotes,
      forSampling: onBatch != null,
      onRecovered: recovered.add,
      onTimeout: onTimeout,
    );
    final fresh = onBatch == null
        ? null
        : {
            for (final entry in quotes.entries)
              if (quoteService.requestedAt(entry.key) case final requestedAt?)
                if ((!requestedAt.isBefore(requestedAfter) ||
                        recovered.contains(entry.key)) &&
                    identical(
                      entry.value,
                      quoteService.getCachedQuote(entry.key),
                    ))
                  entry.key: entry.value,
          };
    final named = await namesFuture.timeout(
      StockNameService.maxWaitAfterQuotes,
      onTimeout: () => names.applyCachedNames(stocks),
    );

    // USD-only sampling does not require a rate provider response.
    if (rates != null &&
        stocks.any(
          (s) =>
              s.shares > 0 &&
              (ExchangeRateService.requiresExchangeRate(
                    s.currency,
                    AppConfig.defaultCurrency,
                  ) ||
                  ExchangeRateService.requiresExchangeRate(
                    quotes[s.secid]?.currency ?? s.currency,
                    AppConfig.defaultCurrency,
                  )),
        )) {
      await rates;
    }
    if (stocks.any(
      (stock) =>
          quotes[stock.secid] != null &&
          quotes[stock.secid]!.currency != stock.currency,
    )) {
      await ExchangeRateService().fetchRates();
    }
    if (isCurrent?.call() == false) return stocks;
    if (fresh != null) {
      final ready = canSample(stocks, fresh, allowEmpty: true);
      final held = stocks.where((s) => s.shares > 0 && !s.isCustom);
      final now = DateTime.now();
      onQuoteStatus?.call(
        {
          for (final s in held)
            if (quotes[s.secid]?.canSampleAt(now) != true) s.symbol,
        },
        {
          for (final s in held)
            if (quotes[s.secid]?.fromProvider == true &&
                !quotes[s.secid]!.hasPreviousClose)
              s.symbol,
        },
        {
          for (final s in held)
            if (recovered.contains(s.secid)) s.symbol,
        },
      );
      // A partial or ordinary cache-only batch cannot create a snapshot.
      if (ready) {
        onFreshQuotes?.call(fresh);
        onBatch!(QuoteBatch.fresh);
      } else if (!stocks.any(
            (s) => !s.isCustom && s.shares > 0 && fresh.containsKey(s.secid),
          ) &&
          canSample(stocks, quotes, allowEmpty: true)) {
        onBatch!(QuoteBatch.cached);
      } else {
        onBatch!(QuoteBatch.incomplete);
        quotes = {};
      }
    }
    if (quotes.isEmpty && identical(named, stocks)) return stocks;
    final updated = quotes.isEmpty
        ? named
        : applyQuotes(named, quotes, operationRecords);
    await IcloudStorage.saveStocks(
      updated,
      operationRecords,
      dividendRecords,
      isCurrent: isCurrent,
    );
    return updated;
  }

  /// 从本地加载设置
  static Future<void> loadSettings() => IcloudStorage.loadSettings();

  /// 从本地加载股票 + 操作记录 + 派息记录
  static Future<
    (
      List<StockModel>,
      Map<String, List<OperationRecord>>,
      Map<String, List<DividendRecord>>,
    )
  >
  loadStocks() async {
    // 存储层已按交易流水重算，并区分历史缺失与明确清空持仓。
    final data = await IcloudStorage.loadStockSnapshot();
    return (data.stocks, data.operations, data.dividends);
  }

  /// 保存股票 + 操作记录 + 派息记录 + 设置到本地
  static Future<void> saveAll(
    List<StockModel> stocks,
    Map<String, List<OperationRecord>> operationRecords,
    Map<String, List<DividendRecord>> dividendRecords,
  ) async {
    await Future.wait([
      IcloudStorage.saveStocks(stocks, operationRecords, dividendRecords),
      IcloudStorage.saveSettings(),
    ]);
  }

  /// 记录收益快照（自动同步到 iCloud）
  static Future<SampleWriteResult> recordProfitIfNeeded(
    double totalProfit,
    String currency,
  ) => IcloudStorage.recordProfitIfNeeded(totalProfit, currency);

  /// 仅保存设置（给设置页回调用）
  static Future<void> saveSettings() => IcloudStorage.saveSettings();

  /// 加载天级收益快照历史
  static Future<List<ProfitSnapshot>> loadDailyProfitHistory({
    String targetCurrency = AppConfig.defaultCurrency,
  }) => IcloudStorage.loadDailyProfitHistory(targetCurrency: targetCurrency);

  /// 加载日内收益快照历史
  static Future<List<ProfitSnapshot>> loadIntradayProfitHistory({
    String targetCurrency = AppConfig.defaultCurrency,
  }) => IcloudStorage.loadIntradayProfitHistory(targetCurrency: targetCurrency);

  /// 读取今日盈亏基线（剔除校正账面差额后的持仓盈亏，存于 defaultCurrency）
  static Future<(String, double)?> loadTodayBaseline() =>
      IcloudStorage.loadTodayBaseline();

  /// 计算资产汇总
  static AssetSummary calculateAssetSummary(
    List<StockModel> stocks,
    Map<String, List<OperationRecord>> operationRecords,
    Map<String, List<DividendRecord>> dividendRecords,
    String targetCurrency,
  ) {
    return StockCalculator.calculateAssetSummary(
      stocks,
      operationRecords,
      dividendRecords,
      targetCurrency,
    );
  }

  /// 排序股票列表
  static List<StockModel> sortStocks(
    List<StockModel> stocks,
    String sortColumn,
    bool sortAscending,
    String targetCurrency,
  ) {
    return StockCalculator.sortStocks(
      stocks,
      sortColumn,
      sortAscending,
      targetCurrency,
    );
  }
}
