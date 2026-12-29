import 'dart:convert';
import 'dart:io';

import 'package:assets/services/asset_history.dart';

import 'package:assets/config/stock_config.dart';
import 'package:assets/models/corporate_action.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/closed_profit.dart';
import 'package:assets/utils/monthly_stock_income.dart';
import 'package:assets/services/historical_stock_closes.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/serde/closed_position.dart';
import 'package:assets/services/serde/reliable_profit_store.dart';
import 'package:assets/services/serde/stock_snapshot.dart';
import 'package:assets/services/stock_close_backfill.dart';
import 'package:assets/utils/market_util.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/core_fixtures.dart';

void main() {
  final day = DateTime.utc(2026, 12, 23, 22, 0, 0, 0, 1);
  final date = closeCalendarDay(day);
  final next = day.add(const Duration(days: 1));
  final purchaseTime = day.subtract(const Duration(days: 2));

  OperationRecord tradeAt(
    DateTime time, {
    double price = 10,
    double shares = 10,
    bool close = false,
    DateTime? executed,
  }) => OperationRecord(
    date: time,
    executedAt: executed,
    description: '',
    type: close ? StockConfig.opSellType : StockConfig.opBuyType,
    action: close ? TradeAction.close : TradeAction.open,
    shares: shares,
    amount: price,
  );

  test('休市登记的平仓沿用前收，节后首日即使单独补算也显示归零', () async {
    final holiday = DateTime.utc(2026, 12, 25, 22);
    final reopen = DateTime.utc(2026, 12, 28, 22);
    final source = StockSnapshot(
      [],
      {},
      {},
      closed: [
        ClosedPosition(
          stock: stock(shares: 0),
          operations: [
            tradeAt(DateTime.utc(2026, 12, 25, 15), close: true, price: 9),
            tradeAt(DateTime.utc(2026, 12, 24, 17)),
          ],
          dividends: [],
        ),
      ],
    );
    Future<ProfitSnapshot> one(DateTime day) async =>
        (await StockCloseBackfill.reconstruct(
          source: source,
          dates: [day],
          savedRates: [],
          loadRates: () async => {},
          loadCloses: (_, days) async {
            expect(days, {'2026-12-25'});
            return (
              prices: {'2026-12-24': (price: 12.0, currency: 'USD')},
              splits: <CorporateAction>[],
              suspensions: <String>{},
            );
          },
        )).single;
    final timeline = ClosedProfitTimeline(source, 'USD');
    expect(timeline.dailyValue(await one(holiday), false), 20);
    final flat = await one(reopen);
    expect(flat.holdingProfit, 0);
    expect(timeline.dailyValue(flat, false), -10);
  });

  test('月末盘后平仓，下一交易日才结转，不重复计入持仓与累计收益', () async {
    final fri = DateTime.utc(2026, 7, 31, 22);
    final mon = DateTime.utc(2026, 8, 3, 22);
    final sale = DateTime.utc(2026, 7, 31, 20, 0, 0, 0, 1);
    final source = StockSnapshot(
      [],
      {},
      {},
      closed: [
        ClosedPosition(
          stock: stock(shares: 0),
          operations: [
            tradeAt(mon, executed: sale, price: 15, close: true),
            tradeAt(DateTime.utc(2026, 7, 31, 20)),
          ],
          dividends: [],
        ),
      ],
    );
    Future<List<ProfitSnapshot>> run(List<DateTime> dates) =>
        StockCloseBackfill.reconstruct(
          source: source,
          dates: dates,
          savedRates: [],
          loadRates: () async => {},
          loadCloses: (_, days) async {
            expect(days, {'2026-07-31'});
            return (
              prices: {'2026-07-31': (price: 12.0, currency: 'USD')},
              splits: <CorporateAction>[],
              suspensions: <String>{},
            );
          },
        );
    final points = await run([fri, mon]);
    expect(points.map((p) => p.holdingProfit), [20, 0]);
    expect((await run([mon])).single.holdingProfit, 0);
    final closed = ClosedProfitTimeline(source, 'USD');
    expect(
      points.map(
        (p) => closed.dailyValue(ProfitSnapshot.fromJson(p.toJson()), false),
      ),
      [20, 50],
    );
    expect(closed.bySession.flatBoundaries(null, fri, false), isEmpty);
    expect(
      closed.dailyValue(
        ProfitSnapshot(time: fri, totalProfit: 0, closingRates: {'USD': 1}),
        false,
      ),
      50,
    );
    final month = monthlyStockIncome(points, source, 'USD', mon).single;
    expect(month.amount, 30);
    // The opening trade at the July close belongs to July. Only the sale rolls over.
    expect(stockIncomeGroups([month]).single.tradeCount, 1);
    expect(month.accounts!.fold<double>(0, (a, b) => a + b.amount), 30);
  });

  test('后台每小时可检查，前台同日一次，两端共用一小时请求间隔', () {
    final local = DateTime(2026, 12, 24, 10);
    final state = {
      'day': '2026-12-24',
      'attemptAt': local.toUtc().toIso8601String(),
    };
    expect(
      IcloudStorage.closeBackfillDue(
        state,
        local.add(const Duration(minutes: 59)),
        hourly: true,
      ),
      isFalse,
    );
    expect(
      IcloudStorage.closeBackfillDue(
        state,
        local.add(const Duration(hours: 1)),
        hourly: true,
      ),
      isTrue,
    );
    expect(
      IcloudStorage.closeBackfillDue(
        state,
        local.add(const Duration(hours: 6)),
        hourly: false,
      ),
      isFalse,
    );
    expect(
      IcloudStorage.closeBackfillDue(
        state,
        DateTime(2026, 12, 25),
        hourly: false,
      ),
      isTrue,
    );
  });

  test('30 天窗口排除未收盘日期、周末及已有记录', () {
    final beforeClose = day.subtract(const Duration(hours: 1));
    final rows = StockCloseBackfill.missingDates(beforeClose, {'2026-12-22'});
    expect(rows.first.isAfter(day.subtract(const Duration(days: 30))), isTrue);
    expect(
      rows.every((d) => d.isBefore(beforeClose) && d.weekday <= 5),
      isTrue,
    );
    expect(rows.map(closeCalendarDay), isNot(contains('2026-12-22')));
    expect(rows.map(closeCalendarDay), isNot(contains(date)));
    expect(
      StockCloseBackfill.missingDates(
        day.add(const Duration(hours: 1)),
        {},
      ).last,
      day,
    );
  });

  test('提前收盘基准按实际收盘回放，忽略当日收盘后的加仓', () async {
    final close = DateTime.utc(2026, 12, 24, 18);
    final a = stock();
    final acquired = stock(symbol: 'NEW');
    final source = StockSnapshot(
      [a, acquired],
      {
        a.positionKey: [
          tradeAt(close.add(const Duration(minutes: 1)), price: 12),
          tradeAt(close.subtract(const Duration(days: 1))),
        ],
        acquired.positionKey: [tradeAt(close.add(const Duration(hours: 1)))],
      },
      {},
    );
    final rows = await StockCloseBackfill.reconstruct(
      source: source,
      dates: [next],
      loadCloses: (stock, days) async {
        expect(stock.securityKey, a.securityKey);
        expect(days, {'2026-12-24'});
        return (
          prices: {'2026-12-24': (price: 14.0, currency: 'USD')},
          suspensions: <String>{},
          splits: <CorporateAction>[],
        );
      },
      loadRates: () async => {},
      savedRates: [],
    );
    expect(rows.single.totalProfit, 40);
  });

  test('总览补算不借用午夜后的行情，实测优先且估算不写入同步文件', () async {
    final now = DateTime(2026, 12, 24, 9);
    final position = stock(value: 15);
    PortfolioDay snapshot(DateTime at) => PortfolioDay.capture(
      assets: [],
      categories: [],
      stocks: [position],
      cryptoUsd: 0,
      now: at,
      rates: {'USD': 1},
    )!;
    final today = snapshot(now);
    final cutoff = StockCloseBackfill.overviewCutoffs(now, [today]);
    expect(cutoff.length, 29);
    final yesterday = DateTime(2026, 12, 23);
    expect(cutoff[yesterday]!.isBefore(DateTime(2026, 12, 24)), isTrue);
    expect(cutoff[yesterday]!.hour, 22);
    final prior = snapshot(yesterday);
    expect(
      StockCloseBackfill.overviewCutoffs(now, [
        prior,
        today,
      ]).containsKey(yesterday),
      isFalse,
    );
    PortfolioDay? estimate;
    await StockCloseBackfill.reconstruct(
      source: StockSnapshot(
        [position],
        {
          position.positionKey: [tradeAt(purchaseTime)],
        },
        {},
      ),
      dates: [day],
      savedRates: [],
      loadRates: () async => {},
      loadCloses: (_, _) async => (
        prices: {date: (price: 12.0, currency: 'USD')},
        splits: <CorporateAction>[],
        suspensions: <String>{},
      ),
      onValuation: (time, buckets, fx) {
        estimate = PortfolioDay.stockEstimate(yesterday, time, buckets, fx);
      },
    );
    expect(estimate!.total('USD'), 120);
    expect(estimate!.toJson, throwsStateError);
    expect(
      today
          .comparison([estimate!], 'USD', includeCrypto: false)!
          .base
          .estimated,
      isTrue,
    );
    expect(
      today.comparison([estimate!, prior], 'USD', includeCrypto: false)!.base,
      prior,
    );
    expect(
      today.comparison([prior, estimate!], 'USD', includeCrypto: false)!.base,
      prior,
    );
  });

  test('回放多账户、已平仓周期、实际交易时间、股息及历史汇率', () async {
    final a = stock(symbol: 'ABC', currency: 'HKD').openIn('one');
    final b = stock(symbol: 'ABC', currency: 'HKD').openIn('two');
    final sold = stock(symbol: 'DEF', shares: 0);
    final source = StockSnapshot(
      [a, b],
      {
        a.positionKey: [tradeAt(purchaseTime)],
        b.positionKey: [tradeAt(next, price: 20, executed: purchaseTime)],
      },
      {
        a.positionKey: [
          DividendRecord(
            date: day,
            amount: 0,
            shares: 0,
            receivedAmount: 8,
            currency: 'HKD',
          ),
          DividendRecord(
            date: next,
            amount: 0,
            shares: 0,
            receivedAmount: 80,
            currency: 'HKD',
          ),
        ],
      },
      closed: [
        ClosedPosition(
          stock: sold,
          operations: [
            tradeAt(DateTime.utc(2026, 12, 24, 18), close: true),
            tradeAt(purchaseTime),
          ],
          dividends: [],
        ),
      ],
    );
    final requests = <String>[];
    final points = await StockCloseBackfill.reconstruct(
      source: source,
      dates: [day, next],
      savedRates: [],
      loadRates: () async => {
        date: {'HKD': 8},
        closeCalendarDay(next): {'HKD': 8},
      },
      loadCloses: (stock, days) async {
        requests.add(stock.symbol);
        return (
          prices: {
            for (final key in days)
              key: (
                price: stock.symbol == 'ABC' ? 24.0 : 12.0,
                currency: stock.currency,
              ),
          },
          suspensions: <String>{},
          splits: <CorporateAction>[],
        );
      },
    );
    expect(requests, unorderedEquals(['ABC', 'DEF']));
    for (final p in points) {
      final restored = ProfitSnapshot.fromJson(
        jsonDecode(jsonEncode(p.toJson())),
      );
      expect(restored.cycleProfits, p.cycleProfits);
      expect(
        restored.cycleProfits!.values.reduce((a, b) => a + b),
        closeTo(p.holdingProfit!, 1e-6),
      );
    }
    expect(points.map((x) => x.holdingProfit), [42.5, 22.5]);
    expect(points.map((x) => x.holdingDividends), [1, 11]);
    expect(points.every((x) => x.closeBackfilled), isTrue);
  });

  test('按币种补缺，优先历史汇率，多日及股息共用一次当前汇率', () async {
    final a = stock(symbol: 'ABC', currency: 'HKD');
    var calls = 0;
    final rows = await StockCloseBackfill.reconstruct(
      source: StockSnapshot(
        [a],
        {
          a.positionKey: [tradeAt(purchaseTime)],
        },
        {
          a.positionKey: [
            DividendRecord(
              date: day,
              amount: 0,
              shares: 0,
              receivedAmount: 6,
              currency: 'CNY',
            ),
          ],
        },
      ),
      dates: [day, next],
      savedRates: [],
      loadRates: () async => {
        date: {'HKD': 8},
      },
      loadCurrentRates: () async {
        calls++;
        return {'HKD': 7, 'CNY': 6, 'GBX': 125};
      },
      loadCloses: (_, days) async => (
        prices: {for (final d in days) d: (price: 24.0, currency: 'HKD')},
        suspensions: <String>{},
        splits: <CorporateAction>[],
      ),
    );
    expect(calls, 1);
    expect(rows.map((p) => p.holdingProfit), [17.5, 20]);
    expect(rows.map((p) => p.holdingDividends), [1, 1]);
    expect(rows.first.closingRates, {'USD': 1, 'HKD': 8, 'CNY': 6});
    expect(rows.last.closingRates, {'USD': 1, 'HKD': 7, 'CNY': 6});
  });

  test('缺汇率、缺行情、自定义价格和未确认拆股均保留缺口', () async {
    final a = stock(symbol: 'ABC', currency: 'HKD');
    final split = CorporateAction(
      security: a.securityKey,
      day: date,
      zone: 'Asia/Hong_Kong',
      numerator: 2,
      denominator: 1,
      source: 'test',
      sourceUrl: 'https://example.com/split',
    );
    for (final skip in ['fx', 'quote', 'custom', 'split']) {
      final source = StockSnapshot(
        [a.copyWith(isCustom: skip == 'custom')],
        {
          a.positionKey: [tradeAt(purchaseTime)],
        },
        {},
      );
      final rows = await StockCloseBackfill.reconstruct(
        source: source,
        dates: [day],
        savedRates: [],
        loadRates: () async => skip == 'fx'
            ? {}
            : {
                date: {'HKD': 8},
              },
        loadCloses: (_, _) async => (
          prices: {if (skip != 'quote') date: (price: 24.0, currency: 'HKD')},
          suspensions: <String>{},
          splits: [if (skip == 'split') split],
        ),
      );
      expect(rows, isEmpty, reason: skip);
    }
  });

  test('所有上市市场都有时区，港日英韩以及美国股票使用对应代码', () {
    for (final market in MarketUtil.searchMarkets) {
      expect(
        HistoricalStockCloses.exchangeZone(
          stock().copyWith(marketType: market),
        ),
        isNotNull,
        reason: market,
      );
    }
    expect(
      HistoricalStockCloses.yahooSymbols(
        stock(symbol: '00700').copyWith(marketType: 'HK'),
      ),
      ['0700.HK'],
    );
    expect(
      HistoricalStockCloses.yahooSymbols(
        stock(symbol: '7203').copyWith(marketType: 'JPX'),
      ),
      ['7203.T'],
    );
    expect(
      HistoricalStockCloses.yahooSymbols(
        stock(symbol: '005930').copyWith(marketType: 'KRX'),
      ),
      ['005930.KS', '005930.KQ'],
    );
    expect(
      HistoricalStockCloses.yahooSymbols(
        stock(symbol: 'BRK.B').copyWith(marketType: 'NYSE'),
      ),
      ['BRK-B'],
    );
    expect(
      HistoricalStockCloses.yahooSymbols(
        stock(symbol: 'HSBA').copyWith(marketType: 'LSE'),
      ),
      ['HSBA.L'],
    );
  });

  test('三家历史数据源回退，Yahoo 不重复计入股息且还原拆股前价格', () async {
    final a = stock(symbol: 'TEST')
        .copyWith(marketType: 'NASDAQ', secid: '105.TEST');
    const prior = '2026-12-22';
    final splitAt =
        day.subtract(const Duration(hours: 7)).millisecondsSinceEpoch ~/ 1000;
    final priorAt = splitAt - 86400;
    final yahooPayload = jsonEncode({
      'chart': {
        'result': [
          {
            'meta': {
              'symbol': 'TEST',
              'currency': 'USD',
              'exchangeTimezoneName': 'America/New_York',
            },
            'timestamp': [priorAt, splitAt],
            'indicators': {
              'quote': [
                {
                  'close': [50, 52],
                },
              ],
              'adjclose': [
                {
                  'adjclose': [4, 5],
                },
              ],
            },
            'events': {
              'splits': {
                '1': {'date': splitAt, 'numerator': 2, 'denominator': 1},
              },
            },
          },
        ],
      },
    });
    for (final source in ['Yahoo', 'EastMoney', 'Tencent']) {
      final hosts = <String>[];
      final client = MockClient((r) async {
        hosts.add(r.url.host);
        if (r.url.host == 'query1.finance.yahoo.com') {
          return source == 'Yahoo'
              ? http.Response(yahooPayload, 200)
              : http.Response('{}', 503);
        }
        if (r.url.host == 'push2his.eastmoney.com') {
          expect(r.url.queryParameters['fqt'], '0');
          return source == 'EastMoney'
              ? http.Response(
                  '{"data":{"code":"TEST","market":105,"klines":["$date,50,52"]}}',
                  200,
                )
              : http.Response('{}', 503);
        }
        expect(r.url.queryParameters['param'], startsWith('usTEST.OQ,day,'));
        return http.Response(
          '{"data":{"usTEST.OQ":{"day":[["$date",50,52,54,48,1000]]}}}',
          200,
        );
      });
      final output = await HistoricalStockCloses(client).load(
        a,
        from: purchaseTime.subtract(const Duration(days: 4)),
        now: next,
        days: {date, if (source == 'Yahoo') prior},
      );
      expect(output.prices[date], (price: 52.0, currency: 'USD'));
      expect(
        hosts.length,
        ['Yahoo', 'EastMoney', 'Tencent'].indexOf(source) + 1,
      );
      if (source == 'Yahoo') {
        expect(output.prices[prior]?.price, 100);
        expect(output.splits.single.factor, 2);
      }
    }
  });

  test('单轮限流后不重试同一历史源，截止后不发新请求', () async {
    final a = stock(symbol: 'TEST')
        .copyWith(marketType: 'NASDAQ', secid: '105.TEST');
    var yahoo = 0;
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      if (request.url.host == 'query1.finance.yahoo.com') {
        yahoo++;
        return http.Response('{}', 429);
      }
      return http.Response('{}', 404);
    });
    final provider = HistoricalStockCloses(client);
    for (var i = 0; i < 2; i++) {
      await provider.load(a, from: purchaseTime, now: next, days: {date});
    }
    expect(yahoo, 1);
    final before = requests;
    await HistoricalStockCloses(
      client,
      deadline: DateTime.now().subtract(const Duration(seconds: 1)),
    ).load(a, from: purchaseTime, now: next, days: {date});
    expect(requests, before);
  });

  test('平仓日持仓归零不请求已卖股票的收盘价，空仓不重复生成零点', () async {
    final sold = stock(symbol: 'EXIT', shares: 0);
    final source = StockSnapshot(
      [],
      {},
      {},
      closed: [
        ClosedPosition(
          stock: sold,
          operations: [
            tradeAt(DateTime.utc(2026, 12, 23, 21), close: true),
            tradeAt(purchaseTime),
          ],
          dividends: [],
        ),
      ],
    );
    final rows = await StockCloseBackfill.reconstruct(
      source: source,
      dates: [day, next],
      savedRates: [],
      loadCloses: (_, _) async => fail('fully closed'),
      loadRates: () async => fail('no exposure'),
    );
    expect(rows.single.time, day);
    expect(rows.single.holdingProfit, 0);
    expect(rows.single.cycleProfits, isEmpty);
  });

  test('手动补算区分无持仓、市场休市及多只股票缺价，不写入部分估值', () async {
    final stocks = [
      for (final code in ['ABC', 'XYZ'])
        stock(symbol: code).copyWith(marketType: 'NASDAQ'),
    ];
    final details = BackfillDetails();
    final holiday = next.add(const Duration(days: 1));
    final result = await StockCloseBackfill.reconstruct(
      details: details,
      source: StockSnapshot(stocks, {
        for (final s in stocks) s.positionKey: [tradeAt(purchaseTime)],
      }, {}),
      dates: [day.subtract(const Duration(days: 7)), day, next, holiday],
      loadCloses: (stock, days) async => (
        prices: {date: (price: 14.0, currency: 'USD')},
        suspensions: <String>{},
        splits: <CorporateAction>[],
      ),
      loadRates: () async => {},
      savedRates: [],
    );
    expect(result.single.time, day);
    expect(details.noPosition, 1);
    expect(details.issues[BackfillIssue.closed], {
      holiday: {'ABC', 'XYZ'},
    });
    expect(details.issues[BackfillIssue.missingPrice], {
      next: {'ABC', 'XYZ'},
    });
  });

  test('补算写入幂等，收盘跨设备合并优先，不改日内或基线', () async {
    final root = Directory.systemTemp.createTempSync('close-backfill-');
    addTearDown(() => root.delete(recursive: true));
    final cloud = Directory('${root.path}/cloud')..createSync();
    final a = ReliableProfitStore('${root.path}/a');
    final b = ReliableProfitStore('${root.path}/b');
    final reconstructed = ProfitSnapshot(
      time: day,
      totalProfit: 10,
      holdingProfit: 11,
      holdingDividends: 1,
      closingRates: {'USD': 1},
    );
    final real = ProfitSnapshot(
      time: day.subtract(const Duration(minutes: 20)),
      totalProfit: 99,
    );
    expect(
      await a.insertBackfills(
        [reconstructed],
        now: next,
        isCurrent: () => false,
      ),
      0,
    );
    expect(
      await a.insertBackfills([reconstructed], now: day, isCurrent: () => true),
      0,
    );
    expect(
      await a.insertBackfills(
        [reconstructed],
        now: next,
        isCurrent: () => true,
      ),
      1,
    );
    expect(
      await a.insertBackfills(
        [reconstructed],
        now: next,
        isCurrent: () => true,
      ),
      0,
    );
    await b.saveHistory('intraday', [real]);
    expect(await b.occupiedDays(), isEmpty);

    // A legacy daily point arriving from another device is still preserved.
    await b.saveHistory('daily', [real]);
    expect(await b.occupiedDays(), isEmpty);
    a.cloudDirectory = b.cloudDirectory = cloud.path;
    await a.synchronize();
    await b.synchronize();
    final visible = await a.readHistory('daily');
    expect(visible.single.totalProfit, 10);
    expect(visible.single.closeBackfilled, isTrue);
    expect(await b.occupiedDays(), {date});
    await a.saveHistory('daily', visible);
    expect((await b.exportData(portable: true))['daily'], hasLength(2));
    expect((await a.readHistory('intraday')).single.totalProfit, 99);
    expect((await a.exportData(portable: true))['intraday'], isEmpty);
    expect(await a.readBaseline(), isNull);
  });
  test('两个离线补算合并为一个标记点，无需解决同步冲突', () async {
    final root = Directory.systemTemp.createTempSync('close-multi-device-');
    addTearDown(() => root.delete(recursive: true));
    final cloud = Directory('${root.path}/cloud')..createSync();
    final a = ReliableProfitStore('${root.path}/a');
    final b = ReliableProfitStore('${root.path}/b');
    for (final (store, value) in [(a, 10.0), (b, 10.05)]) {
      expect(
        await store.insertBackfills(
          [
            ProfitSnapshot(
              time: day,
              totalProfit: value,
              holdingProfit: value,
              holdingDividends: 0,
              closingRates: {'USD': 1},
            ),
          ],
          now: next,
          isCurrent: () => true,
        ),
        1,
      );
    }
    a.cloudDirectory = b.cloudDirectory = cloud.path;
    await a.synchronize();
    await b.synchronize();
    final left = (await a.readHistory('daily')).single;
    final right = (await b.readHistory('daily')).single;
    expect(left.closeBackfilled, isTrue);
    expect(left.toJson(), right.toJson());
    expect(await b.conflicts(unresolvedOnly: true), isEmpty);
  });
}
