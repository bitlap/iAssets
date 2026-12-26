import 'dart:convert';

import 'package:assets/models/corporate_action.dart';
import 'package:assets/services/historical_stock_closes.dart';
import 'package:assets/utils/market_util.dart';
import 'package:assets/utils/exchange_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/core_fixtures.dart';

void main() {
  test('各交易所按当地日期、夏冬令时及特殊时段截断', () {
    for (final (zone, day, hm) in [
      ('America/New_York', '03-06', '21:00'),
      ('America/New_York', '03-09', '20:00'),
      ('America/New_York', '10-30', '20:00'),
      ('America/New_York', '11-02', '21:00'),
      ('America/New_York', '11-27', '18:00'),
      ('America/New_York', '11-26', null),
      ('Asia/Shanghai', '09-30', '07:00'),
      ('Asia/Shanghai', '10-05', null),
      ('Asia/Hong_Kong', '02-16', '04:00'),
      ('Asia/Hong_Kong', '02-17', null),
      ('Asia/Hong_Kong', '02-20', '08:00'),
      ('Asia/Hong_Kong', '12-31', '04:00'),
      ('Europe/London', '03-27', '16:30'),
      ('Europe/London', '03-30', '15:30'),
      ('Europe/London', '12-24', '12:30'),
      ('Europe/London', '12-28', null),
      ('Asia/Tokyo', '11-02', '06:30'),
      ('Asia/Seoul', '11-02', '06:30'),
      ('Asia/Seoul', '11-19', '07:30'),
    ]) {
      final t = '2026-$day';
      expect(
        ExchangeSession.closeOn(zone, DateTime.parse('${t}T00:00Z')),
        hm == null ? null : DateTime.parse('${t}T${hm}Z'),
        reason: '$zone $day',
      );
    }
    expect(
      ExchangeSession.boundary(
        'Asia/Shanghai',
        DateTime.utc(2026, 9, 30, 7, 1),
        forward: true,
      ),
      DateTime.utc(2026, 10, 8, 7),
    );
    expect(
      ExchangeSession.boundary(
        'Asia/Hong_Kong',
        DateTime.utc(2026, 2, 19, 22),
        forward: false,
      ),
      DateTime.utc(2026, 2, 16, 4),
    );
  });

  const quote = (price: 23.0, currency: 'USD');
  HistoricalCloses history(
    String day, {
    Set<String> halted = const {},
    List<CorporateAction> splits = const [],
  }) => (prices: {day: quote}, suspensions: halted, splits: splits);

  test('部分日期缺价时逐源补齐，保留已有价格，全部来源都缺才留空', () async {
    final asset = stock().copyWith(marketType: 'NASDAQ');
    final hits = <String>[];
    final provider = HistoricalStockCloses(
      MockClient((r) async {
        final host = r.url.host;
        hits.add(host);
        if (host == 'push2his.eastmoney.com') {
          return http.Response(
            '{"data":{"code":"TEST","market":105,"klines":["2026-12-21,12,55","2026-12-22,12,13"]}}',
            200,
          );
        }
        if (host == 'web.ifzq.gtimg.cn') {
          final symbol = r.url.queryParameters['param']!.split(',').first;
          return http.Response(
            jsonEncode({
              'data': {
                symbol: {
                  'day': [
                    ['2026-12-23', 12, 14],
                  ],
                },
              },
            }),
            200,
          );
        }
        final main = host.startsWith('query1.');
        return http.Response(
          jsonEncode({
            'chart': {
              'result': [
                {
                  'meta': {
                    'symbol': 'TEST',
                    'currency': 'USD',
                    'exchangeTimezoneName': 'America/New_York',
                  },
                  'timestamp': [
                    DateTime.utc(
                          2026,
                          12,
                          main ? 21 : 24,
                          17,
                        ).millisecondsSinceEpoch ~/
                        1000,
                  ],
                  'indicators': {
                    'quote': [
                      {
                        'close': [main ? 12 : 15],
                      },
                    ],
                  },
                },
              ],
            },
          }),
          200,
        );
      }),
    );
    final result = await provider.load(
      asset,
      from: DateTime.utc(2026, 12, 18),
      now: DateTime.utc(2026, 12, 29),
      days: {
        for (final d in [21, 22, 23, 24, 28]) '2026-12-$d',
      },
    );
    expect(hits.first, 'query1.finance.yahoo.com');
    expect(hits.last, 'query2.finance.yahoo.com');
    expect(
      [
        for (final d in [21, 22, 23, 24, 28])
          HistoricalStockCloses.resolve(asset, result, '2026-12-$d')?.price,
      ],
      [12, 13, 14, 15, null],
    );
  });

  test('停牌前有行情但缺最后交易日时继续查腾讯', () async {
    final asset = stock().copyWith(marketType: 'NASDAQ');
    final provider = HistoricalStockCloses(
      MockClient((r) async {
        if (r.url.host == 'push2his.eastmoney.com') {
          final row = r.url.queryParameters['end'] == '20261222'
              ? '2026-12-21,12,13'
              : '2026-12-23,-,SUSPENDED';
          return http.Response(
            jsonEncode({
              'data': {
                'code': 'TEST',
                'market': 105,
                'klines': [row],
              },
            }),
            200,
          );
        }
        if (r.url.host == 'web.ifzq.gtimg.cn' &&
            r.url.queryParameters['param']!.contains('2026-12-22,')) {
          return http.Response(
            '{"data":{"usTEST.OQ":{"day":[["2026-12-22",13,14]]}}}',
            200,
          );
        }
        return http.Response('', 503);
      }),
    );
    final result = await provider.load(
      asset,
      from: DateTime.utc(2026, 12, 23),
      now: DateTime.utc(2026, 12, 24),
      days: {'2026-12-23'},
    );
    expect(
      HistoricalStockCloses.resolve(asset, result, '2026-12-23')?.price,
      14,
    );
  });

  test('London backup verifies symbol, timezone and pence', () async {
    final asset = stock(
      symbol: 'ABC',
      currency: 'GBP',
    ).copyWith(marketType: 'LSE', secid: '155.ABC');
    final at = DateTime.utc(2026, 12, 24, 10);
    final client = MockClient((r) async {
      if (r.url.host == 'query1.finance.yahoo.com') {
        return http.Response('', 503);
      }
      expect(r.url.host, 'query2.finance.yahoo.com');
      return http.Response(
        jsonEncode({
          'chart': {
            'result': [
              {
                'meta': {
                  'symbol': 'ABC.L',
                  'currency': 'GBp',
                  'exchangeTimezoneName': 'Europe/London',
                },
                'timestamp': [at.millisecondsSinceEpoch ~/ 1000],
                'indicators': {
                  'quote': [
                    {
                      'close': [205],
                    },
                  ],
                },
              },
            ],
          },
        }),
        200,
      );
    });
    final history = await HistoricalStockCloses(client).load(
      asset,
      from: at,
      now: DateTime.utc(2026, 12, 29),
      days: {'2026-12-28'},
    );
    expect(HistoricalStockCloses.resolve(asset, history, '2026-12-28'), (
      price: 205.0,
      currency: 'GBp',
    ));
  });

  for (final market in MarketUtil.searchMarkets) {
    test(
      '$market uses its own holiday calendar and requires a complete halt chain',
      () {
        final asset = stock().copyWith(marketType: market);
        final (prior, holiday) = switch (HistoricalStockCloses.exchangeZone(
          asset,
        )) {
          'America/New_York' => ('2026-11-25', '2026-11-26'),
          'Asia/Shanghai' => ('2026-02-13', '2026-02-23'),
          'Asia/Hong_Kong' => ('2026-04-02', '2026-04-07'),
          'Asia/Tokyo' => ('2026-09-18', '2026-09-23'),
          'Asia/Seoul' => ('2026-07-16', '2026-07-17'),
          'Europe/London' => ('2026-12-24', '2026-12-28'),
          _ => throw StateError(market),
        };
        final resolve = HistoricalStockCloses.resolve;
        expect(resolve(asset, history(prior), holiday), quote);
        expect(
          resolve(
            asset,
            history('2026-12-21', halted: {'2026-12-22', '2026-12-23'}),
            '2026-12-23',
          ),
          quote,
        );
        expect(
          resolve(
            asset,
            history('2026-12-21', halted: {'2026-12-23'}),
            '2026-12-23',
          ),
          isNull,
        );
        expect(resolve(asset, history('2026-12-24'), '2026-12-23'), isNull);
        expect(resolve(asset, history('2026-12-23'), '2026-12-24'), isNull);
      },
    );
  }
  test('no carry across a split or unknown market', () {
    final us = stock();
    final data = history(
      '2026-12-23',
      halted: {'2026-12-24'},
      splits: [
        CorporateAction(
          security: us.securityKey,
          day: '2026-12-24',
          zone: 'America/New_York',
          numerator: 2,
          denominator: 1,
          source: 'test',
          sourceUrl: 'https://example.com/split',
        ),
      ],
    );
    expect(HistoricalStockCloses.resolve(us, data, '2026-12-24'), isNull);
    expect(
      HistoricalStockCloses.resolve(
        stock(custom: true),
        history('2026-12-24'),
        '2026-12-25',
      ),
      isNull,
    );
  });

  for (final provider in ['Yahoo', 'EastMoney', 'Tencent', 'no evidence']) {
    test(
      '$provider distinguishes a dated suspension from a missing bar',
      () async {
        final asset = stock().copyWith(marketType: 'NASDAQ');
        final first = DateTime.utc(2026, 12, 22, 18);
        final date = first.add(const Duration(days: 1));
        final client = MockClient((r) async {
          if (r.url.host == 'query1.finance.yahoo.com') {
            return http.Response(
              jsonEncode({
                'chart': {
                  'result': [
                    {
                      'meta': {
                        'symbol': 'TEST',
                        'currency': 'USD',
                        'exchangeTimezoneName': 'America/New_York',
                      },
                      'timestamp': [
                        first.millisecondsSinceEpoch ~/ 1000,
                        date.millisecondsSinceEpoch ~/ 1000,
                      ],
                      'indicators': {
                        'quote': [
                          {
                            'close': [
                              23,
                              provider == 'Yahoo' ? 'SUSPENDED' : null,
                            ],
                            'volume': [100, 0],
                          },
                        ],
                      },
                    },
                  ],
                },
              }),
              200,
            );
          }
          if (r.url.host == 'push2his.eastmoney.com' &&
              provider == 'EastMoney') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'data': {
                    'code': 'TEST',
                    'market': 105,
                    'klines': ['2026-12-23,-,停牌,-,-,0'],
                  },
                }),
              ),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (r.url.host == 'web.ifzq.gtimg.cn' && provider == 'Tencent') {
            return http.Response(
              jsonEncode({
                'data': {
                  'usTEST.OQ': {
                    'day': [
                      ['2026-12-23', 0, 'SUSPENDED'],
                    ],
                  },
                },
              }),
              200,
            );
          }
          return http.Response('', 503);
        });
        final result = await HistoricalStockCloses(client).load(
          asset,
          from: first,
          now: date.add(const Duration(days: 1)),
          days: {'2026-12-23'},
        );
        expect(
          HistoricalStockCloses.resolve(asset, result, '2026-12-23'),
          provider == 'no evidence' ? isNull : quote,
        );
        expect(result.prices.containsKey('2026-12-23'), isFalse);
      },
    );
  }

  test(
    'full-day dated suspension notices require matching market and time',
    () async {
      final asset = stock(
        symbol: '600001',
        currency: 'CNY',
      ).copyWith(marketType: '沪A', secid: '1.600001');
      for (final (code, start, end, valid) in [
        ('600001.SH', '09:30:00', '15:00:00', true),
        ('600001.SZ', '09:30:00', '15:00:00', false),
        ('600001.SH', '10:00:00', '15:00:00', false),
        ('600001.SH', '09:30:00', '10:00:00', false),
      ]) {
        final client = MockClient((r) async {
          if (r.url.host == 'push2his.eastmoney.com') {
            return http.Response(
              '{"data":{"code":"600001","market":1,"klines":["2026-12-21,12,14"]}}',
              200,
            );
          }
          if (r.url.host == 'datacenter-web.eastmoney.com') {
            return http.Response(
              jsonEncode({
                'success': true,
                'result': {
                  'data': [
                    {
                      'SECUCODE': code,
                      'SUSPEND_START_TIME': '2026-12-22 $start',
                      'SUSPEND_END_TIME': '2026-12-23 $end',
                    },
                  ],
                },
              }),
              200,
            );
          }
          return http.Response('', 503);
        });
        final result = await HistoricalStockCloses(client).load(
          asset,
          from: DateTime.utc(2026, 12, 21),
          now: DateTime.utc(2026, 12, 24),
          days: {'2026-12-23'},
        );
        expect(
          HistoricalStockCloses.resolve(asset, result, '2026-12-23')?.price,
          valid ? 14 : null,
        );
      }
    },
  );
}
