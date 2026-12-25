import 'dart:convert';
import 'dart:io';

import 'package:assets/models/stock_model.dart';
import 'package:assets/services/serde/reliable_profit_store.dart';
import 'package:assets/services/serde/replicated_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root, cloud, a, b;
  late ReliableProfitStore one, two;
  final day = DateTime.utc(2026, 12, 12, 14);
  ProfitSnapshot point(int minute, double amount) => ProfitSnapshot(
    time: day.add(Duration(minutes: minute)),
    totalProfit: amount,
  );
  setUp(() async {
    root = await Directory.systemTemp.createTemp('profit-replicas-');
    cloud = await Directory('${root.path}/cloud').create();
    a = await Directory('${root.path}/a').create();
    b = await Directory('${root.path}/b').create();
    one = ReliableProfitStore(a.path);
    two = ReliableProfitStore(b.path);
  });
  tearDown(() => root.delete(recursive: true));

  test('次日首次刷新前可从本机和同步副本还原末点，刷新后只追加新交易日', () async {
    one.cloudDirectory = two.cloudDirectory = cloud.path;
    final prior = DateTime.now().toUtc().subtract(const Duration(days: 2));
    final end = DateTime.utc(prior.year, prior.month, prior.day, 19);
    await one.saveHistory('intraday', [
      ProfitSnapshot(
        time: end.subtract(const Duration(hours: 1)),
        totalProfit: 2,
        holdingProfit: 7,
        holdingDividends: 1,
      ),
      ProfitSnapshot(
        time: end,
        totalProfit: 4,
        holdingProfit: 9,
        holdingDividends: 3,
      ),
    ]);
    for (final store in [ReliableProfitStore(a.path), two]) {
      final rows = await store.readHistory('daily', includePending: true);
      expect(rows.single.time, end);
      expect(rows.single.holdingAmount(false), 9);
      expect(rows.single.holdingAmount(true), 12);
      expect((await store.today()).points, isEmpty);
      expect(await store.readHistory('intraday'), hasLength(2));
    }
    await one.record(6, holdingProfit: 11, holdingDividends: 3);
    final after = await two.readHistory('daily', includePending: true);
    expect(after.map((s) => s.holdingAmount(true)), [12, 14]);
    expect(after.map((s) => s.holdingAmount(false)), [9, 11]);
  });

  test('跨交易日归档保留多年前的每日盈亏，设备同步和备份恢复不截断', () async {
    final now = DateTime.now();
    ProfitSnapshot old(int days, double amount) => ProfitSnapshot(
      time: now.subtract(Duration(days: days)),
      totalProfit: amount,
    );
    one.cloudDirectory = two.cloudDirectory = cloud.path;
    await one.saveHistory('daily', [old(980, 7), old(366, 12)]);
    await one.saveHistory('intraday', [
      ProfitSnapshot(
        time: old(2, 28).time,
        totalProfit: 28,
        holdingProfit: 36,
        holdingDividends: 4,
      ),
    ]);

    await one.record(30);
    for (final store in [one, two]) {
      expect((await store.readHistory('daily')).map((s) => s.totalProfit), [
        7,
        12,
        28,
      ]);
    }
    final synced = await two.readHistory('daily');
    expect(synced.map((p) => p.holdingAmount(true)), [7, 12, 40]);
    expect(synced.map((p) => p.holdingAmount(false)), [7, 12, 36]);
    final restored = ReliableProfitStore('${root.path}/restored');
    await restored.importData(await two.exportData());
    expect((await restored.readHistory('daily')).last.holdingAmount(true), 40);
    expect((await restored.readHistory('daily')).map((s) => s.totalProfit), [
      7,
      12,
      28,
    ]);
  });

  test('删除与重置通过设备副本同步，旧基线无法覆盖新起点', () async {
    one.cloudDirectory = two.cloudDirectory = cloud.path;
    await one.record(20);
    await one.record(999);
    final original = await one.record(25);
    await two.removePoint(original.points[1], 20);
    expect((await one.today()).points.map((p) => p.totalProfit), [20, 25]);
    final reset = (day: original.day, baseline: 20.0);
    await two.record(25, reset: reset);
    await expectLater(one.record(40, reset: reset), throwsStateError);
    final synced = await one.today();
    expect(synced.baseline, 25);
    expect(synced.points.single.totalProfit, 25);
  });

  test(
    'migrates each legacy source independently and rejects malformed originals',
    () async {
      await File('${a.path}/profit_history_daily.json')
          .writeAsString(jsonEncode([point(0, 10).toJson()]));
      await File('${cloud.path}/profit_history_intraday.json')
          .writeAsString(jsonEncode([point(1, 20).toJson()]));
      await File('${cloud.path}/today_baseline.json')
          .writeAsString('{"day":"2026-12-12","baseline":3}');
      one.cloudDirectory = cloud.path;
      expect((await one.readHistory('daily')).single.totalProfit, 10);
      expect((await one.readHistory('intraday')).single.totalProfit, 20);
      expect(await one.readBaseline(), ('2026-12-12', 3));
      final invalid = File('${b.path}/today_baseline.json');
      await invalid.writeAsString('{bad');
      await expectLater(two.readBaseline(), throwsFormatException);
      expect(await invalid.readAsString(), '{bad');
      expect(await File('${b.path}/$profitSyncStateFile').exists(), isFalse);
    },
  );

  test(
    'offline histories merge point by point, independent of modified times',
    () async {
      await one.saveHistory('daily', [point(0, -10)]);
      await two.saveHistory('daily', [point(1, 20)]);
      await one.saveHistory('intraday', [point(2, 30)]);
      await two.saveBaseline('2026-12-12', 4);
      await one.saveBaseline('2026-12-13', 5);
      one.cloudDirectory = two.cloudDirectory = cloud.path;
      await one.synchronize();
      await two.synchronize();
      await one.synchronize();
      expect((await one.readHistory('daily')).map((s) => s.totalProfit), [
        -10,
        20,
      ]);
      expect((await two.readHistory('intraday')).single.totalProfit, 30);
      expect(await one.readBaseline(), ('2026-12-13', 5));
      expect(await two.readBaseline(), ('2026-12-13', 5));
      final fresh = await Directory('${root.path}/fresh').create();
      final reader = ReliableProfitStore(
        fresh.path,
        cloudDirectory: cloud.path,
      );
      expect((await reader.readHistory('daily')).length, 2);
    },
  );

  test(
    'stale loaded list and unrelated reads cannot delete unseen remote points',
    () async {
      await one.saveHistory('daily', [point(0, 10)]);
      one.cloudDirectory = two.cloudDirectory = cloud.path;
      await one.synchronize();
      final stale = await one.readHistory('daily');
      final remote = await two.readHistory('daily');
      remote.add(point(1, 20));
      await two.saveHistory('daily', remote);
      await one.readBaseline(); // Advances generic baseline, not the loaded list token.
      stale.clear();
      await one.saveHistory('daily', stale);
      expect((await one.readHistory('daily')).map((s) => s.totalProfit), [20]);
      await two.synchronize();
      expect((await two.readHistory('daily')).map((s) => s.totalProfit), [20]);
    },
  );

  test(
    'same instant in different zones conflicts, restores and survives backup',
    () async {
      await one.saveHistory('daily', [point(0, -10)]);
      await two.saveHistory('daily', [
        ProfitSnapshot(
          time: DateTime.parse('2026-12-12T22:00:00+08:00'),
          totalProfit: 20,
        ),
      ]);
      one.cloudDirectory = two.cloudDirectory = cloud.path;
      await one.synchronize();
      await two.synchronize();
      await one.synchronize();
      final conflicts = await one.conflicts();
      expect(conflicts.length, 1);
      final selected = conflicts.values.single.firstWhere(
        (v) => (v['value'] as Map)['totalProfit'] == -10,
      );
      final archive = await one.recoveryArchive();
      await one.resolve(conflicts.keys.single, storageFingerprint(selected));
      expect((await one.readHistory('daily')).single.totalProfit, -10);
      await two.synchronize();
      expect((await two.readHistory('daily')).single.totalProfit, -10);
      final backup = await one.exportData();
      final restored = ReliableProfitStore(
        (await Directory('${root.path}/restore').create()).path,
      );
      await restored.importData(backup);
      await restored.importRecoveryArchive(archive);
      expect((await restored.readHistory('daily')).single.totalProfit, -10);
      expect(await restored.conflicts(), isNotEmpty);
    },
  );

  test('invalid values, duplicate timestamps and currencies never replace valid data', () async {
    await one.saveHistory('daily', [point(0, 10)]);
    final before = await File('${a.path}/$profitSyncStateFile').readAsString();
    await expectLater(
      one.saveHistory('daily', [point(0, double.nan)]),
      throwsFormatException,
    );
    await expectLater(
      one.saveHistory('daily', [point(0, 10), point(0, 20)]),
      throwsFormatException,
    );
    for (final key in ['holdingProfit', 'holdingDividends']) {
      await expectLater(
        one.importData({
          'daily': [
            {...point(0, 10).toJson(), key: 'bad'},
          ],
          'intraday': [],
          'baselines': [],
        }),
        throwsFormatException,
      );
    }
    await expectLater(one.saveBaseline('2026-02-31', 3), throwsFormatException);
    await expectLater(
      one.importData({
        'daily': [],
        'intraday': [],
        'baselines': [
          {'day': '2026-12-12', 'baseline': 4, 'currency': 'HKD'},
        ],
      }),
      throwsFormatException,
    );
    expect(await File('${a.path}/$profitSyncStateFile').readAsString(), before);
  });

  test(
    'newer or corrupt legacy mirrors cannot replace canonical history',
    () async {
      await one.saveHistory('daily', [point(0, 10)]);
      final mirror = File('${a.path}/profit_history_daily.json');
      await mirror.writeAsString('{bad');
      await mirror.setLastModified(DateTime.utc(2099));
      expect((await one.readHistory('daily')).single.totalProfit, 10);
      expect(jsonDecode(await mirror.readAsString()), isA<List>());
      await expectLater(
        one.importData({
          'daily': [
            {
              'time': day.toIso8601String(),
              'totalProfit': 3,
              'currency': 'HKD',
            },
          ],
          'intraday': [],
          'baselines': [],
        }),
        throwsFormatException,
      );
      expect((await one.readHistory('daily')).single.totalProfit, 10);
    },
  );

  test('damaged canonical requires explicit recovery and retains the damaged original', () async {
    await one.saveHistory('daily', [point(0, 10)]);
    await one.saveHistory('daily', [point(0, 20)]);
    final file = File('${a.path}/$profitSyncStateFile');
    await file.writeAsString('{damaged');
    await expectLater(one.readHistory('daily'), throwsFormatException);
    expect(await one.canRecover(), isTrue);
    await one.recover();
    expect((await one.readHistory('daily')).single.totalProfit, 10);
    expect(
      a.listSync().whereType<File>().any((f) => f.path.contains('.damaged.')),
      isTrue,
    );
  });
}
