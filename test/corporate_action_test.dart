import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/models/corporate_action.dart';
import 'package:assets/models/dividend_announcement.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/corporate_action_service.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/stock_data_manager.dart';
import 'package:assets/services/serde/reliable_stock_store.dart';
import 'package:assets/services/serde/converters.dart';
import 'package:assets/services/serde/stock_snapshot.dart';
import 'package:assets/utils/corporate_action_policy.dart';
import 'package:assets/utils/dividend_analysis.dart';
import 'package:assets/utils/stock_calculator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/core_fixtures.dart';

CorporateAction event({
  double numerator = 2,
  double denominator = 1,
  String day = '2026-06-01',
  String symbol = 'TEST',
}) => CorporateAction(
  security: '${stock(symbol: symbol).marketType}/$symbol/105.$symbol',
  day: day,
  zone: 'America/New_York',
  numerator: numerator,
  denominator: denominator,
  source: 'Yahoo Finance',
  sourceUrl: 'https://finance.yahoo.com/quote/$symbol/history/',
);
OperationRecord apply(CorporateAction e, {bool applied = true}) =>
    CorporateActionPolicy.resolution(
      e,
      applied: applied,
      now: DateTime.utc(2026, 12, 14),
    );

class _DueSplitService extends CorporateActionService {
  int requests = 0;
  _DueSplitService() : super(clock: () => DateTime.utc(2026, 12, 17));
  @override
  Future<CorporateActionResult> fetch(
    StockModel stock, {
    bool force = false,
  }) async {
    requests++;
    return CorporateActionResult([event()]);
  }
}

