import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart';

import '../config/app_config.dart';
import '../models/stock_search_models.dart';
import '../utils/market_util.dart';
import '../utils/exchange_session.dart';
import '../utils/stock_logo_urls.dart';
import 'exchange_rate_service.dart';
import 'circuit_breaker.dart';

/// 为伦敦证券提供带币种的报价，并作为日、韩和场外市场的备用源。
class YahooQuoteService {
  final CircuitBreaker _breaker = CircuitBreaker.yahoo;
  bool supports(String market) =>
      MarketUtil.isUSMarket(market) ||
      const {
        MarketUtil.exchangeJPX,
        MarketUtil.exchangeKRX,
        MarketUtil.exchangeLSE,
        MarketUtil.exchangeOTCBB,
        MarketUtil.searchMarketJP,
        MarketUtil.searchMarketKR,
        MarketUtil.searchMarketUK,
        MarketUtil.searchMarketPink,
      }.contains(market);

  List<String> _symbols(StockSearchResult stock) {
    if (MarketUtil.isUSMarket(stock.market)) {
      return [stock.code.replaceAll('.', '-')];
    }
    switch (stock.market) {
      case MarketUtil.exchangeJPX:
      case MarketUtil.searchMarketJP:
        return ['${stock.code}.T'];
      case MarketUtil.exchangeKRX:
      case MarketUtil.searchMarketKR:
        // KRX 包含 KOSPI 和 KOSDAQ；保留数字代码前导零。
        return ['${stock.code}.KS', '${stock.code}.KQ'];
      case MarketUtil.exchangeLSE:
      case MarketUtil.searchMarketUK:
        return ['${stock.code.replaceAll('.', '-')}.L'];
      case MarketUtil.exchangeOTCBB:
      case MarketUtil.searchMarketPink:
        return [stock.code];
      default:
        return [];
    }
  }

  /// A late provider timestamp alone never proves a closing price. For the
  /// one-day chart, require an independent regular-session bar at that price.
  static DateTime? verifiedMarketTime({
    required DateTime now,
    required String market,
    required DateTime? time,
    required double price,
    required Map chart,
  }) {
    if (time == null || !MarketUtil.isUSMarket(market)) return time;
    final w = StockSession.at('America/New_York', now, official: true);
    if (now.isBefore(w.close) ||
        !time.isAfter(w.close) ||
        time.isAfter(now) ||
        time.difference(w.close) > const Duration(hours: 6)) {
      return time;
    }
    final times = chart['timestamp'];
    final indicators = chart['indicators'];
    final quotes = indicators is Map ? indicators['quote'] : null;
    if (times is! List ||
        times.length != 1 ||
        quotes is! List ||
        quotes.length != 1 ||
        quotes.single is! Map) {
      return time;
    }
    final values = quotes.single['close'];
    final stamp = StockQuote.epochTime(times.single);
    if (stamp == null ||
        stamp.isBefore(w.open) ||
        stamp.isAfter(w.close) ||
        values is! List ||
        values.length != 1 ||
        values.single != price) {
      return time;
    }
    return w.close;
  }

  Future<StockQuote?> fetchQuote(
    StockSearchResult stock, {
    void Function()? onTimeout,
  }) async {
    final symbols = _symbols(stock);
    if (symbols.isEmpty) return null;
    if (_breaker.isInCooldown) return null;
    final client = Client();
    try {
      for (final symbol in symbols) {
        final uri = Uri.https(
          'query1.finance.yahoo.com',
          '/v8/finance/chart/$symbol',
          {'interval': '1d', 'range': '1d'},
        );
        final response = await client
            .get(uri, headers: {'User-Agent': 'Mozilla/5.0'})
            .timeout(const Duration(seconds: AppConfig.httpTimeoutSec));
        // 仅代码不存在时尝试同一市场的另一交易所，不在限流时重试。
        if (response.statusCode == 404) {
          _breaker.onSuccess();
          continue;
        }
        if (response.statusCode != 200) {
          if (response.statusCode == 429 || response.statusCode >= 500) {
            _breaker.onFailure();
          }
          return null;
        }
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        _breaker.onSuccess();
        final chart = body['chart'] as Map<String, dynamic>?;
        if (chart?['error'] != null) continue;
        final results = chart?['result'] as List?;
        if (results == null || results.isEmpty) continue;
        final meta = results.first['meta'] as Map<String, dynamic>?;
        if (meta == null || meta['symbol'] != symbol) continue;
        final currency = meta['currency'];
        final expectedCurrency = MarketUtil.currencyForMarket(stock.market);
        final inPence =
            MarketUtil.isUKMarket(stock.market) &&
            (currency == 'GBp' || currency == 'GBX');
        final foreignLondonCurrency =
            MarketUtil.isUKMarket(stock.market) &&
            currency is String &&
            ExchangeRateService.supportedCurrencies.contains(currency);
        if (currency != expectedCurrency &&
            !foreignLondonCurrency &&
            !inPence) {
          continue;
        }
        final price = (meta['regularMarketPrice'] as num?)?.toDouble();
        // range=1d 的 chartPreviousClose 才是前一交易日收盘价。
        final previous =
            (meta['previousClose'] as num? ??
                    meta['chartPreviousClose'] as num?)
                ?.toDouble();
        if (price == null ||
            !price.isFinite ||
            price <= 0 ||
            previous == null ||
            !previous.isFinite ||
            previous <= 0) {
          continue;
        }
        final periods = meta['currentTradingPeriod'];
        final regular = periods is Map ? periods['regular'] : null;
        final start = regular is Map
            ? StockQuote.epochTime(regular['start'])
            : null;
        final end = regular is Map
            ? StockQuote.epochTime(regular['end'])
            : null;
        return StockQuote(
          code: stock.code,
          name: stock.name,
          market: stock.market,
          logoUrl: StockLogoUrls.forStock(
            stock.code,
            stock.market,
            secid: stock.secid,
          ).firstOrNull,
          currentPrice: inPence ? price / 100 : price,
          previousClose: inPence ? previous / 100 : previous,
          currency: inPence ? 'GBP' : currency as String,
          changePercent: (price / previous - 1) * 100,
          fromProvider: true,
          marketTime: verifiedMarketTime(
            now: DateTime.now(),
            market: stock.market,
            time: StockQuote.epochTime(meta['regularMarketTime']),
            price: price,
            chart: results.first as Map,
          ),
          regularSession: start != null && end != null && start.isBefore(end)
              ? (start: start, end: end)
              : null,
        );
      }
    } catch (e) {
      if (e is TimeoutException) onTimeout?.call();
      _breaker.onFailure();
      debugPrint('[Yahoo] ===> 获取失败 ${stock.code}: $e');
    } finally {
      client.close();
    }
    return null;
  }
}
