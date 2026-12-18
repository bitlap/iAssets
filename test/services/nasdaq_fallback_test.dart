import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assets/models/dividend_announcement.dart';
import 'package:assets/services/corporate_action_service.dart';
import 'package:assets/services/dividend_announcement_service.dart';
import 'package:assets/utils/market_util.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/core_fixtures.dart';

void main() {
  const fixtures = 'test/fixtures/dividend_announcements';
  final nasdaq = File('$fixtures/nasdaq-aapl.json').readAsStringSync();
  final yahoo = File('$fixtures/yahoo-ko.html').readAsStringSync();
  final ko = stock(symbol: 'KO');
  late DateTime now;

  setUp(() => now = DateTime.utc(2026, 12, 18));

  DividendAnnouncementService dividends(MockClient client) {
    final service = DividendAnnouncementService(
      client: client,
      clock: () => now,
    );
    addTearDown(service.dispose);
    return service;
  }

  void checkHeaders(http.BaseRequest request) {
    expect(request.url.host, 'api.nasdaq.com');
    expect(request.headers['Accept'], 'application/json');
    expect(request.headers['User-Agent'], isNull);
    expect(request.headers['Referer'], isNull);
  }

  test('派息与拆股日历保留客户端原生标识，普通股有效时不再查询 ETF 或 Yahoo', () async {
    final calls = <http.Request>[];
    final service = dividends(
      MockClient((req) async {
        calls.add(req);
        return http.Response(nasdaq, 200);
      }),
    );
    final result = await service.fetch(ko);
    expect(result.announcements.first.source, 'Nasdaq');
    expect(calls.single.url.queryParameters['assetclass'], 'stocks');
    checkHeaders(calls.single);
    final splits = CorporateActionService(
      client: MockClient((req) async {
        if (req.url.host != 'api.nasdaq.com') return http.Response('', 503);
        calls.add(req);
        return http.Response('{"data":{"rows":[]}}', 200);
      }),
    );
    addTearDown(splits.dispose);
    final calendar = await splits.fetch(ko);
    expect(calendar.unavailable, isFalse);
    expect(calls.last.url.path, '/api/calendar/splits');
    checkHeaders(calls.last);
  });

  testWidgets('普通股和 ETF 共用 4 秒，超时取消请求，合并并发查询且只回退一次', (tester) async {
    final calls = <String>[];
    var aborted = false;
    final client = MockClient.streaming((req, _) async {
      if (req.url.host == 'api.nasdaq.com') {
        final type = req.url.queryParameters['assetclass']!;
        calls.add(type);
        if (type == 'stocks') {
          await Future<void>.delayed(const Duration(seconds: 3));
          now = now.add(const Duration(seconds: 3));
          return http.StreamedResponse(
            Stream.value(utf8.encode('{"data":null}')),
            200,
          );
        }
        await (req as http.Abortable).abortTrigger!;
        aborted = true;
        throw http.RequestAbortedException(req.url);
      }
      calls.add(req.url.host);
      return http.StreamedResponse(Stream.value(utf8.encode(yahoo)), 200);
    });
    final service = dividends(client);
    final first = service.fetch(ko);
    final second = service.fetch(ko, force: true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(calls, ['stocks', 'etf']);
    await tester.pump(const Duration(milliseconds: 999));
    expect(aborted, isFalse);
    await tester.pump(const Duration(milliseconds: 1));
    expect(aborted, isTrue);
    expect(calls, ['stocks', 'etf', 'finance.yahoo.com']);
    expect((await first).announcements.single.source, 'Yahoo Finance');
    expect(await second, same(await first));
  });

  test('连续三次故障暂停 Nasdaq，五分钟后自动恢复，其他市场不受影响', () async {
    var available = false;
    var calls = 0;
    final service = dividends(
      MockClient((req) async {
        if (req.url.host == 'api.nasdaq.com') {
          calls++;
          return available
              ? http.Response(nasdaq, 200)
              : http.Response('offline', 503);
        }
        if (req.url.host == 'datacenter-web.eastmoney.com') {
          return http.Response('{"success":true,"result":{"data":[]}}', 200);
        }
        return http.Response(yahoo, 200);
      }),
    );
    for (var i = 0; i < 4; i++) {
      final fallback = await service.fetch(ko, force: true);
      expect(fallback.announcements.single.source, 'Yahoo Finance');
    }
    expect(calls, 3);
    final a = stock(
      symbol: '600519',
    ).copyWith(marketType: MarketUtil.exchangeSH, secid: '1.600519');
    expect((await service.fetch(a)).status, DividendSourceStatus.empty);
    available = true;
    now = now.add(const Duration(minutes: 4));
    expect(
      (await service.fetch(ko)).announcements.single.source,
      'Yahoo Finance',
    );
    expect(calls, 3);
    now = now.add(const Duration(minutes: 1));
    final recovered = await service.fetch(ko);
    expect(recovered.announcements.first.source, 'Nasdaq');
    expect(calls, 4);
    now = now.add(const Duration(hours: 5));
    expect(service.cached(ko), same(recovered));
  });

  test('Nasdaq 限流遵循 Retry-After，晚到的成功响应和手动刷新都不能解除冷却', () async {
    final pending = Completer<http.Response>();
    var calls = 0;
    final service = dividends(
      MockClient((req) async {
        if (req.url.host != 'api.nasdaq.com') return http.Response(yahoo, 200);
        calls++;
        if (calls == 1) return pending.future;
        if (calls == 2) {
          return http.Response('', 429, headers: {'Retry-After': '600'});
        }
        return http.Response(nasdaq, 200);
      }),
    );
    final earlier = service.fetch(stock(symbol: 'AAPL'));
    final second = await service.fetch(ko);
    expect(second.announcements.single.source, 'Yahoo Finance');
    pending.complete(http.Response(nasdaq, 200));
    await earlier;
    now = now.add(const Duration(minutes: 9));
    expect(
      (await service.fetch(ko, force: true)).announcements.single.source,
      'Yahoo Finance',
    );
    expect(calls, 2);
    now = now.add(const Duration(minutes: 1));
    expect(
      (await service.fetch(ko, force: true)).announcements.first.source,
      'Nasdaq',
    );
    expect(calls, 3);
  });

  test('普通股与 ETF 均无记录时不计为站点故障，其他股票仍走主源', () async {
    var calls = 0;
    final service = dividends(
      MockClient((req) async {
        if (req.url.host != 'api.nasdaq.com') return http.Response('', 404);
        calls++;
        if (req.url.path.contains('/ETFX/')) {
          return http.Response('{"data":{"dividends":{"rows":null}}}', 200);
        }
        return http.Response(nasdaq, 200);
      }),
    );
    for (var i = 0; i < 3; i++) {
      final unavailable = await service.fetch(
        stock(symbol: 'ETFX'),
        force: true,
      );
      expect(unavailable.status, DividendSourceStatus.failed);
      expect(unavailable.announcements, isEmpty);
    }
    expect((await service.fetch(ko)).announcements.first.source, 'Nasdaq');
    expect(calls, 8); // 三次双类型派息查询，共用一次资料请求，另一次普通股查询。
  });

  test('备用日历允许同源修订，主源恢复后不以备用金额覆盖精确值', () async {
    var body = yahoo;
    var primary = false;
    final service = dividends(
      MockClient((req) async {
        if (req.url.host == 'api.nasdaq.com') {
          if (primary) {
            return http.Response(
              r'{"data":{"dividends":{"rows":[{"type":"Cash","exOrEffDate":"12/01/2026","paymentDate":"12/15/2026","amount":"$0.53568765"}]}}}',
              200,
            );
          }
          return http.Response('{"data":null}', 200);
        }
        return http.Response(body, 200);
      }),
    );
    Future<DividendAnnouncementResult> refresh() =>
        service.fetch(ko, force: true);
    expect((await refresh()).announcements.single.amount, 0.53);
    body = yahoo.replaceAll('0.53', '0.54');
    expect((await refresh()).announcements.single.amount, 0.54);
    primary = true;
    expect((await refresh()).announcements.single.amount, 0.53568765);
    primary = false;
    now = now.add(const Duration(minutes: 10));
    final result = await refresh();
    expect(result.announcements.single.amount, 0.53568765);
    expect(result.status, DividendSourceStatus.cached);
  });

  test('主源故障、备用日历为空时保留原有公告及时间', () async {
    var offline = false;
    final service = dividends(
      MockClient((req) async {
        if (!offline) return http.Response(nasdaq, 200);
        if (req.url.host == 'api.nasdaq.com') {
          return http.Response('offline', 503);
        }
        return http.Response(
          '<script data-sveltekit-fetched data-url="quoteSummary">'
          '${jsonEncode({
            'body': jsonEncode({
              'quoteSummary': {
                'result': [
                  {
                    'price': {'symbol': 'KO'},
                    'calendarEvents': {},
                  },
                ],
              },
            }),
          })}</script>',
          200,
        );
      }),
    );
    final initial = await service.fetch(ko);
    offline = true;
    now = now.add(const Duration(hours: 1));
    final result = await service.fetch(ko, force: true);
    expect(result.status, DividendSourceStatus.cached);
    expect(result.requestedAt, initial.requestedAt);
    expect(result.announcements, initial.announcements);
  });
}
