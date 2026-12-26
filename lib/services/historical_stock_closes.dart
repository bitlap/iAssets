import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:timezone/timezone.dart' as tz;

import '../config/app_config.dart';
import '../models/corporate_action.dart';
import '../models/stock_model.dart';
import '../models/stock_search_models.dart';
import '../utils/market_util.dart';
import 'corporate_action_service.dart';
import 'exchange_rate_service.dart';

String closeCalendarDay(DateTime date) =>
    date.toIso8601String().substring(0, 10);

typedef HistoricalClose = ({double price, String currency});
typedef HistoricalCloses = ({
  Map<String, HistoricalClose> prices,
  List<CorporateAction> splits,
});

class HistoricalStockCloses {
  HistoricalStockCloses(
    this.client, {
    this.deadline,
    this.spacing = Duration.zero,
    Map<String, DateTime>? cooldowns,
  }) : cooldowns = {...?cooldowns};

  final Duration spacing;
  final Map<String, DateTime> cooldowns;
  final _next = <String, DateTime>{};

  final http.Client client;
  final DateTime? deadline;

  static String? exchangeZone(StockModel stock) {
    if (stock.isCustom) return null;
    final market = stock.marketType;
    if (MarketUtil.isChineseMarket(market)) return 'Asia/Shanghai';
    if (MarketUtil.isUSMarket(market) ||
        market == MarketUtil.exchangeOTCBB ||
        market == MarketUtil.searchMarketPink) {
      return 'America/New_York';
    }
    return switch (MarketUtil.currencyForMarket(market)) {
      'HKD' => 'Asia/Hong_Kong',
      'JPY' => 'Asia/Tokyo',
      'KRW' => 'Asia/Seoul',
      'GBP' => 'Europe/London',
      _ => null,
    };
  }

  static List<String> yahooSymbols(StockModel stock) {
    final code = stock.symbol;
    final yahoo = code.replaceAll('.', '-');
    return switch (exchangeZone(stock)) {
      'America/New_York' => [yahoo],
      'Asia/Hong_Kong' => [
        if (int.tryParse(code) case final number?)
          '${number.toString().padLeft(4, '0')}.HK',
      ],
      'Asia/Tokyo' => ['$code.T'],
      'Asia/Seoul' => ['$code.KS', '$code.KQ'],
      'Europe/London' => ['$yahoo.L'],
      'Asia/Shanghai' => switch (stock.marketType) {
        MarketUtil.exchangeBJ || MarketUtil.exchangeNEEQ => ['$code.BJ'],
        _ => [
          if (stock.secid.startsWith('1.')) '$code.SS',
          if (stock.secid.startsWith('0.')) '$code.SZ',
        ],
      },
      _ => [],
    };
  }

  static List<String> tencentSymbols(StockModel stock) {
    final prefix = MarketUtil.tencentPrefix(stock.marketType, stock.secid);
    final code = stock.symbol;
    if (prefix == 'us') {
      final suffix = switch (stock.marketType) {
        MarketUtil.exchangeNASDAQ => 'OQ',
        MarketUtil.exchangeNYSE => 'N',
        MarketUtil.exchangeAMEX => 'A',
        _ => null,
      };
      return [if (suffix != null) 'us$code.$suffix', 'us$code'];
    }
    if (prefix == 'hk') {
      final number = int.tryParse(code);
      return number == null ? [] : ['hk${number.toString().padLeft(5, '0')}'];
    }
    if (stock.marketType == MarketUtil.exchangeBJ) return ['bj$code'];
    if (prefix == 'sh' || prefix == 'sz') return ['$prefix$code'];
    return [];
  }

  Future<dynamic> _get(Uri url) async {
    final now = DateTime.now();
    if (cooldowns[url.host]?.isAfter(now) ?? false) return null;
    if (spacing > Duration.zero) {
      final next = _next[url.host];
      final slot = next != null && next.isAfter(now) ? next : now;
      if (deadline != null && !slot.isBefore(deadline!)) return null;
      _next[url.host] = slot.add(spacing);
      if (slot.isAfter(now)) {
        await Future<void>.delayed(slot.difference(now));
        if (cooldowns[url.host]?.isAfter(DateTime.now()) ?? false) return null;
      }
    }
    const limit = Duration(seconds: AppConfig.httpTimeoutSec);
    final remaining = deadline?.difference(DateTime.now()) ?? limit;
    if (remaining <= Duration.zero) return null;
    try {
      final reply = await client
          .get(url, headers: {'User-Agent': 'Mozilla/5.0'})
          .timeout(remaining < limit ? remaining : limit);
      if (reply.statusCode == 429) {
        final seconds = int.tryParse(reply.headers['retry-after'] ?? '') ?? 900;
        cooldowns[url.host] = DateTime.now().toUtc().add(
          Duration(seconds: seconds.clamp(900, 86400)),
        );
      }
      if (reply.statusCode != 200) return null;
      return jsonDecode(reply.body);
    } on Exception {
      return null;
    }
  }

