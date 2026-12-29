import 'dart:async';

import 'package:assets/services/asset_history.dart';

import 'dart:convert';
import 'dart:io';

import 'package:assets/models/corporate_action.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/backup_service.dart';
import 'package:assets/services/historical_stock_closes.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/serde/stock_snapshot.dart';
import 'package:assets/services/serde/storage_file_lock.dart';
import 'package:assets/services/stock_close_backfill.dart';
import 'package:assets/services/stock_data_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/core_fixtures.dart';
import '../support/pro_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('自动维持 30 个自然日，手动按日历月截断，跳过已存在和未收盘日期', () {
    final now = DateTime.utc(2024, 2, 29, 21);
    expect(BackfillRange.year.start(now), DateTime.utc(2023, 2, 28));
    expect(
      BackfillRange.halfYear.start(DateTime.utc(2024, 8, 31)),
      DateTime.utc(2024, 2, 29),
    );
    expect(
      BackfillRange.quarter.start(DateTime.utc(2026, 5, 31)),
      DateTime.utc(2026, 2, 28),
    );
    final automatic = StockCloseBackfill.missingDates(now, {});
    expect(closeCalendarDay(automatic.first), '2024-01-31');
    final full = StockCloseBackfill.missingDates(now, {
      '2024-02-27',
    }, range: BackfillRange.year).map(closeCalendarDay);
    expect(full.first, '2023-02-28');
    expect(full.last, '2024-02-28');
    expect(full, isNot(contains('2024-02-27')));
  });

  test('一年按证券复用行情，最多三个并发，交易时点之后才改变持仓', () async {
    final dates = StockCloseBackfill.missingDates(
      DateTime.utc(2026, 12, 25),
      {},
      range: BackfillRange.year,
    );
    final holdings = [
      for (var i = 0; i < 8; i++) stock(symbol: 'S$i').openIn('a'),
      stock(symbol: 'S0').openIn('b'),
    ];
    final source = StockSnapshot(holdings, {
      for (final s in holdings)
        s.positionKey: [
          trade().copyWith(date: dates[100]),
          trade().copyWith(date: dates.first.subtract(const Duration(days: 3))),
        ],
    }, {});
    var calls = 0, active = 0, peak = 0, fx = 0;
    final progress = <int>[];
    final rows = await StockCloseBackfill.reconstruct(
      source: source,
      dates: dates,
      progress: (done, total) {
        expect(total, 8);
        progress.add(done);
      },
      loadCloses: (s, days) async {
        calls++;
        active++;
        if (active > peak) peak = active;
        await Future<void>.delayed(const Duration(milliseconds: 2));
        active--;
        return (
          prices: {for (final day in days) day: (price: 12.0, currency: 'USD')},
          suspensions: <String>{},
          splits: <CorporateAction>[],
        );
      },
      loadRates: () async {
        fx++;
        return {};
      },
      savedRates: [],
    );
    expect(calls, 8);
    expect(peak, 3);
    expect(fx, 1);
    expect(progress, List.generate(9, (i) => i));
    expect(rows.length, dates.length);
    expect(rows[99].totalProfit, 180);
    expect(rows[100].totalProfit, 180);
    expect(rows[101].totalProfit, 360);
  });

  test('手动补算跨年，保护原日线、复用缓存、限制重复请求，普通备份可恢复', () async {
    final dir = await initializeTestStorage();
    addTearDown(() => dir.delete(recursive: true));
    await setTestPro();
    final now = DateTime.now();
    final dates = StockCloseBackfill.missingDates(
      now,
      {},
      range: BackfillRange.year,
    );
    final old = dates[10];
    final s = stock().copyWith(marketType: 'NASDAQ');
    await IcloudStorage.saveStocks(
      [s],
      {
        s.positionKey: [
          trade().copyWith(date: dates.first.subtract(const Duration(days: 7))),
        ],
      },
      {},
    );
    await IcloudStorage.saveDailyProfitHistory([
      ProfitSnapshot(time: old, totalProfit: 777),
    ]);
    var requests = 0;
    final service = StockCloseBackfill();
    Future<BackfillResult> run() =>
        service.manual(BackfillRange.year, (_, _) {});
    await http.runWithClient(
      () async {
        final result = await run();
        expect(result.added, dates.length);
        expect(result.failed, 0);
        expect(requests, 4);
        final verified = PortfolioDay.capture(
          assets: [],
          categories: [],
          stocks: [s],
          cryptoUsd: 0,
          cryptoIncluded: false,
          now: now,
          rates: {'USD': 1},
        )!;
        final overview = await StockCloseBackfill.withOverviewEstimates([
          verified,
        ]);
        expect(overview.where((e) => e.estimated), isNotEmpty);
        expect(overview.where((e) => !e.estimated), [verified]);
        expect(
          overview.where((e) => e.estimated).first.total('USD'),
          12 * s.shares,
        );
        expect(requests, 4);
        await expectLater(run(), throwsA(isA<BackfillThrottled>()));
        expect(requests, 4);
      },
      () => MockClient((r) async {
        requests++;
        if (r.url.host == 'api.frankfurter.dev') {
          return http.Response('[]', 200);
        }
        if (r.url.host == 'query1.finance.yahoo.com') {
          return http.Response('{}', 503);
        }
        if (r.url.host == 'push2his.eastmoney.com') {
          expect(int.parse(r.url.queryParameters['lmt']!), greaterThan(365));
          return http.Response('{}', 503);
        }
        expect(
          int.parse(r.url.queryParameters['param']!.split(',')[4]),
          greaterThan(365),
        );
        return http.Response(
          jsonEncode({
            'data': {
              'usTEST.OQ': {
                'day': [
                  for (final d in dates) [closeCalendarDay(d), 11, 12],
                ],
              },
            },
          }),
          200,
        );
      }),
    );
    final before = (await IcloudStorage.closeBackfillSource())!;
    expect(
      await IcloudStorage.writeCloseBackfills(
        (
          stock: before.stock,
          account: 'another-account',
          syncing: before.syncing,
        ),
        [],
        DateTime.now(),
      ),
      isNull,
    );
    expect(
      await IcloudStorage.writeCloseBackfills(
        (
          stock: before.stock,
          account: before.account,
          syncing: !before.syncing,
        ),
        [],
        DateTime.now(),
      ),
      isNull,
    );
    final data = await BackupService.exportAll();
    expect(await BackupService.importAll(data, throwOnError: true), isTrue);
    final restored = await StockDataManager.loadDailyProfitHistory();
    expect(restored.length, dates.length);
    expect(
      restored.every((r) => r.closeBackfilled && r.marketCloseCutoff),
      isTrue,
    );
    final raw = await IcloudStorage.exportProfitHistory(portable: true);
    expect(raw['daily'], hasLength(dates.length + 1));
    expect(
      (raw['daily'] as List).singleWhere(
        (r) => r['closingRates'] == null,
      )['totalProfit'],
      777,
    );
    expect((await IcloudStorage.loadTodayProfit()).points, isEmpty);
    await IcloudStorage.saveStocks([], {}, {});
    expect(
      await IcloudStorage.writeCloseBackfills(before, restored, DateTime.now()),
      isNull,
    );
  });

  test('限流仅暂停命中的来源，下轮跳过该源并沿用备用行情', () async {
    var primary = 0, backup = 0;
    final a = stock().copyWith(marketType: 'NASDAQ');
    final from = DateTime.utc(2026, 1, 1);
    final client = MockClient((r) async {
      if (r.url.host == 'query1.finance.yahoo.com') {
        primary++;
        return http.Response('', 429, headers: {'retry-after': '1800'});
      }
      backup++;
      return http.Response(
        '{"data":{"code":"TEST","market":105,"klines":["2026-01-02,10,12"]}}',
        200,
      );
    });
    var provider = HistoricalStockCloses(client);
    for (var i = 0; i < 2; i++) {
      final res = await provider.load(
        a,
        from: from,
        now: DateTime.utc(2026, 2),
        days: {'2026-01-02'},
      );
      expect(res.prices['2026-01-02']?.price, 12);
      expect(
        provider.cooldowns.values.single.difference(DateTime.now()).inMinutes,
        greaterThanOrEqualTo(29),
      );
      provider = HistoricalStockCloses(client, cooldowns: provider.cooldowns);
    }
    expect(primary, 1);
    expect(backup, 2);
  });

  test('后台遇到手动任务直接跳过，不阻塞存储锁', () async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/backfill.lock';
    final lock = await StorageFileLock.acquire(path);
    try {
      await expectLater(
        StorageFileLock.acquire(path, waitLimit: Duration.zero),
        throwsA(isA<TimeoutException>()),
      );
    } finally {
      lock.close();
    }
    (await StorageFileLock.acquire(path, waitLimit: Duration.zero)).close();
  });
}
