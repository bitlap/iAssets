import 'dart:io';

import 'package:assets/models/stock_model.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/asset_history.dart';
import 'package:assets/services/profit_history_fx.dart';
import 'package:assets/services/serde/file_io.dart';
import 'package:assets/utils/trading_day_util.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/core_fixtures.dart';

PortfolioDay fx(DateTime time, double cny) => PortfolioDay.capture(
  assets: const [],
  categories: const [],
  stocks: const [],
  cryptoUsd: 0,
  now: time,
  rates: {'USD': 1, 'HKD': 7.8, 'CNY': cny},
)!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUpAll(() async => dir = await initializeTestStorage());
  tearDownAll(() => dir.deleteSync(recursive: true));
  setUp(() {
    for (final file in dir.listSync()) {
      if (!file.path.endsWith('exchange_rates.json')) {
        file.deleteSync(recursive: true);
      }
    }
  });
  test('股息变动不增加今日点，重复刷新去重，重置保留持仓口径', () async {
    for (final dividend in [1.0, 2.0, 2.0]) {
      await IcloudStorage.recordProfitIfNeeded(
        15,
        'USD',
        holdingProfit: 20,
        holdingDividends: dividend,
      );
    }
    final series = await IcloudStorage.loadTodayProfit();
    expect(series.baseline, 15);
    expect(series.points.map((s) => s.totalProfit), [15]);
    expect(series.points.map((s) => s.holdingAmount(true)), [22]);
    final reset = await IcloudStorage.resetTodayProfit(
      series.day,
      15,
      expectedBaseline: 15,
    );
    expect(reset.points.single.holdingAmount(true), 22);
  });
  test('daily and intraday histories round trip and convert without rewriting source', () async {
    final time = DateTime(2020, 1, 2, 12).toUtc();
    await IcloudStorage.portfolioDays(fx(time.toLocal(), 6.5));
    final snapshots = [
      ProfitSnapshot(
        time: time,
        totalProfit: -12.5,
        holdingProfit: -10,
        holdingDividends: 3,
      ),
    ];
    await IcloudStorage.saveDailyProfitHistory(snapshots);
    await IcloudStorage.saveIntradayProfitHistory(snapshots);
    final daily = await IcloudStorage.loadDailyProfitHistory(
      targetCurrency: 'HKD',
    );
    final intraday = await IcloudStorage.loadIntradayProfitHistory(
      targetCurrency: 'CNY',
    );
    expect(daily.single.time, time);
    expect(daily.single.totalProfit, -97.5);
    expect(intraday.single.totalProfit, -81.25);
    expect(intraday.single.holdingAmount(true), -45.5);
    expect(intraday.single.holdingAmount(false), -65);
    expect(
      (await IcloudStorage.loadDailyProfitHistory()).single.totalProfit,
      -12.5,
    );
    expect(
      (await IcloudStorage.loadIntradayProfitHistory()).single.totalProfit,
      -12.5,
    );
  });
  test('历史收益按本地日期使用总览汇率，缺失时用当前可用汇率', () async {
    final first = DateTime(2020, 1, 2, 23, 59);
    final next = DateTime(2020, 1, 3, 0, 1);
    final last = DateTime(2020, 1, 4);
    await IcloudStorage.restorePortfolio([fx(first, 6), fx(next, 6.5)]);
    final samples = [
      for (final time in [first, next, last])
        ProfitSnapshot(time: time.toUtc(), totalProfit: 10),
    ];
    await IcloudStorage.saveDailyProfitHistory(samples);
    final converted = await IcloudStorage.loadDailyProfitHistory(
      targetCurrency: 'CNY',
    );
    expect(converted.take(2).map((p) => p.totalProfit), [60, 65]);
    expect(converted.last.totalProfit, 70);
    final partial = await IcloudStorage.loadDailyProfitHistory(
      targetCurrency: 'EUR',
    );
    expect(partial.map((p) => p.totalProfit), [5, 5, 5]);
    final missing = await IcloudStorage.loadDailyProfitHistory(
      targetCurrency: 'JPY',
    );
    expect(missing.every((s) => s.totalProfit.isNaN), isTrue);
    expect(
      (await IcloudStorage.loadDailyProfitHistory()).map((p) => p.totalProfit),
      [10, 10, 10],
    );
    final intraday = await convertProfitHistory(
      samples,
      'CNY',
      now: last,
      readDays: IcloudStorage.portfolioDays,
      baseline: 12,
    );
    expect(intraday.map((p) => p.totalProfit), [-12, -13, -14]);
    expect(intraday.map((p) => p.time), samples.map((p) => p.time));
  });
  test('收盘记录缺少显示币种时按当前汇率展示，不改写原记录', () async {
    final samples = [
      for (final cny in [null, 6.0])
        ProfitSnapshot(
          time: DateTime.utc(2020, 1, 2),
          totalProfit: 10,
          closingRates: {'USD': 1, 'CNY': ?cny},
          cycleProfits: {'account': 10},
        ),
    ];
    final points = await convertProfitHistory(
      samples,
      'CNY',
      now: DateTime(2026),
      readDays: () async => [],
    );
    expect(points.map((p) => p.totalProfit), [70, 60]);
    expect(points.first.cycleProfits!['account'], 70);
    expect(samples.first.closingRates, {'USD': 1});
  });

  test('常规交易时段的今日曲线跨本地午夜仍和卡片使用同一汇率', () async {
    final points = [
      ProfitSnapshot(
        time: DateTime(2026, 12, 28, 23, 59),
        totalProfit: 110,
        regularSessionSample: true,
      ),
      ProfitSnapshot(
        time: DateTime(2026, 12, 29, 0, 1),
        totalProfit: 112,
        regularSessionSample: true,
      ),
    ];
    final converted = await convertProfitHistory(
      points,
      'CNY',
      now: points.last.time,
      readDays: () async => throw StateError('Only the current rate is needed'),
      baseline: 100,
    );
    expect(converted.map((p) => p.totalProfit), [70, 84]);
  });
  test('same value within ten minutes does not duplicate snapshot or reset baseline', () async {
    await IcloudStorage.recordProfitIfNeeded(700, 'CNY');
    await IcloudStorage.recordProfitIfNeeded(800, 'HKD');
    expect((await IcloudStorage.loadIntradayProfitHistory()).length, 1);
    expect(
      (await IcloudStorage.loadIntradayProfitHistory()).single.totalProfit,
      100,
    );
    expect(await IcloudStorage.loadTodayBaseline(), (
      TradingDayUtil.tradingDayKey(DateTime.now()),
      100.0,
    ));
    await IcloudStorage.recordProfitIfNeeded(120, 'USD');
    expect(
      (await IcloudStorage.loadIntradayProfitHistory()).map(
        (s) => s.totalProfit,
      ),
      [100.0, 120.0],
    );
    expect((await IcloudStorage.loadTodayBaseline())!.$2, 100);
  });
  test('missing FX does not persist a profit snapshot or baseline', () async {
    await IcloudStorage.recordProfitIfNeeded(100, 'GBP');
    await IcloudStorage.recordProfitIfNeeded(double.nan, 'USD');
    expect(await IcloudStorage.loadIntradayProfitHistory(), isEmpty);
    expect(await IcloudStorage.loadTodayBaseline(), isNull);
  });
  test('隔日或缺失基线不显示累计值，也不把缺少基线的点拼到新曲线上', () async {
    final now = DateTime.now();
    final old = TradingDayUtil.tradingDayKey(
      now.subtract(const Duration(days: 2)),
    );
    await IcloudStorage.saveTodayBaseline(old, 100);
    await IcloudStorage.saveIntradayProfitHistory([
      ProfitSnapshot(time: now, totalProfit: 104),
    ]);
    final missing = await IcloudStorage.loadTodayProfit();
    expect(missing.baseline, isNull);
    expect(missing.points, isEmpty);
    await IcloudStorage.recordProfitIfNeeded(20, 'USD');
    final first = await IcloudStorage.loadTodayProfit();
    expect(first.baseline, 20);
    expect(first.points.single.totalProfit, 20);
  });

  test('删除跳变点保留基线和相邻点，重置只影响当天且同步刷新不复活旧点', () async {
    final old = ProfitSnapshot(
      time: DateTime.now().subtract(const Duration(days: 2)),
      totalProfit: 15,
    );
    await IcloudStorage.saveDailyProfitHistory([old]);
    for (final value in [100.0, 500.0, 103.0]) {
      await IcloudStorage.recordProfitIfNeeded(value, 'USD');
    }
    final before = await IcloudStorage.loadTodayProfit();
    final bad = before.points[1];
    await expectLater(
      IcloudStorage.removeTodayPoint(bad, 90),
      throwsStateError,
    );
    final edited = await IcloudStorage.removeTodayPoint(bad, 100);
    expect(edited.baseline, 100);
    expect(edited.points.map((p) => p.totalProfit), [100, 103]);
    await expectLater(
      IcloudStorage.removeTodayPoint(bad, 100),
      throwsStateError,
    );
    await expectLater(
      IcloudStorage.resetTodayProfit('2000-01-01', 103, expectedBaseline: 100),
      throwsStateError,
    );
    final startedAt = DateTime.now();
    final reset = await IcloudStorage.resetTodayProfit(
      edited.day,
      103,
      expectedBaseline: 100,
    );
    await IcloudStorage.recordProfitIfNeeded(999, 'USD', startedAt: startedAt);
    await expectLater(
      IcloudStorage.resetTodayProfit(edited.day, 999, expectedBaseline: 100),
      throwsStateError,
    );
    expect(reset.baseline, 103);
    expect(reset.points.single.totalProfit, 103);
    await IcloudStorage.recordProfitIfNeeded(105, 'USD');
    final after = await IcloudStorage.loadTodayProfit();
    expect(after.points.map((p) => p.totalProfit - after.baseline!), [0, 2]);
    expect(
      (await IcloudStorage.loadDailyProfitHistory()).single.totalProfit,
      15,
    );
  });

  test('同时采样时仅第一笔设定基线，失效刷新不再写入', () async {
    await Future.wait([
      for (final n in [100.0, 101.0, 102.0])
        IcloudStorage.recordProfitIfNeeded(n, 'USD'),
    ]);
    await IcloudStorage.recordProfitIfNeeded(
      900,
      'USD',
      isCurrent: () => false,
    );
    final today = await IcloudStorage.loadTodayProfit();
    expect(today.points.map((p) => p.totalProfit), [100, 101, 102]);
    expect(today.baseline, 100);
  });

  test('same value after ten minutes creates a new snapshot', () async {
    await IcloudStorage.saveTodayBaseline(
      TradingDayUtil.tradingDayKey(DateTime.now()),
      100,
    );
    await IcloudStorage.saveIntradayProfitHistory([
      ProfitSnapshot(
        time: DateTime.now().subtract(const Duration(minutes: 11)),
        totalProfit: 100,
      ),
    ]);
    await IcloudStorage.recordProfitIfNeeded(100, 'USD');
    // 除非测试跨越美东时间上午 9 点，否则两个时刻属于同一交易日。
    final intraday = await IcloudStorage.loadIntradayProfitHistory();
    final daily = await IcloudStorage.loadDailyProfitHistory();
    expect(intraday.length + daily.length, 2);
    expect(intraday.last.totalProfit, 100);
  });
  test('new trading day retains older daily history without archiving the last intraday value', () async {
    final now = DateTime.now();
    final priorDate = now.toUtc().subtract(const Duration(days: 2));
    // UTC 18:00 在美东冬夏令时都远离 09:00 日界线，避免前一笔意外落入另一交易日。
    final yesterday = DateTime.utc(
      priorDate.year,
      priorDate.month,
      priorDate.day,
      18,
    );
    await IcloudStorage.saveDailyProfitHistory([
      ProfitSnapshot(
        time: now.subtract(const Duration(days: 400)),
        totalProfit: 1,
      ),
    ]);
    await IcloudStorage.saveIntradayProfitHistory([
      ProfitSnapshot(
        time: yesterday.subtract(const Duration(minutes: 10)),
        totalProfit: 10,
      ),
      ProfitSnapshot(time: yesterday, totalProfit: 20),
    ]);
    await IcloudStorage.saveTodayBaseline(
      TradingDayUtil.tradingDayKey(yesterday),
      5,
    );
    await IcloudStorage.recordProfitIfNeeded(30, 'USD');
    final daily = await IcloudStorage.loadDailyProfitHistory();
    expect(daily.map((point) => point.totalProfit), [1]);
    final intraday = await IcloudStorage.loadIntradayProfitHistory();
    expect(intraday.length, 1);
    expect(intraday.single.totalProfit, 30);
    expect(await IcloudStorage.loadTodayBaseline(), (
      TradingDayUtil.tradingDayKey(now),
      30.0,
    ));
  });
  test('missing baseline is null; damaged legacy baseline is not silently discarded', () async {
    final legacy = File('${dir.path}/today_baseline.json');
    await legacy.writeAsString('{bad json');
    await expectLater(IcloudStorage.loadTodayBaseline(), throwsFormatException);
    expect(await legacy.readAsString(), '{bad json');
    await legacy.delete();
    expect(await IcloudStorage.loadTodayBaseline(), isNull);
  });
  test('missing JSON is empty; malformed or wrong-root JSON throws without changing source', () async {
    expect(await readJson(dir.path, 'missing.json'), isEmpty);
    final file = File('${dir.path}/bad.json');
    for (final content in ['{invalid', '{"unexpected":true}']) {
      file.writeAsStringSync(content);
      await expectLater(readJson(dir.path, 'bad.json'), throwsFormatException);
      expect(file.readAsStringSync(), content);
    }
    await writeJson(dir.path, 'valid.json', [
      {'value': 1.25, 'text': '中文'},
    ]);
    expect(await readJson(dir.path, 'valid.json'), [
      {'value': 1.25, 'text': '中文'},
    ]);
  });
}
