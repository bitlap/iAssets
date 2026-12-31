import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:timezone/timezone.dart' as tz;

import '../models/corporate_action.dart';
import '../models/dividend_announcement.dart';
import 'public_data_client.dart';
import 'public_request_queue.dart';

/// 补查美股 ETF 的除息日和参考金额。股票页与收益日历共用调用方的服务实例。
class YahooDividendChart {
  static const source = 'Yahoo Chart';
  final PublicDataClient _data;
  final DateTime Function() _clock;
  late final _queue = PublicRequestQueue(_clock, () => _data.isInCooldown);

  YahooDividendChart(http.Client client, this._clock)
    : _data = PublicDataClient(client, _clock, source);

  void dispose() => _queue.dispose();

  // 共享服务端的暂停要求。Chart 自身的解析错误不阻断首页。
  bool get serverPaused => _data.serverPaused;

  void observeCalendarResponse(http.Response response) =>
      _data.observeRetry(response.statusCode, response.headers);

  /// 同一时间只发一个请求。排队期间随时可能收到前一次请求的限流响应。
  /// null 表示本次被限流或合并，不可当作来源明确返回空日历。
  Future<List<DividendAnnouncement>?> fetch(
    String symbol,
    String providerSymbol,
  ) => _queue.run(providerSymbol, () {
    final started = _clock();
    final uri = Uri.https(
      'query1.finance.yahoo.com',
      '/v8/finance/chart/$providerSymbol',
      {'range': '1y', 'interval': '1d', 'events': 'div'},
    );
    return _data.read<List<DividendAnnouncement>>(
      uri,
      timeout: const Duration(seconds: 4),
      onNotFound: const [],
      parse: (bytes) => parse(
        jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
        symbol: symbol,
        providerSymbol: providerSymbol,
        fetchedAt: started,
      ),
    );
  });

  static List<DividendAnnouncement> parse(
    Map<String, dynamic> json, {
    required String symbol,
    required String providerSymbol,
    required DateTime fetchedAt,
  }) {
    final chart = json['chart'];
    final results = chart?['result'];
    if (chart?['error'] != null || results is! List || results.length != 1) {
      throw const FormatException('Invalid Yahoo dividend chart');
    }
    final data = results.single as Map;
    final meta = data['meta'] as Map;
    if (meta['symbol'] != providerSymbol) {
      throw const FormatException('Yahoo symbol mismatch');
    }
    // 旧持仓没有单独保存基金类型。只有响应确认是美国市场美元 ETF 才使用。
    if (meta['instrumentType'] != 'ETF' ||
        meta['currency'] != 'USD' ||
        meta['exchangeTimezoneName'] != 'America/New_York') {
      return [];
    }
    final events = data['events']?['dividends'];
    if (events == null) return [];
    final zone = CorporateAction.location('America/New_York');
    final today = tz.TZDateTime.from(fetchedAt, zone);
    final rows = <DateTime, DividendAnnouncement>{};
    final conflicts = <DateTime>{};
    for (final raw in (events as Map).values.whereType<Map>()) {
      final seconds = raw['date'];
      final amount = raw['amount'];
      if (seconds is! int ||
          seconds <= 0 ||
          seconds > 4102444800 ||
          amount is! num ||
          !amount.isFinite ||
          amount <= 0) {
        continue;
      }
      final local = tz.TZDateTime.fromMillisecondsSinceEpoch(
        zone,
        seconds * 1000,
      );
      final ex = DateTime(local.year, local.month, local.day);
      if (ex.isAfter(DateTime(today.year, today.month, today.day)) ||
          ex.isBefore(DateTime(today.year - 1, today.month, today.day))) {
        continue;
      }
      if (rows.containsKey(ex) && rows[ex]!.estimatedAmount != amount) {
        conflicts.add(ex);
      }
      // 供应商可能已舍入金额。参考单价可预填草稿，不推算公告日、派息日或已确认金额。
      rows[ex] = DividendAnnouncement(
        symbol: symbol,
        source: source,
        sourceUrl:
            'https://finance.yahoo.com/quote/$providerSymbol/history/?filter=div',
        fetchedAt: fetchedAt,
        exDate: ex,
        estimatedAmount: amount.toDouble(),
        currency: 'USD',
      );
    }
    return [
      for (final entry in rows.entries)
        if (!conflicts.contains(entry.key)) entry.value,
    ];
  }
}
