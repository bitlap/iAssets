import 'dart:io';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/serde/file_io.dart';
import 'package:assets/utils/trading_day_util.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/core_fixtures.dart';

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
  test(
    'daily and intraday histories round trip and convert without rewriting source',
    () async {
      final time = DateTime.utc(2026, 1, 2, 12);
      final snapshots = [ProfitSnapshot(time: time, totalProfit: -12.5)];
      await IcloudStorage.saveDailyProfitHistory(snapshots);
      await IcloudStorage.saveIntradayProfitHistory(snapshots);
      final daily = await IcloudStorage.loadDailyProfitHistory(
        targetCurrency: 'HKD',
      );
      final intraday = await IcloudStorage.loadIntradayProfitHistory(
        targetCurrency: 'CNY',
      );
      expect(daily.single.time, time);
      expect(daily.single.totalProfit, -100);
      expect(intraday.single.totalProfit, -87.5);
      expect(
        (await IcloudStorage.loadDailyProfitHistory()).single.totalProfit,
        -12.5,
      );
      expect(
        (await IcloudStorage.loadIntradayProfitHistory()).single.totalProfit,
        -12.5,
      );
    },
  );
  test(
    'same value within ten minutes does not duplicate snapshot or reset baseline',
    () async {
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
    },
  );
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
  test(
    'new trading day archives only the last intraday value and updates baseline',
    () async {
      final now = DateTime.now();
      final yesterday = now.subtract(const Duration(days: 2));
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
      expect(daily.length, 1);
      expect(daily.single.time.isAtSameMomentAs(yesterday), isTrue);
      expect(daily.single.totalProfit, 20);
      final intraday = await IcloudStorage.loadIntradayProfitHistory();
      expect(intraday.length, 1);
      expect(intraday.single.totalProfit, 30);
      expect(await IcloudStorage.loadTodayBaseline(), (
        TradingDayUtil.tradingDayKey(now),
        30.0,
      ));
    },
  );
  test(
    'missing baseline is null; damaged legacy baseline is not silently discarded',
    () async {
      final legacy = File('${dir.path}/today_baseline.json');
      await legacy.writeAsString('{bad json');
      await expectLater(
        IcloudStorage.loadTodayBaseline(),
        throwsFormatException,
      );
      expect(await legacy.readAsString(), '{bad json');
      await legacy.delete();
      expect(await IcloudStorage.loadTodayBaseline(), isNull);
    },
  );
  test(
    'missing JSON is empty; malformed or wrong-root JSON throws without changing source',
    () async {
      expect(await readJson(dir.path, 'missing.json'), isEmpty);
      final file = File('${dir.path}/bad.json');
      for (final content in ['{invalid', '{"unexpected":true}']) {
        file.writeAsStringSync(content);
        await expectLater(
          readJson(dir.path, 'bad.json'),
          throwsFormatException,
        );
        expect(file.readAsStringSync(), content);
      }
      await writeJson(dir.path, 'valid.json', [
        {'value': 1.25, 'text': '中文'},
      ]);
      expect(await readJson(dir.path, 'valid.json'), [
        {'value': 1.25, 'text': '中文'},
      ]);
    },
  );
}
