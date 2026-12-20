import 'dart:async';
import 'dart:convert';

import 'package:assets/models/dividend_announcement.dart';
import 'package:assets/services/dividend_announcement_service.dart';
import 'package:assets/services/yahoo_dividend_chart.dart';
import 'package:assets/utils/market_util.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/core_fixtures.dart';

const api = 'query1.finance.yahoo.com';
const empty = '{"data":{"dividends":{"rows":[]}}}';
final fixed = DateTime.utc(2026, 12, 18, 15);
Map<String, dynamic> payload(
  String symbol, {
  String type = 'ETF',
  String currency = 'USD',
  String zone = 'America/New_York',
  List<(int, num)>? events,
}) {
  final values = events ?? [(1797345000, 2.759)];
  return {
    'chart': {
      'error': null,
      'result': [
        {
          'meta': {
            'symbol': symbol,
            'instrumentType': type,
            'currency': currency,
            'exchangeTimezoneName': zone,
          },
          'events': {
            'dividends': {
              for (final (i, v) in values.indexed)
                '$i': {'date': v.$1, 'amount': v.$2},
            },
          },
        },
      ],
    },
  };
}

void main() {
  late DateTime now;
  setUp(() => now = fixed);
  DividendAnnouncementService service(MockClient client) {
    final s = DividendAnnouncementService(client: client, clock: () => now);
    addTearDown(s.dispose);
    return s;
  }

  YahooDividendChart chart(MockClient client) {
    final s = YahooDividendChart(client, () => now);
    addTearDown(client.close);
    addTearDown(s.dispose);
    return s;
  }

  test('未知发行人的美股 ETF 在主源和首页缺失时才查询，手动刷新合并且不重复请求', () async {
    final calls = <Uri>[];
    final sut = service(
      MockClient((r) async {
        calls.add(r.url);
        if (r.url.host == 'api.nasdaq.com') return http.Response(empty, 200);
        if (r.url.host == api) {
          return http.Response(
            jsonEncode(payload('SCHD', events: [(1796826600, 0.27987654)])),
            200,
          );
        }
        return http.Response('', 404);
      }),
    );
    final fund = stock(symbol: 'SCHD');
    final results = await Future.wait([
      sut.fetch(fund),
      sut.fetch(fund, force: true),
    ]);
    expect(results.first, same(results.last));
    expect(calls.map((u) => u.host), [
      'api.nasdaq.com',
      'api.nasdaq.com',
      'api.nasdaq.com',
      'finance.yahoo.com',
      api,
      'api.nasdaq.com',
    ]);
    expect(calls.last.path, '/api/calendar/dividends');
    expect(calls.last.queryParameters, {'date': '2026-12-09'});
    final chart = calls.singleWhere((uri) => uri.host == api);
    expect(chart.path, '/v8/finance/chart/SCHD');
    expect(chart.queryParameters, {
      'events': 'div',
      'range': '1y',
      'interval': '1d',
    });
    final row = results.first.announcements.single;
    expect(row.source, 'Yahoo Chart');
    expect(row.exDate, DateTime(2026, 12, 9));
    expect(row.estimatedAmount, 0.27987654);
    expect(row.paymentDate, isNull);
    expect(row.declaredDate, isNull);
    expect(row.hasCashAmount, isFalse);
    expect(row.amount, isNull);
    expect(row.announcementConfirmed, isFalse);
    final repeated = await sut.fetch(fund, force: true);
    expect(repeated.announcements.single.estimatedAmount, 0.27987654);
    expect(repeated.requestedAt, results.first.requestedAt);
    expect(calls.where((u) => u.host == api), hasLength(1));
  });

  test('同一期精确值和派息日优先，Chart 只追加缺失期次，不推算未来日程', () async {
    var initial = true;
    final sut = service(
      MockClient((r) async {
        if (initial) {
          return http.Response(
            r'{"data":{"dividends":{"rows":[{"type":"Cash","amount":"$2.758890","exOrEffDate":"12/15/2026","paymentDate":"12/18/2026"}]}}}',
            200,
          );
        }
        if (r.url.host == 'api.nasdaq.com') return http.Response(empty, 200);
        if (r.url.host == api) {
          return http.Response(
            jsonEncode(
              payload(
                'IVV',
                events: [(1797345000, 2.759), (1796826600, 0.241)],
              ),
            ),
            200,
          );
        }
        return http.Response('', 404);
      }),
    );
    await sut.fetch(stock(symbol: 'IVV'));
    initial = false;
    final rows = (await sut.fetch(
      stock(symbol: 'IVV'),
      force: true,
    )).announcements;
    final exact = rows.singleWhere((r) => r.exDate == DateTime(2026, 12, 15));
    expect(exact.source, 'Nasdaq');
    expect(exact.amount, 2.758890);
    expect(exact.paymentDate, DateTime(2026, 12, 18));
    expect(
      rows.singleWhere((r) => r.source == 'Yahoo Chart').estimatedAmount,
      0.241,
    );
    expect(rows, hasLength(2));
  });

  test('已有 Nasdaq 高精度记录与公告时间在降级时保留，主源恢复后替换参考值', () async {
    var up = true;
    var chartCalls = 0;
    final sut = service(
      MockClient((r) async {
        if (r.url.host == 'api.nasdaq.com') {
          return http.Response(
            up
                ? r'{"data":{"dividends":{"rows":[{"type":"Cash","amount":"$2.7588999","exOrEffDate":"12/15/2026","paymentDate":"12/18/2026","declarationDate":"12/14/2026"}]}}}'
                : empty,
            200,
          );
        }
        if (r.url.host == api) {
          chartCalls++;
          return http.Response(jsonEncode(payload('ETFX')), 200);
        }
        return http.Response('', 404);
      }),
    );
    final s = stock(symbol: 'ETFX');
    final initial = await sut.fetch(s);
    expect(chartCalls, 0);
    up = false;
    now = now.add(const Duration(hours: 7));
    final after = await sut.fetch(s);
    expect(chartCalls, 1);
    expect(after.status, DividendSourceStatus.cached);
    expect(after.requestedAt, initial.requestedAt);
    expect(after.announcements.single.amount, 2.7588999);
    expect(after.announcements.single.announcementConfirmed, isTrue);
    up = true;
    expect(
      (await sut.fetch(s, force: true)).status,
      DividendSourceStatus.available,
    );
    expect(chartCalls, 1);
  });

  test('匹配代码、ETF、美元和美东时区，排除异常与未来金额，冲突期次不猜', () {
    List<DividendAnnouncement> parse(Map<String, dynamic> json) =>
        YahooDividendChart.parse(
          json,
          symbol: 'IVV',
          providerSymbol: 'IVV',
          fetchedAt: now,
        );
    expect(() => parse(payload('IVX')), throwsFormatException);
    expect(parse(payload('IVV', type: 'EQUITY')), isEmpty);
    expect(parse(payload('IVV', currency: 'CAD')), isEmpty);
    expect(parse(payload('IVV', zone: 'Europe/London')), isEmpty);
    final nearMidnight =
        DateTime.utc(2026, 7, 9, 2).millisecondsSinceEpoch ~/ 1000;
    final rows = parse(
      payload(
        'IVV',
        events: [
          (nearMidnight, 0.07123456),
          (nearMidnight, 0.07123456),
          (1797345000, 2.759),
          (1797345000, 2.7),
          (1796826600, -2),
          (1796826600, double.nan),
          (1796826600, 0),
          (1997345000, 6),
          (1497345000, 1),
        ],
      ),
    );
    expect(rows.single.exDate, DateTime(2026, 7, 8));
    expect(rows.single.estimatedAmount, 0.07123456);
  });

  test('Yahoo 首页 429 禁止追加 Chart 请求，非美股和自定义股票不走备用接口', () async {
    final hosts = <String>[];
    final sut = service(
      MockClient((r) async {
        hosts.add(r.url.host);
        if (r.url.host == 'api.nasdaq.com') return http.Response(empty, 200);
        return http.Response('', 429, headers: {'Retry-After': '600'});
      }),
    );
    await sut.fetch(stock(symbol: 'IVV', custom: true));
    expect(hosts, isEmpty);
    await sut.fetch(stock(symbol: 'SCHD'));
    await sut.fetch(stock(symbol: 'SCHD'), force: true);
    expect(hosts.where((h) => h == 'finance.yahoo.com'), hasLength(1));
    await sut.fetch(
      stock(symbol: 'SCHD').copyWith(marketType: MarketUtil.exchangeJPX),
    );
    expect(hosts, isNot(contains(api)));
  });

  test('429 等待服务端时间，已排队请求和新证券都不能绕开', () async {
    var count = 0;
    final c = chart(
      MockClient((r) async {
        count++;
        if (count == 1) {
          return http.Response('', 429, headers: {'Retry-After': '600'});
        }
        return http.Response(jsonEncode(payload('IVV')), 200);
      }),
    );
    final first = c.fetch('IVV', 'IVV');
    final queued = c.fetch('IWM', 'IWM');
    await expectLater(first, throwsA(isA<http.ClientException>()));
    expect(await queued, isNull);
    now = now.add(const Duration(minutes: 9));
    expect(await c.fetch('IVV', 'IVV'), isNull);
    expect(count, 1);
    now = now.add(const Duration(minutes: 1));
    expect(await c.fetch('IVV', 'IVV'), hasLength(1));
    expect(count, 2);
  });

  testWidgets('串行、相隔至少一秒、滚动一分钟内最多十次，窗口释放后继续', (tester) async {
    var count = 0;
    final pending = Completer<http.Response>();
    final starts = <Duration>[];
    final origin = tester.binding.clock.now();
    Duration elapsed() => tester.binding.clock.now().difference(origin);
    final c = YahooDividendChart(
      MockClient((r) async {
        starts.add(elapsed());
        count++;
        if (count == 1) return pending.future;
        return http.Response(jsonEncode(payload(r.url.pathSegments.last)), 200);
      }),
      () => fixed.add(elapsed()),
    );
    addTearDown(c.dispose);
    final all = Future.wait([
      for (var i = 0; i < 11; i++) c.fetch('T$i', 'T$i'),
    ]);
    await tester.pump();
    expect(count, 1);
    await tester.pump(const Duration(milliseconds: 800));
    expect(count, 1);
    pending.complete(http.Response(jsonEncode(payload('T0')), 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 199));
    expect(count, 1);
    await tester.pump(const Duration(milliseconds: 1));
    expect(starts, [Duration.zero, const Duration(seconds: 1)]);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(count, 10);
    await all;
    await tester.pump(const Duration(seconds: 51));
    await c.fetch('T10', 'T10');
    expect(count, 11);
  });
}
