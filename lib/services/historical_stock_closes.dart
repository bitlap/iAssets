import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:timezone/timezone.dart' as tz;

import '../config/app_config.dart';
import '../models/corporate_action.dart';
import '../models/stock_model.dart';
import '../utils/exchange_session.dart';
import '../models/stock_search_models.dart';
import '../utils/market_util.dart';
import '../utils/exchange_holidays.dart';
import 'corporate_action_service.dart';
import 'exchange_rate_service.dart';

String closeCalendarDay(DateTime date) =>
    date.toIso8601String().substring(0, 10);

typedef HistoricalClose = ({double price, String currency});
typedef HistoricalCloses = ({
  Map<String, HistoricalClose> prices,
  List<CorporateAction> splits,
  Set<String> suspensions,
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

  static String? exchangeZone(StockModel stock) =>
      ExchangeSession.exchangeZone(stock);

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
      return jsonDecode(utf8.decode(reply.bodyBytes));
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

  // Walk only across confirmed non-trading days. Never jump over an
  // unresolved session or carry a pre-split price into post-split units.
  static HistoricalClose? resolve(
    StockModel stock,
    HistoricalCloses data,
    String day, {
    Set<String> ledgerSplits = const {},
  }) {
    final exact = data.prices[day];
    if (exact != null) return exact;
    final zone = exchangeZone(stock);
    if (zone == null) return null;
    var date = DateTime.parse('${day}T00:00:00Z');
    var key = day;
    while (data.suspensions.contains(key) ||
        ExchangeHolidays.closed(zone, date)) {
      if (ledgerSplits.contains(key) || data.splits.any((s) => s.day == key)) {
        return null;
      }
      date = date.subtract(const Duration(days: 1));
      key = closeCalendarDay(date);
      final close = data.prices[key];
      if (close != null) return close;
    }
    return null;
  }

  // Price gaps, null bars and zero volume are NOT suspension notices.
  static bool _halt(Object? value) =>
      value is String &&
      const {
        '停牌',
        '停牌一天',
        '全天停牌',
        'SUSPENDED',
      }.contains(value.trim().toUpperCase());

  // One shared request per gap end (bounded per run), never one per stock/day.
  final _notices = <String, Future<List<Map>>>{};
  Future<List<Map>> _noticeRows(String day) async {
    final response = await _get(
      Uri.https('datacenter-web.eastmoney.com', '/api/data/v1/get', {
        'reportName': 'RPT_CUSTOM_SUSPEND_DATA_INTERFACE',
        'columns': 'ALL',
        'pageSize': '500',
        'filter': """(DATETIME='$day')(MARKET="全部")""",
      }),
    );
    final result = response is Map && response['success'] == true
        ? response['result']
        : null;
    final rows = result is Map ? result['data'] : null;
    return rows is List ? rows.whereType<Map>().toList() : const [];
  }

  Future<void> _checkNotices(
    StockModel stock,
    Set<String> days,
    HistoricalCloses data,
  ) async {
    final suffix = switch (stock.marketType) {
      MarketUtil.exchangeSH => 'SH',
      MarketUtil.exchangeSZ => 'SZ',
      MarketUtil.exchangeBJ => 'BJ',
      _ => null,
    };
    if (suffix == null || !RegExp(r'^\d{6}$').hasMatch(stock.symbol)) {
      return;
    }
    final missing =
        days
            .where(
              (d) =>
                  !data.prices.containsKey(d) &&
                  !ExchangeHolidays.closed('Asia/Shanghai', DateTime.parse(d)),
            )
            .toList()
          ..sort();
    if (missing.isEmpty) return;
    for (final day in [
      missing.last,
      for (var i = missing.length - 2; i >= 0; i--)
        if (DateTime.parse(missing[i + 1])
                .difference(DateTime.parse(missing[i]))
                .inDays >
            1)
          missing[i],
    ]) {
      if (data.suspensions.contains(day)) continue;
      if (!_notices.containsKey(day) && _notices.length >= 8) break;
      final rows = await _notices.putIfAbsent(day, () => _noticeRows(day));
      for (final row in rows) {
        if (row['SECUCODE'] != '${stock.symbol}.$suffix') continue;
        final start = row['SUSPEND_START_TIME'], end = row['SUSPEND_END_TIME'];
        if (start is! String ||
            !start.endsWith(' 09:30:00') ||
            start.length != 19 ||
            !_dayValid(start.substring(0, 10)) ||
            start.substring(0, 10).compareTo(day) > 0) {
          continue;
        }
        if (end != null &&
            (end is! String ||
                end.length != 19 ||
                !end.endsWith(' 15:00:00') ||
                !_dayValid(end.substring(0, 10)) ||
                end.substring(0, 10).compareTo(day) < 0)) {
          continue;
        }
        if (end == null && row['SUSPEND_EXPIRE'] != '连续停牌') continue;
        final first = DateTime.parse('${start.substring(0, 10)}T00:00:00Z');
        final last = DateTime.parse('${day}T00:00:00Z');
        if (last.difference(first).inDays > 730) continue;
        for (
          var d = first;
          !d.isAfter(last);
          d = d.add(const Duration(days: 1))
        ) {
          final key = closeCalendarDay(d);
          if (!data.prices.containsKey(key)) data.suspensions.add(key);
        }
      }
    }
  }

  Future<HistoricalCloses> load(
    StockModel stock, {
    required DateTime from,
    required DateTime now,
    required Set<String> days,
  }) async {
    return _load(stock, from, now, days, allowEarlier: true);
  }

  Future<HistoricalCloses> _load(
    StockModel stock,
    DateTime from,
    DateTime now,
    Set<String> days, {
    required bool allowEarlier,
  }) async {
    final zone = exchangeZone(stock);
    if (zone == null) {
      return (
        prices: <String, HistoricalClose>{},
        suspensions: <String>{},
        splits: <CorporateAction>[],
      );
    }
    final yahoo = await _yahoo(stock, from, now, zone);
    final prices = <String, HistoricalClose>{};
    if (yahoo != null) prices.addAll(yahoo.prices);
    final suspended = <String>{...?yahoo?.suspensions};
    final data = (
      prices: prices,
      splits: <CorporateAction>[...?yahoo?.splits],
      suspensions: suspended,
    );
    bool complete() => days.every((day) => resolve(stock, data, day) != null);
    // Do not accept a possible split without metadata. Reject only this
    // response and keep looking for the missing dates on the next source.
    void mergeRaw(Map<String, HistoricalClose> raw) {
      if (raw.isEmpty) return;
      if (yahoo == null || yahoo.prices.isEmpty) {
        final combined = {...raw, ...prices};
        final dates = combined.keys.toList()..sort();
        for (var i = 1; i < dates.length; i++) {
          final ratio =
              combined[dates[i]]!.price / combined[dates[i - 1]]!.price;
          if (ratio < .7 || ratio > 1.43) return;
        }
      }
      for (final entry in raw.entries) {
        prices.putIfAbsent(entry.key, () => entry.value);
      }
    }

    if (!complete()) {
      mergeRaw(await _eastMoney(stock, from, now, suspended));
    }
    if (!complete()) {
      for (final symbol in tencentSymbols(stock)) {
        mergeRaw(await _tencent(stock, symbol, from, now, suspended));
        if (complete()) break;
      }
    }
    // Check every requested day, including partially successful responses.
    // Respect a Yahoo rate limit across both hosts.
    if (!complete() &&
        !(cooldowns['query1.finance.yahoo.com']?.isAfter(DateTime.now()) ??
            false)) {
      final other = await _yahoo(
        stock,
        from,
        now,
        zone,
        host: 'query2.finance.yahoo.com',
      );
      if (other != null &&
          (prices.isEmpty ||
              other.prices.values.every(
                (q) => q.currency == prices.values.first.currency,
              )) &&
          (yahoo == null ||
              (other.splits.length == data.splits.length &&
                  other.splits.every(
                    (s) => data.splits.any(
                      (a) => a.id == s.id && a.factor == s.factor,
                    ),
                  )))) {
        if (yahoo == null) data.splits.addAll(other.splits);
        for (final row in other.prices.entries) {
          prices.putIfAbsent(row.key, () => row.value);
        }
        suspended.addAll(other.suspensions);
      }
    }
    if (!complete()) await _checkNotices(stock, days, data);
    suspended.removeAll(prices.keys);
    // A long halt can start before the normal lookback. Fetch its anchor
    // once, using unadjusted bars and the same host limits and deadline.
    if (allowEarlier && suspended.isNotEmpty && !complete()) {
      final start = DateTime.parse(
        '${(suspended.toList()..sort()).first}T00:00:00Z',
      );
      if (!start.isAfter(from) && now.difference(start).inDays <= 730) {
        final earlier = start.subtract(const Duration(days: 40));
        final until = start.subtract(const Duration(seconds: 1));
        final prior = await _load(stock, earlier, until, {
          closeCalendarDay(until),
        }, allowEarlier: false);
        final anchor = resolve(stock, prior, closeCalendarDay(until));
        if (anchor != null &&
            (prices.isEmpty ||
                prices.values.first.currency == anchor.currency)) {
          for (final entry in prior.prices.entries) {
            if (entry.key.compareTo(closeCalendarDay(start)) < 0) {
              prices.putIfAbsent(entry.key, () => entry.value);
            }
          }
          suspended.addAll(
            prior.suspensions.where(
              (d) => d.compareTo(closeCalendarDay(start)) < 0,
            ),
          );
          for (final split in prior.splits) {
            if (split.isDue(until) &&
                !data.splits.any((s) => s.id == split.id)) {
              data.splits.add(split);
            }
          }
        }
      }
    }
    return data;
  }

  Future<HistoricalCloses?> _yahoo(
    StockModel stock,
    DateTime from,
    DateTime now,
    String zone, {
    String host = 'query1.finance.yahoo.com',
  }) async {
    for (final symbol in yahooSymbols(stock)) {
      final payload = await _get(
        Uri.https(host, '/v8/finance/chart/$symbol', {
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
        final suspended = <String>{};
        final prices = <String, HistoricalClose>{};
        for (var i = 0; i < dates.length; i++) {
          final time = StockQuote.epochTime(dates[i]);
          final price = _positive(closes[i]);
          if (time == null) continue;
          final day = closeCalendarDay(tz.TZDateTime.from(time, location));
          if (price == null) {
            if (_halt(closes[i])) suspended.add(day);
            continue;
          }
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
        return (prices: prices, splits: splits, suspensions: suspended);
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
    Set<String> suspended,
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
      suspended,
      (data['klines'] as List).whereType<String>().map((row) => row.split(',')),
    );
  }

  Future<Map<String, HistoricalClose>> _tencent(
    StockModel stock,
    String symbol,
    DateTime from,
    DateTime now,
    Set<String> suspended,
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
    return _raw(stock, suspended, (row['day'] as List).whereType<List>());
  }

  Map<String, HistoricalClose> _raw(
    StockModel stock,
    Set<String> suspended,
    Iterable<List<dynamic>> rows,
  ) {
    final currency = MarketUtil.currencyForMarket(stock.marketType);
    final result = <String, HistoricalClose>{};
    for (final row in rows) {
      if (row.length < 3 || row.first is! String) continue;
      final day = row.first as String;
      final price = _positive(row[2]);
      if (!_dayValid(day)) continue;
      if (_halt(row[2])) suspended.add(day);
      if (price != null) {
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
