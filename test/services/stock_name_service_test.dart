import 'dart:convert';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/stock_search_models.dart';
import 'package:assets/services/stock_name_service.dart';
import 'package:assets/services/serde/converters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/core_fixtures.dart';

void main() {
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
    final value = stock(
      symbol: 'AAPL',
    ).copyWith(companyName: '苹果', englishName: 'Apple Inc.');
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