void main() {
  test('公司行动核验不能跨开盘、倒退或超过六小时', () {
    final now = DateTime.utc(2026, 12, 28, 14, 31);
    bool valid(DateTime checked) =>
        CorporateActionService.verificationCurrent(stock(), checked, now);
    expect(valid(now.subtract(const Duration(minutes: 2))), isFalse);
    expect(
      StockDataManager.marketOpenedSince(
        [stock()],
        now.subtract(const Duration(minutes: 2)),
        now,
      ),
      isTrue,
    );
    expect(
      StockDataManager.marketOpenedSince(
        [stock()],
        now.subtract(const Duration(seconds: 30)),
        now,
      ),
      isFalse,
    );
    expect(valid(now.subtract(const Duration(seconds: 30))), isTrue);
    expect(valid(now.add(const Duration(seconds: 1))), isFalse);
    expect(
      CorporateActionService.verificationCurrent(
        stock(),
        now,
        now.add(const Duration(hours: 6)),
      ),
      isFalse,
    );
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  test('US calendar outage permits verified current history only, including two accounts and fractional shares', () async {
    final now = DateTime.utc(2026, 12, 28, 16);
    var stamp = now;
    var calls = 0, calendarCalls = 0;
    final service = CorporateActionService(
      clock: () => now,
      client: MockClient((req) async {
        if (req.url.host == 'api.nasdaq.com') {
          calendarCalls++;
          return http.Response('timeout', 503);
        }
        calls++;
        final seconds = stamp.millisecondsSinceEpoch ~/ 1000;
        return http.Response(
          jsonEncode({
            'chart': {
              'result': [
                {
                  'meta': {
                    'symbol': 'TEST',
                    'exchangeTimezoneName': 'America/New_York',
                    'regularMarketTime': seconds,
                  },
                  'timestamp': [seconds],
                },
              ],
            },
          }),
          200,
        );
      }),
    );
    addTearDown(service.dispose);
    final first = stock(shares: 0.0184), second = first.openIn('Broker');
    final positions = [first, second];
    expect(
      await service.performanceStatus(positions, {}),
      CorporatePerformanceStatus.ready,
    );
    expect(calls, 1);
    stamp = now.subtract(const Duration(days: 3));
    expect(
      await service.performanceStatus(positions, {}),
      CorporatePerformanceStatus.unavailable,
    );
    expect(calendarCalls, 1);
    expect(
      const CorporateActionResult([], partial: true).canVerifyHistory,
      isFalse,
    );
  });

  test('同一拆股逐账户确认，全部处理后才能继续记录收益', () async {
    final first = stock(), other = stock().openIn('IBKR');
    final service = _DueSplitService();
    addTearDown(service.dispose);
    final rows = {
      first.positionKey: [apply(event()), trade()],
      other.positionKey: [trade()],
    };
    expect(await service.canRecordPerformance([first, other], rows), isFalse);
    expect(service.requests, 1);
    rows[other.positionKey]!.insert(0, apply(event()));
    final data = StockSnapshot([first, other], rows, {}).entities;
    final recovered = StockSnapshot.fromEntities(data).recalculated;
    expect(recovered.stocks.map((s) => s.shares), [20, 20]);
    expect(
      await service.canRecordPerformance(
        recovered.stocks,
        recovered.operations,
      ),
      isTrue,
    );
    expect(service.requests, 2);
  });
  test('split/reverse preserve cost and real cash flows, later trades use new units', () {
    final buy = trade(shares: 100, price: 10);
    final sell = trade(
      type: StockConfig.opSellType,
      shares: 50,
      price: 6,
    ).copyWith(date: DateTime.utc(2026, 7, 1));
    final stats = StockCalculator.calculateRecordStats([
      sell,
      apply(event()),
      buy,
    ]);
    expect(stats.currentShares, 150);
    expect(stats.netCost, 700);
    expect(stats.totalBuyAmount, 1000);
    expect(stats.totalSellAmount, 300);
    expect(stats.profitAdjustment, 0);
    expect(stats.buyCount, 1);
    expect(stats.sellCount, 1);
    final reverse = StockCalculator.calculateRecordStats([
      apply(event(numerator: 1, denominator: 10)),
      buy,
    ]);
    expect(reverse.currentShares, 10);
    expect(reverse.netCost, 1000);
    final later = trade(
      shares: 20,
      price: 5,
    ).copyWith(date: DateTime.utc(2026, 7, 1));
    expect(
      StockCalculator.calculateRecordStats([later, apply(event()), buy])
          .currentShares,
      220,
    );
  });
  test('replay is chronological, repeated event does not multiply twice', () {
    final a = apply(event());
    final b = apply(event(numerator: 1, denominator: 4, day: '2026-07-01'));
    expect(
      StockCalculator.calculateRecordStats([b, a, trade(shares: 100), a])
          .currentShares,
      50,
    );
    final sameInstant = trade(shares: 5).copyWith(date: a.date);
    expect(
      StockCalculator.calculateRecordStats([trade(shares: 10), sameInstant, a])
          .currentShares,
      25,
    );
  });
  test('only pre-effective holders are reminded; corrected histories require review', () {
    final e = event();
    final buy = trade();
    expect(CorporateActionPolicy.pending(stock(), [buy], [e]), [e]);
    final after = buy.copyWith(date: DateTime.utc(2026, 7, 1));
    expect(CorporateActionPolicy.pending(stock(), [after], [e]), isEmpty);
    expect(
      CorporateActionPolicy.pending(
        stock(),
        [buy, apply(e, applied: false)],
        [e],
      ),
      isEmpty,
    );
    final correction = OperationRecord(
      date: DateTime.utc(2026, 7, 1),
      type: 'positionAdjustment',
      description: '',
      amount: 0,
      shares: 0,
      adjustment: const PositionAdjustment(
        beforeShares: 10,
        beforeCost: 100,
        shares: 20,
        cost: 100,
        referencePrice: 5,
      ),
    );
    expect(
      CorporateActionPolicy.needsReview(stock(shares: 20), [
        correction,
        buy,
      ], e),
      isTrue,
    );
    expect(e.isDue(DateTime.utc(2026, 6, 1, 3)), isFalse);
    expect(e.isDue(DateTime.utc(2026, 6, 1, 5)), isTrue);
  });
  test('dividend reference uses share units on each ex-date; existing receipts unchanged', () {
    final rows = [apply(event()), trade(shares: 100)];
    final holding = StockCalculator.recalculateFromRecords(stock(), rows);
    DividendAnnouncement announcement(int month) => DividendAnnouncement(
      symbol: 'TEST',
      source: 'test',
      sourceUrl: 'https://example.com',
      fetchedAt: DateTime.now(),
      exDate: DateTime(2026, month, 2),
    );
    expect(dividendReferenceShares(holding, rows, announcement(5), null), 100);
    expect(dividendReferenceShares(holding, rows, announcement(7), null), 200);
    expect(
      dividendReferenceShares(
        stock(),
        [trade(), apply(event(), applied: false)],
        announcement(7),
        null,
      ),
      isNull,
    );
  });
  test(
    'backup roundtrip retains event identity and rejects malformed action',
    () {
      final data = recordsToJson({
        'TEST': [apply(event()), trade()],
      });
      final decoded = recordsFromJson(data)['TEST']!;
      expect(decoded.first.corporateAction!.event.id, event().id);
      expect(StockCalculator.calculateRecordStats(decoded).currentShares, 20);
      final broken = jsonDecode(jsonEncode(data)) as List;
      broken[0]['records'][0]['date'] = '2026-06-02T00:00:00Z';
      expect(
        () => recordsFromJson(broken.cast<Map<String, dynamic>>()),
        throwsFormatException,
      );
      expect(event(numerator: 0).isValid, isFalse);
      expect(event(day: '2026-02-30').isValid, isFalse);
    },
  );
  test('sources validate exact identity, ratios, local effective date and share same ID', () {
    final sample = {
      'chart': {
        'result': [
          {
            'meta': {
              'symbol': 'TEST',
              'exchangeTimezoneName': 'America/New_York',
            },
            'events': {
              'splits': {
                '1': {'date': 1780286400, 'numerator': 2, 'denominator': 1},
              },
            },
          },
        ],
        'error': null,
      },
    };
    final yahoo = CorporateActionService.parseYahoo(
      sample,
      stock: stock(),
      providerSymbol: 'TEST',
    ).single;
    final nasdaq = CorporateActionService.parseNasdaq({
      'data': {
        'rows': [
          {'symbol': 'TEST', 'ratio': '2 : 1', 'executionDate': '06/01/2026'},
          {'symbol': 'OTHER', 'ratio': '1:10', 'executionDate': '06/01/2026'},
        ],
      },
    }, stock: stock()).single;
    expect(yahoo.id, nasdaq.id);
    expect(yahoo.factor, 2);
    expect(
      () => CorporateActionService.parseYahoo(
        sample,
        stock: stock(),
        providerSymbol: 'OTHER',
      ),
      throwsFormatException,
    );
  });
  test('cache retains request time and previous events on failure; does not cache failures', () async {
    var calls = 0;
    var fail = false;
    var historyOnly = false;
    var clock = DateTime.utc(2026, 12, 14);
    final client = MockClient((request) async {
      calls++;
      if (fail || (historyOnly && request.url.host != 'api.nasdaq.com')) {
        return http.Response('offline', 503);
      }
      if (request.url.host == 'api.nasdaq.com') {
        return http.Response(
          jsonEncode({
            'data': {'rows': []},
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'chart': {
            'result': [
              {
                'meta': {
                  'symbol': 'TEST',
                  'exchangeTimezoneName': 'America/New_York',
                },
                'events': {
                  'splits': {
                    '1': {'date': 1780286400, 'numerator': 2, 'denominator': 1},
                  },
                },
              },
            ],
            'error': null,
          },
        }),
        200,
      );
    });
    final service = CorporateActionService(client: client, clock: () => clock);
    addTearDown(service.dispose);
    final initial = await service.fetch(stock());
    final count = calls;
    clock = clock.add(const Duration(hours: 1));
    expect((await service.fetch(stock())).requestedAt, initial.requestedAt);
    expect(calls, count);
    historyOnly = true;
    clock = clock.add(const Duration(hours: 7));
    final partial = await service.fetch(stock());
    expect(partial.partial, isTrue);
    expect(partial.events, isNotEmpty);
    expect(partial.requestedAt, initial.requestedAt);
    historyOnly = false;
    fail = true;
    clock = clock.add(const Duration(hours: 7));
    final stale = await service.fetch(stock());
    expect(stale.cached, isTrue);
    expect(stale.unavailable, isTrue);
    expect(stale.events, isNotEmpty);
    expect(stale.requestedAt, initial.requestedAt);
  });
  test('actual store atomically saves action, shares, cost, receipts; survives reload', () async {
    final directory = await initializeTestStorage();
    addTearDown(() => directory.deleteSync(recursive: true));
    await IcloudStorage.saveStocks(
      [stock()],
      {
        'TEST': [trade()],
      },
      {
        'TEST': [dividend()],
      },
    );
    final before = await IcloudStorage.loadStockSnapshot();
    final committed = await IcloudStorage.saveOperationRecords({
      'TEST': [apply(event()), ...before.operations['TEST']!],
    }, base: before);
    expect(committed.stocks.single.shares, 20);
    expect(
      StockCalculator.calculateRecordStats(committed.operations['TEST']!)
          .netCost,
      100,
    );
    final after = await IcloudStorage.loadStockSnapshot();
    expect(after.stocks.single.shares, 20);
    expect(after.dividends['TEST']!.single.shares, 10);
    final snapshot = StockSnapshot.fromEntities(after.entities).recalculated;
    expect(snapshot.stocks.single.shares, 20);
  });
  test(
    'offline devices confirming the same action never multiply twice',
    () async {
      final root = await Directory.systemTemp.createTemp('split-sync-');
      addTearDown(() => root.delete(recursive: true));
      for (final name in ['a', 'b', 'cloud']) {
        await Directory('${root.path}/$name').create();
      }
      final a = ReliableStockStore(
        '${root.path}/a',
        cloudDirectory: '${root.path}/cloud',
      );
      final b = ReliableStockStore(
        '${root.path}/b',
        cloudDirectory: '${root.path}/cloud',
      );
      await a.save(
        [stock()],
        {
          'TEST': [trade()],
        },
        {},
      );
      final ba = await a.read(), bb = await b.read();
      a.cloudDirectory = b.cloudDirectory = null;
      final ra = [apply(event()), ...ba.operations['TEST']!];
      final rb = [
        apply(event()).copyWith(operationTime: DateTime.utc(2026, 12, 14, 1)),
        ...bb.operations['TEST']!,
      ];
      await a.save(
        [StockCalculator.recalculateFromRecords(ba.stocks.single, ra)],
        {'TEST': ra},
        null,
        base: ba,
      );
      await b.save(
        [StockCalculator.recalculateFromRecords(bb.stocks.single, rb)],
        {'TEST': rb},
        null,
        base: bb,
      );
      a.cloudDirectory = b.cloudDirectory = '${root.path}/cloud';
      await a.read();
      await b.read();
      final merged = await a.read();
      expect(merged.stocks.single.shares, 20);
      expect(
        merged.operations['TEST']!.where((r) => r.corporateAction != null),
        hasLength(1),
      );
      expect(
        StockCalculator.calculateRecordStats(merged.operations['TEST']!)
            .netCost,
        100,
      );
    },
  );
  test('same-day split is applied before dividend ex-date qualification', () {
    final rows = [apply(event()), trade(shares: 100)];
    final holding = StockCalculator.recalculateFromRecords(stock(), rows);
    final announcement = DividendAnnouncement(
      symbol: 'TEST',
      source: 'test',
      sourceUrl: 'https://example.com',
      fetchedAt: DateTime.now(),
      exDate: DateTime(2026, 6, 1),
    );
    expect(dividendReferenceShares(holding, rows, announcement, null), 200);
  });
  test(
    'market-qualified events do not match a different market or quote identity',
    () {
      expect(
        CorporateActionPolicy.pending(
          stock().copyWith(marketType: 'NYSE'),
          [trade()],
          [event()],
        ),
        isEmpty,
      );
      expect(
        CorporateActionPolicy.pending(
          stock().copyWith(secid: '106.TEST'),
          [trade()],
          [event()],
        ),
        isEmpty,
      );
      final broken = event().toJson()..['security'] = 'invalid';
      expect(() => CorporateAction.fromJson(broken), throwsFormatException);
    },
  );
  test('conflicting sources invalidate the old cache and never silently reuse its ratio', () async {
    var conflict = false;
    var requests = 0;
    var now = DateTime.utc(2026, 12, 14);
    final client = MockClient((request) async {
      requests++;
      if (request.url.host == 'api.nasdaq.com') {
        return http.Response(
          jsonEncode({
            'data': {
              'rows': [
                {
                  'symbol': 'TEST',
                  'ratio': conflict ? '3:1' : '2:1',
                  'executionDate': '06/01/2026',
                },
              ],
            },
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'chart': {
            'result': [
              {
                'meta': {
                  'symbol': 'TEST',
                  'exchangeTimezoneName': 'America/New_York',
                },
                'events': {
                  'splits': {
                    '1': {'date': 1780286400, 'numerator': 2, 'denominator': 1},
                  },
                },
              },
            ],
            'error': null,
          },
        }),
        200,
      );
    });
    final service = CorporateActionService(client: client, clock: () => now);
    addTearDown(service.dispose);
    expect((await service.fetch(stock())).conflictingIds, isEmpty);
    now = now.add(const Duration(hours: 7));
    conflict = true;
    final rejected = await service.fetch(stock());
    expect(rejected.conflictingIds, {event().id});
    final before = requests;
    await service.fetch(stock());
    expect(requests, greaterThan(before));
    now = now.add(const Duration(hours: 7));
    conflict = false;
    expect((await service.fetch(stock())).conflictingIds, isEmpty);
  });
  test('background eligibility has a bounded request budget', () async {
    final reply = Completer<http.Response>();
    final service = CorporateActionService(
      client: MockClient((_) => reply.future),
    );
    addTearDown(service.dispose);
    expect(
      await service.canRecordPerformance(
        [stock()],
        {
          'TEST': [trade()],
        },
        budget: Duration.zero,
      ),
      isFalse,
    );
    reply.complete(http.Response('unavailable', 503));
    await Future<void>.delayed(Duration.zero);
  });
}
