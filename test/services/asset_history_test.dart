import 'dart:convert';
import 'dart:io';

import 'package:assets/models/asset_account.dart';
import 'package:assets/models/asset_category.dart';
import 'package:assets/services/asset_history.dart';
import 'package:assets/services/backup_service.dart';
import 'package:assets/services/backup_export_policy.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/core_fixtures.dart';
import '../support/pro_fixtures.dart';

PortfolioDay sample(
  int day, {
  int hour = 12,
  double cash = 800,
  double usdHkd = 8,
}) => PortfolioDay.capture(
  now: DateTime(2026, 12, day, hour),
  source: DateTime.utc(2026, 12, day - 1, 19),
  rates: {'USD': 1, 'CNY': 7, 'HKD': usdHkd, 'GBP': .8},
  categories: const [
    AssetCategory(
      id: 'holiday',
      calculationType: AssetType.cash,
      labelKey: 'cash',
      customName: 'Travel',
    ),
  ],
  assets: [
    CashAccount(
      id: 'private-entry',
      categoryId: 'holiday',
      currency: 'HKD',
      balance: cash,
    ),
  ],
  stocks: [
    stock(value: 10).openIn('IBKR'),
    stock(value: 80, currency: 'GBp'),
    stock(shares: 0, value: 300),
  ],
  cryptoUsd: 5,
)!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUpAll(() async {
    dir = await initializeTestStorage();
  });
  tearDownAll(() async {
    await dir.delete(recursive: true);
  });
  setUp(() async {
    await setTestPro();
    await SettingsService.reload();
  });

  test('今日涨跌按两天各自汇率及类型汇总，排除隐藏数字币，缺昨日不跨日估算', () {
    final yesterday = sample(1);
    final today = sample(2, usdHkd: 10);
    final delta = today.dailyChange([yesterday], 'USD', includeCrypto: true)!;
    expect(delta.total, -20);
    expect(delta.exchangeRateChange, -20);
    final withDeposit = sample(
      2,
      usdHkd: 10,
      cash: 900,
    ).dailyChange([yesterday], 'USD', includeCrypto: true)!;
    expect(withDeposit.total, -10);
    expect(withDeposit.exchangeRateChange, -20);
    expect(delta.amounts[(kind: 'cash', name: 'Travel')], -20);
    expect(delta.amounts[(kind: 'stock', name: null)], 0);
    expect(delta.amounts.length, 3);
    expect(delta.percent, closeTo(-20 / 116 * 100, .0001));
    expect(
      today.dailyChange([yesterday], 'CNY', includeCrypto: true)!.total,
      -140,
    );
    expect(today.dailyChange([yesterday], 'JPY', includeCrypto: true), isNull);
    expect(
      sample(3).dailyChange([yesterday], 'USD', includeCrypto: true),
      isNull,
    );
    final cleared = PortfolioDay.capture(
      assets: [],
      categories: [],
      stocks: [],
      cryptoUsd: 0,
      now: today.date,
      rates: {'USD': 1},
    )!;
    final removed = cleared.dailyChange(
      [yesterday],
      'USD',
      includeCrypto: false,
    )!;
    expect(removed.total, -111);
    expect(removed.exchangeRateChange, isNull);
    expect(removed.amounts.length, 2);
    expect(removed.amounts[(kind: 'stock', name: null)], -11);
    expect(removed.amounts.values.reduce((a, b) => a + b), removed.total);
  });

  test('原币、便士、分类和快照汇率可复算；不保存交易明细', () {
    final row = sample(1);
    expect(row.total('USD'), 116);
    expect(row.total('CNY'), 812);
    expect(row.total('USD', includeCrypto: false), 111);
    expect(row.total('JPY'), isNull);
    expect(row.amounts.length, 4);
    final data = jsonEncode(row.toJson());
    expect(data, isNot(contains('private-entry')));
    expect(data, isNot(contains('TEST')));
    final decoded = PortfolioDay.fromJson(jsonDecode(data));
    expect(decoded.amounts, equals(row.amounts));
    expect(decoded.amounts.keys.any((k) => k.name == 'Travel'), isTrue);
    expect(decoded.total('HKD'), 928);
    expect(sample(2, usdHkd: 10).total('USD'), 96);
    expect(decoded.total('USD'), 116);
    expect(decoded.source, row.source);
    expect(
      PortfolioDay.capture(
        assets: [],
        categories: [],
        stocks: [stock(currency: 'EUR')],
        cryptoUsd: 0,
        now: DateTime.now(),
        rates: {'USD': 1},
      ),
      isNull,
    );
    expect(
      PortfolioDay.capture(
        assets: [],
        categories: [],
        stocks: [],
        cryptoUsd: double.nan,
        now: DateTime.now(),
        rates: {'USD': 1},
      ),
      isNull,
    );
  });

  test('两台设备各自离线采样，同日选最新完整快照，反复同步不叠加', () async {
    final cloud = await Directory('${dir.path}/cloud').create();
    AssetHistory store(String name) =>
        AssetHistory('${dir.path}/$name', support: () async => dir);
    final a = store('phone'), b = store('tablet');
    await a.observe(sample(1));
    await b.observe(sample(2));
    await a.observe(sample(3, hour: 10, cash: 400));
    await b.observe(sample(3, hour: 13, cash: 480));
    a.store.cloudDirectory = cloud.path;
    b.store.cloudDirectory = cloud.path;
    await a.read();
    await b.read();
    for (final peer in [a, b, a]) {
      final days = await peer.read();
      expect(days.map((d) => d.day), [
        '2026-12-01',
        '2026-12-02',
        '2026-12-03',
      ]);
      expect(days.last.total('USD'), 76);
      expect(await peer.store.conflicts(unresolvedOnly: true), isEmpty);
    }
    await a.observe(sample(3, hour: 14, cash: 720));
    expect((await b.read()).last.total('USD'), 106);
    final fresh = store('new')..store.cloudDirectory = cloud.path;
    expect((await fresh.read()).last.total('USD'), 106);
    for (final code in ['USD', 'CNY']) {
      final local = await Directory('${dir.path}/old$code').create();
      await File('${local.path}/portfolio_daily_$code.json')
          .writeAsString('[{"day":"2026-11-30","value":99}]');
      final migrated = AssetHistory(
        local.path,
        support: () async => local,
        cloudDirectory: cloud.path,
      );
      expect(await migrated.read(), hasLength(4));
    }
    expect((await fresh.read()).first.legacy, {'USD': 99, 'CNY': 99});
  });

  test('旧版总额只能查看原有币种，新一天可以跨币种查看', () async {
    final old = await Directory('${dir.path}/legacy').create();
    await File('${old.path}/portfolio_daily_USD.json')
        .writeAsString('[{"day":"2026-11-30","value":99}]');
    final history = AssetHistory(old.path, support: () async => old);
    final rows = await history.observe(sample(1));
    expect(rows.first.total('USD'), 99);
    expect(rows.first.total('CNY'), isNull);
    expect(rows.first.amounts, isEmpty);
    expect(rows.last.total('CNY'), 812);
  });

  test('导出与恢复保留整日原币和汇率；旧备份、损坏备份、事务失败不破坏历史', () async {
    await IcloudStorage.portfolioDays(sample(4));
    final backup = jsonDecode(
      jsonEncode(await BackupService.exportAll()),
    ) as Map<String, dynamic>;
    expect(backup['portfolioHistory'], [sample(4).toJson()]);
    await IcloudStorage.portfolioDays(sample(5));
    final old = {...backup}..remove('portfolioHistory');
    expect(await BackupService.importAll(old, throwOnError: true), isTrue);
    expect(await IcloudStorage.portfolioDays(), hasLength(2));
    for (final rows in [
      [sample(4).toJson(), sample(4).toJson()],
      [
        {
          ...sample(4).toJson(),
          'rates': {'USD': 1, 'HKD': 0},
        },
      ],
      [
        {...sample(4).toJson(), 'day': '2026-02-30'},
      ],
      [
        {
          ...sample(4).toJson(),
          'amounts': [
            {'kind': 'crypto', 'value': 1, 'currency': 'EUR'},
          ],
        },
      ],
    ]) {
      expect(
        await BackupService.importAll({...backup, 'portfolioHistory': rows}),
        isFalse,
      );
      expect(await IcloudStorage.portfolioDays(), hasLength(2));
    }
    await expectLater(
      IcloudStorage.importAtomically(() async {
        await IcloudStorage.restorePortfolio([sample(8)]);
        throw StateError('fault');
      }),
      throwsStateError,
    );
    expect((await IcloudStorage.portfolioDays()).last.day, '2026-12-05');
    expect(await BackupService.importAll(backup, throwOnError: true), isTrue);
    expect((await IcloudStorage.portfolioDays()).single.total('CNY'), 812);
    expect(await BackupService.rollbackFromBackup(throwOnError: true), isTrue);
    expect(await IcloudStorage.portfolioDays(), hasLength(2));
    expect(BackupExportPolicy.isReservedName(portfolioStateFile), isTrue);
  });
}