  static double? _positive(Object? raw) {
    final value = double.tryParse(raw.toString());
    return value != null && value.isFinite && value > 0 ? value : null;
  }

  static bool _dayValid(String day) {
    final parsed = DateTime.tryParse(day);
    return parsed != null &&
        day.length == 10 &&
        closeCalendarDay(parsed) == day;
  }

  Future<HistoricalCloses> load(
    StockModel stock, {
    required DateTime from,
    required DateTime now,
    required Set<String> days,
  }) async {
    final zone = exchangeZone(stock);
    if (zone == null) {
      return (prices: <String, HistoricalClose>{}, splits: <CorporateAction>[]);
    }
    final yahoo = await _yahoo(stock, from, now, zone);
    final prices = <String, HistoricalClose>{};
    if (yahoo != null) prices.addAll(yahoo.prices);
    if (!days.every(prices.containsKey)) {
      final raw = await _eastMoney(stock, from, now);
      for (final entry in raw.entries) {
        prices.putIfAbsent(entry.key, () => entry.value);
      }
    }
    if (!days.every(prices.containsKey)) {
      for (final symbol in tencentSymbols(stock)) {
        final raw = await _tencent(stock, symbol, from, now);
        for (final entry in raw.entries) {
          prices.putIfAbsent(entry.key, () => entry.value);
        }
        if (days.every(prices.containsKey)) break;
      }
    }
    // A raw fallback without corporate-action metadata cannot safely bridge a
    // jump consistent with a split. Keep that security's gap unresolved.
    if (yahoo == null) {
      final dates = prices.keys.toList()..sort();
      for (var i = 1; i < dates.length; i++) {
        final ratio = prices[dates[i]]!.price / prices[dates[i - 1]]!.price;
        if (ratio < .7 || ratio > 1.43) {
          return (
            prices: <String, HistoricalClose>{},
            splits: <CorporateAction>[],
          );
        }
      }
    }
    return (prices: prices, splits: yahoo?.splits ?? []);
  }

  Future<HistoricalCloses?> _yahoo(
    StockModel stock,
    DateTime from,
    DateTime now,
    String zone,
  ) async {
    for (final symbol in yahooSymbols(stock)) {
      final payload = await _get(
        Uri.https('query1.finance.yahoo.com', '/v8/finance/chart/$symbol', {
          'interval': '1d',
          'events': 'splits',
          'period1': '${from.millisecondsSinceEpoch ~/ 1000}',
          'period2': '${now.millisecondsSinceEpoch ~/ 1000}',
        }),
      );
      if (payload is! Map<String, dynamic>) continue;
      try {
        final splits = CorporateActionService.parseYahoo(
          payload,
          stock: stock,
          providerSymbol: symbol,
        );
        final row = (payload['chart']['result'] as List).single as Map;
        final meta = row['meta'] as Map;
        if (meta['exchangeTimezoneName'] != zone) continue;
        final currency = meta['currency'];
        final expected = MarketUtil.currencyForMarket(stock.marketType);
        if (currency != expected &&
            !(zone == 'Europe/London' &&
                (ExchangeRateService.supportedCurrencies.contains(currency) ||
                    currency == 'GBp' ||
                    currency == 'GBX'))) {
          continue;
        }
        final dates = row['timestamp'] as List;
        final closes =
            ((row['indicators'] as Map)['quote'] as List).single['close']
                as List;
        if (dates.length != closes.length) continue;
        final location = CorporateAction.location(zone);
        final prices = <String, HistoricalClose>{};
        for (var i = 0; i < dates.length; i++) {
          final time = StockQuote.epochTime(dates[i]);
          final price = _positive(closes[i]);
          if (time == null || price == null) continue;
          final day = closeCalendarDay(tz.TZDateTime.from(time, location));
          // Yahoo's Close is split-normalized. Undo subsequent splits to
          // match the share units used by that date's trade ledger.
          var rawPrice = price;
          for (final split in splits) {
            if (split.day.compareTo(day) > 0 && split.isDue(now)) {
              rawPrice *= split.factor;
            }
          }
          if (rawPrice.isFinite && rawPrice > 0) {
            prices[day] = (price: rawPrice, currency: currency as String);
          }
        }
        return (prices: prices, splits: splits);
      } catch (_) {
        // Invalid provider data falls through to the next qualified source.
      }
    }
    return null;
  }

