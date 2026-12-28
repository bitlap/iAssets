import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpDate;

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/stock_search_models.dart';
import 'package:assets/services/stock_name_service.dart';
import 'package:assets/services/serde/converters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/core_fixtures.dart';

void main() {
  setUp(() => L10n.applyLanguage(L10n.langEn));
  tearDown(() => L10n.applyLanguage('zh'));
  StockSearchResult apple() => StockSearchResult(
    code: 'AAPL',
    name: '苹果',
    market: 'NASDAQ',
    secid: '105.AAPL',
  );
  http.Response response(List<Map<String, Object?>> rows) => http.Response(
    jsonEncode({'quotes': rows}),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
  Map<String, Object?> row({
    String symbol = 'AAPL',
    String exchange = 'NMS',
    String type = 'EQUITY',
    String name = 'Apple Inc.',
  }) => {
    'symbol': symbol,
    'exchange': exchange,
    'quoteType': type,
    'longname': name,
  };

  StockSearchResult korean(String code) => StockSearchResult(
    code: code,
    name: '原名',
    market: 'KRX',
    secid: '177.$code',
  );

  test('英文界面搜索微软，核对前占位，再次搜索首帧使用缓存，失败时保留原名', () async {
    final service = StockNameService();
    final msft = StockSearchResult(
      code: 'MSFT',
      name: '微软',
      market: 'NASDAQ',
      secid: '105.MSFT',
    );
    await http.runWithClient(
      () async {
        expect(service.searchLabel(msft), '…');
        await service.resolve(msft);
        expect(service.searchLabel(msft), 'Microsoft Corporation');
        await service.resolve(apple());
        expect(service.searchLabel(apple()), '苹果');
        L10n.applyLanguage(L10n.langZh);
        expect(service.searchLabel(msft), '微软');
      },
      () => MockClient(
        (_) async =>
            response([row(symbol: 'MSFT', name: 'Microsoft Corporation')]),
      ),
    );
  });

  test('简体中文不请求也不缓存空结果，切换繁体后可立即查询', () async {
    final service = StockNameService();
    var requests = 0;
    await http.runWithClient(
      () async {
        L10n.applyLanguage(L10n.langZh);
        final original = apple();
        expect(await service.resolve(original), same(original));
        expect(requests, 0);
        L10n.applyLanguage(L10n.langZhHant);
        final named = await service.resolve(original);
        expect(named.name, 'Apple Inc.');
        L10n.applyLanguage(L10n.langZh);
        expect((await service.resolve(named)).englishName, 'Apple Inc.');
        expect(named.name, '苹果');
        expect(requests, 1);
      },
      () => MockClient((_) async {
        requests++;
        return response([row()]);
      }),
    );
  });

  testWidgets('切回简体中文停止排队、备用交易所和下一批查询', (tester) async {
    final service = StockNameService(clock: tester.binding.clock.now);
    final requests = <String>[];
    final gate = Completer<void>();
    await http.runWithClient(
      () async {
        final lookup = service.resolve(korean('005930'));
        final backfill = service.fillMissing([
          stock(symbol: 'ONE'),
          stock(symbol: 'TWO'),
          stock(symbol: 'THREE'),
        ]);
        await tester.pump();
        expect(requests, ['005930.KS', 'ONE']);
        L10n.applyLanguage(L10n.langZh);
        gate.complete();
        await tester.pump();
        await lookup;
        await backfill;
        expect(requests, ['005930.KS', 'ONE']);
        L10n.applyLanguage(L10n.langEn);
        final retried = service.resolve(korean('005930'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await retried;
        expect(requests, ['005930.KS', 'ONE', '005930.KS', '005930.KQ']);
      },
      () => MockClient((request) async {
        requests.add(request.url.queryParameters['q']!);
        await gate.future;
        return response([]);
      }),
    );
  });

  testWidgets('搜索和持仓共用两路并发，韩股备用交易所也计入滚动一秒三次', (tester) async {
    final service = StockNameService(clock: tester.binding.clock.now);
    final requests = <String>[];
    final gates = <Completer<http.Response>>[];
    await http.runWithClient(
      () async {
        final lookup = service.resolve(korean('005930'));
        final backfill = service.fillMissing([
          stock(symbol: 'ONE'),
          stock(symbol: 'TWO'),
        ]);
        await tester.pump();
        expect(requests, ['005930.KS', 'ONE']);
        await tester.pump(const Duration(milliseconds: 200));
        gates.first.complete(response([]));
        await tester.pump();
        expect(requests, ['005930.KS', 'ONE', 'TWO']);
        gates[1].complete(response([]));
        gates[2].complete(response([]));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 799));
        expect(requests, hasLength(3));
        await tester.pump(const Duration(milliseconds: 1));
        expect(requests.last, '005930.KQ');
        gates.last.complete(
          response([
            row(symbol: '005930.KQ', exchange: 'KOE', name: 'Verified name'),
          ]),
        );
        await tester.pump();
        expect((await lookup).englishName, 'Verified name');
        await backfill;
      },
      () => MockClient((request) {
        requests.add(request.url.queryParameters['q']!);
        gates.add(Completer<http.Response>());
        return gates.last.future;
      }),
    );
  });

  test('429 停止备用查询并清空排队请求，已成功的缓存仍可读', () async {
    final service = StockNameService();
    final requests = <String>[];
    await http.runWithClient(
      () async {
        final results = await Future.wait([
          service.resolve(apple()),
          service.resolve(korean('005930')),
          service.resolve(korean('000660')),
        ]);
        expect(results.last.englishName, isNull);
        expect((await service.resolve(apple())).englishName, 'Apple Inc.');
        expect(requests, ['AAPL', '005930.KS']);
      },
      () => MockClient((request) async {
        final code = request.url.queryParameters['q']!;
        requests.add(code);
        if (code != 'AAPL') return http.Response('', 429);
        await Future<void>.delayed(Duration.zero);
        return response([row()]);
      }),
    );
  });

  test('429 优先使用 Retry-After 秒数或日期，缺失或无效时冷却十五分钟', () async {
    final start = DateTime.utc(2026, 12, 15);
    const short = Duration(seconds: 5);
    const fallback = Duration(minutes: 15);
    for (final (header, delay) in [
      ('5', short),
      (HttpDate.format(start.add(short)), short),
      (null, fallback),
      ('invalid', fallback),
    ]) {
      var now = start;
      final service = StockNameService(clock: () => now);
      var requests = 0;
      await http.runWithClient(
        () async {
          expect((await service.resolve(apple())).englishName, isNull);
          now = start.add(delay).subtract(const Duration(milliseconds: 1));
          expect((await service.resolve(korean('005930'))).englishName, isNull);
          expect(requests, 1);
          now = start.add(delay);
          expect((await service.resolve(apple())).englishName, 'Apple Inc.');
          expect(requests, 2);
        },
        () => MockClient((_) async {
          requests++;
          if (requests > 1) return response([row()]);
          return http.Response('', 429, headers: {'Retry-After': ?header});
        }),
      );
    }
  });

  test('核对同一证券，拒绝模糊结果、错误市场及类型；合并并发并缓存', () async {
    var requests = 0;
    final service = StockNameService();
    await http.runWithClient(
      () async {
        final results = await Future.wait([
          service.resolve(apple()),
          service.resolve(apple()),
        ]);
        expect(requests, 1);
        expect(results.first.originalName, '苹果');
        for (final language in L10n.languages.keys) {
          L10n.applyLanguage(language);
          expect(results.first.name, language == 'zh' ? '苹果' : 'Apple Inc.');
        }
        expect((await service.resolve(apple())).englishName, 'Apple Inc.');
        expect(requests, 1);
      },
      () => MockClient((request) async {
        requests++;
        expect(request.url.queryParameters['q'], 'AAPL');
        expect(request.url.queryParameters['lang'], 'en-US');
        return response([
          row(symbol: 'AAPU'),
          row(exchange: 'NYQ'),
          row(type: 'BOND'),
          row(name: '苹果'),
          row(),
        ]);
      }),
    );
  });

  test('按市场转换代码，港股、A股及类别股不串号', () async {
    for (final (code, market, secid, query, exchange) in [
      ('00700', 'HK', '116.00700', '0700.HK', 'HKG'),
      ('600519', '沪A', '1.600519', '600519.SS', 'SHH'),
      ('000001', '深A', '0.000001', '000001.SZ', 'SHZ'),
      ('BRK.B', 'NYSE', '106.BRK_B', 'BRK-B', 'NYQ'),
      ('7203', 'JPX', '176.7203', '7203.T', 'JPX'),
    ]) {
      await http.runWithClient(
        () async {
          final result = await StockNameService().resolve(
            StockSearchResult(
              code: code,
              name: '来源名称',
              market: market,
              secid: secid,
            ),
          );
          expect(result.code, code);
          expect(result.secid, secid);
          expect(result.englishName, 'Verified name');
        },
        () => MockClient((request) async {
          expect(request.url.queryParameters['q'], query);
          return response([
            row(symbol: query, exchange: exchange, name: 'Verified name'),
          ]);
        }),
      );
    }
  });

  test('无覆盖、空响应、限流、坏响应与断网均保留原名', () async {
    for (final result in [
      http.Response('{}', 200),
      http.Response('{', 200),
      http.Response('', 429),
      http.Response('', 500),
      null,
    ]) {
      var requests = 0;
      final service = StockNameService();
      await http.runWithClient(
        () async {
          L10n.applyLanguage('en');
          expect((await service.resolve(apple())).name, '苹果');
          expect((await service.resolve(apple())).name, '苹果');
          expect(requests, 1);
          expect(
            (await service.resolve(
              StockSearchResult(
                code: '018846',
                name: '基金原名',
                market: '基金',
                secid: '150.018846',
              ),
            )).name,
            '基金原名',
          );
          expect(requests, 1);
        },
        () => MockClient((_) async {
          requests++;
          if (result == null) throw http.ClientException('offline');
          return result;
        }),
      );
    }
  });

  test('中英名称独立持久化，复制与旧备份兼容，自定义名称不替换', () {
    final value = stock(symbol: 'AAPL')
        .copyWith(companyName: '苹果', englishName: 'Apple Inc.');
    L10n.applyLanguage('en');
    final wire = stocksToJson([value]);
    expect(wire.single['companyName'], '苹果');
    expect(wire.single['englishName'], 'Apple Inc.');
    final restored = stocksFromJson(wire).single.copyWith(currentPrice: 123);
    expect(restored.companyName, 'Apple Inc.');
    L10n.applyLanguage('zh');
    expect(restored.companyName, '苹果');
    L10n.applyLanguage('zh_Hant');
    expect(restored.companyName, 'Apple Inc.');
    wire.single.remove('englishName');
    expect(stocksFromJson(wire).single.companyName, '苹果');
    expect(
      restored.copyWith(isCustom: true, companyName: '自定义').companyName,
      '自定义',
    );
  });
}
