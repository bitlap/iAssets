import 'package:flutter/foundation.dart';

import '../config/app_config.dart';
import '../models/stock_search_models.dart';
import '../utils/stock_logo_urls.dart';
import '../utils/market_util.dart';
import 'tencent_quote_service.dart';
import 'east_money_quote_service.dart';
import 'yahoo_quote_service.dart';

class StockQuoteService {
  static final StockQuoteService _instance = StockQuoteService._internal();
  factory StockQuoteService() => _instance;
  StockQuoteService._internal();

  final TencentQuoteService _tencent = TencentQuoteService();
  final EastMoneyQuoteService _eastMoney = EastMoneyQuoteService();
  final YahooQuoteService _yahoo = YahooQuoteService();

  final Map<String, DateTime> _cacheTime = {};
  final Map<String, StockQuote> _cacheValue = {};
  final Map<String, DateTime> _latestMarketTime = {};
  static const Duration _cacheTTL = Duration(
    minutes: AppConfig.quoteCacheTTLMin,
  );

  Future<Map<String, StockQuote?>> getStockQuotesBatch(
    List<StockSearchResult> stocks, {
    bool force = false,
    bool forSampling = false,
    void Function(String secid)? onTimeout,
  }) async {
    final result = <String, StockQuote?>{};
    final needFetch = <StockSearchResult>[];
    // A usable current price can value assets even if no provider has the
    // previous close. Give other sources a chance to supply both first.
    final partial = <String, (StockQuote, DateTime)>{};
    bool accept(String secid, StockQuote quote, DateTime requestedAt) {
      final previous = _latestMarketTime[secid];
      final time = quote.marketTime;
      final eligible = quote.canSampleAt(DateTime.now());
      if ((forSampling && !eligible) ||
          (time != null && previous != null && time.isBefore(previous))) {
        return false;
      }
      if (forSampling && !quote.hasPreviousClose) {
        partial.putIfAbsent(secid, () => (quote, requestedAt));
        return false;
      }
      if (eligible && time != null) _latestMarketTime[secid] = time;
      _setCache(secid, quote, requestedAt);
      result[secid] = quote;
      return true;
    }

    final seenSecids = <String>{};
    final now = DateTime.now();

    for (final stock in stocks) {
      if (seenSecids.contains(stock.secid)) continue;
      seenSecids.add(stock.secid);
      final cachedTime = _cacheTime[stock.secid];
      final cachedValue = _cacheValue[stock.secid];
      // 手动刷新跳过本机缓存，仍遵守各行情源的冷却规则。
      if (!force &&
          cachedValue != null &&
          cachedTime != null &&
          (!forSampling ||
              (cachedValue.canSampleAt(now) && cachedValue.hasPreviousClose)) &&
          !now.isBefore(cachedTime) &&
          now.difference(cachedTime) < _cacheTTL) {
        result[stock.secid] = cachedValue;
      } else {
        needFetch.add(stock);
      }
    }

    debugPrint(
      '[${DateTime.now().toString().substring(11, 19)}][行情] ===> 批量获取: ${stocks.length}只, 缓存命中${stocks.length - needFetch.length}只, 需请求${needFetch.length}只',
    );

    if (needFetch.isEmpty) return result;
    // 腾讯逐个查
    final timedOut = <String>{};
    final tencentFailed = <StockSearchResult>[];
    for (final stock in needFetch) {
      final requestedAt = DateTime.now();
      final quote = await _tencent.fetchQuote(
        stock,
        onTimeout: () => timedOut.add(stock.secid),
      );
      if (quote == null || !accept(stock.secid, quote, requestedAt)) {
        tencentFailed.add(stock);
      }
    }

    // 腾讯未查到的，批量查东方财富
    // 伦敦证券可能以 CHF、SEK、USD 等报价；该批量接口不含可靠币种，
    // 交由带币种信息的备用源，不能一律按便士除以 100。
    final eastMoneyStocks = tencentFailed
        .where((stock) => !MarketUtil.isUKMarket(stock.market))
        .toList();
    if (eastMoneyStocks.isNotEmpty) {
      final requestedAt = DateTime.now();
      await _eastMoney.fetchBatch(eastMoneyStocks, (secid, quote) {
        accept(secid, quote, requestedAt);
      }, onTimeout: () => timedOut.addAll(eastMoneyStocks.map((s) => s.secid)));
    }

    // 各数据源自行判断冷却，不阻断其他来源的回退。
    await Future.wait(
      needFetch
          .where(
            (stock) =>
                !result.containsKey(stock.secid) &&
                _yahoo.supports(stock.market),
          )
          .map((stock) async {
            final requestedAt = DateTime.now();
            final quote = await _yahoo.fetchQuote(
              stock,
              onTimeout: () => timedOut.add(stock.secid),
            );
            if (quote != null) {
              accept(stock.secid, quote, requestedAt);
            }
          }),
    );

    for (final entry in partial.entries) {
      final (quote, requestedAt) = entry.value;
      final id = entry.key;
      final time = quote.marketTime;
      if (result.containsKey(id) ||
          time == null ||
          !quote.canSampleAt(DateTime.now()) ||
          (_latestMarketTime[id]?.isAfter(time) ?? false)) {
        continue;
      }
      _latestMarketTime[id] = time;
      _setCache(id, quote, requestedAt);
      result[id] = quote;
    }

    // 备用源补齐的报价无需提示最初的超时。
    for (final secid in timedOut) {
      if (result[secid] == null) onTimeout?.call(secid);
    }
    // 只缓存有效报价；无行情、请求失败或处于冷却期，下次刷新仍可重试。
    return result;
  }

  StockQuote? getCachedQuote(String secid) {
    final cachedTime = _cacheTime[secid];
    if (cachedTime != null &&
        DateTime.now().difference(cachedTime) < _cacheTTL) {
      return _cacheValue[secid];
    }
    return null;
  }

  static String? getLogoUrl(String code, String market, {String secid = ''}) {
    final urls = StockLogoUrls.forStock(code, market, secid: secid);
    return urls.isEmpty ? null : urls.first;
  }

  /// 缓存中的行情仍使用实际请求时间，读取缓存不刷新时间。
  DateTime? requestedAt(String secid) => _cacheTime[secid];

  void _setCache(String secid, StockQuote quote, DateTime requestedAt) {
    _cacheTime[secid] = requestedAt;
    _cacheValue[secid] = quote;
  }
}