  // Fetch a range per security, never a request per day.
  static int _limit(DateTime from, DateTime now) =>
      (now.difference(from).inDays + 2).clamp(45, 380);

  Future<Map<String, HistoricalClose>> _eastMoney(
    StockModel stock,
    DateTime from,
    DateTime now,
  ) async {
    // This interface lacks the native quote currency of non-GBP London lines.
    if (MarketUtil.isUKMarket(stock.marketType) ||
        !RegExp(r'^\d+\.[A-Za-z0-9._-]+$').hasMatch(stock.secid)) {
      return {};
    }
    final parts = stock.secid.split('.');
    final payload = await _get(
      Uri.https('push2his.eastmoney.com', '/api/qt/stock/kline/get', {
        'secid': stock.secid,
        'klt': '101',
        'fqt': '0',
        'fields1': 'f1,f2,f3',
        'fields2': 'f51,f52,f53,f54,f55,f56',
        'lmt': _limit(from, now).toString(),
        'beg': closeCalendarDay(from).replaceAll('-', ''),
        'end': closeCalendarDay(now).replaceAll('-', ''),
      }),
    );
    final data = payload is Map ? payload['data'] : null;
    if (data is! Map ||
        data['code'] != parts.skip(1).join('.') ||
        data['market'].toString() != parts.first ||
        data['klines'] is! List) {
      return {};
    }
    return _raw(
      stock,
      (data['klines'] as List).whereType<String>().map((row) => row.split(',')),
    );
  }

  Future<Map<String, HistoricalClose>> _tencent(
    StockModel stock,
    String symbol,
    DateTime from,
    DateTime now,
  ) async {
    final payload = await _get(
      Uri.https('web.ifzq.gtimg.cn', '/appstock/app/fqkline/get', {
        'param':
            '$symbol,day,${closeCalendarDay(from)},${closeCalendarDay(now)},${_limit(from, now)},',
      }),
    );
    final data = payload is Map ? payload['data'] : null;
    final row = data is Map ? data[symbol] : null;
    if (row is! Map || row['day'] is! List) return {};
    return _raw(stock, (row['day'] as List).whereType<List>());
  }

  Map<String, HistoricalClose> _raw(
    StockModel stock,
    Iterable<List<dynamic>> rows,
  ) {
    final currency = MarketUtil.currencyForMarket(stock.marketType);
    final result = <String, HistoricalClose>{};
    for (final row in rows) {
      if (row.length < 3 || row.first is! String) continue;
      final day = row.first as String;
      final price = _positive(row[2]);
      if (_dayValid(day) && price != null) {
        result[day] = (price: price, currency: currency);
      }
    }
    return result;
  }

  Future<Map<String, Map<String, double>>> loadRates(
    DateTime from,
    DateTime through,
  ) async {
    final payload = await _get(
      Uri.https('api.frankfurter.dev', '/v2/rates', {
        'base': 'USD',
        'from': closeCalendarDay(from),
        'to': closeCalendarDay(through),
        'quotes': ExchangeRateService.supportedCurrencies
            .where((currency) => currency != 'USD')
            .join(','),
      }),
    );
    final rates = <String, Map<String, double>>{};
    if (payload is! List) return rates;
    for (final row in payload.whereType<Map>()) {
      final day = row['date'];
      final currency = row['quote'];
      final rate = _positive(row['rate']);
      if (row['base'] == 'USD' &&
          day is String &&
          _dayValid(day) &&
          currency is String &&
          rate != null &&
          ExchangeRateService.supportedCurrencies.contains(currency)) {
        rates.putIfAbsent(day, () => {'USD': 1})[currency] = rate;
      }
    }
    return rates;
  }
}
