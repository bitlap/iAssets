import 'dart:convert';
import 'dart:io';

import 'package:assets/models/asset_account.dart';
import 'package:assets/models/asset_category.dart';
import 'package:assets/services/asset_history.dart';
import 'package:assets/services/asset_data_manager.dart';
import 'package:assets/services/backup_service.dart';
import 'package:assets/services/backup_export_policy.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/sample_write_result.dart';
import 'package:assets/services/serde/replicated_document.dart';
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
  test('跨日比较明确返回基准日，跳过旧版总额、未来及缺汇率记录', () {
    final before = sample(1);
    final today = sample(5, cash: 880);
    final older = PortfolioDay.fromJson({
      'day': '2026-12-04',
      'totals': {'USD': 120.0},
    });
    final comparison = today.comparison(
      [sample(6), before, older, today, sample(2)],
      'USD',
      includeCrypto: true,
    )!;
    expect(comparison.base.day, '2026-12-02');
    expect(comparison.change.total, closeTo(10, 0.01));
    expect(
      today.dailyChange([before, older], 'USD', includeCrypto: true),
      isNull,
    );
    expect(today.comparison([before], 'JPY', includeCrypto: true), isNull);
    expect(
      today
          .comparison([before, sample(4)], 'USD', includeCrypto: true)!
          .base
          .day,
      '2026-12-04',
    );
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  test('总资产快照按设备日期分组，UTC 输入保留原采样时刻', () {
    final local = DateTime(2026, 12, 28, 0, 5);
    final snapshot = PortfolioDay.capture(
      assets: const [],
      categories: const [],
      stocks: const [],
      cryptoUsd: 0,
      now: local.toUtc(),
      rates: const {'USD': 1},
    )!;
    expect(snapshot.day, '2026-12-28');
    expect(snapshot.captured, local.toUtc());
  });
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

  test('今日涨跌按两天各自汇率及类型汇总，排除隐藏加密货币，缺昨日不跨日估算', () {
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

  test('从免费版切到 Pro 时不把新增估值范围当成今日涨幅', () {
    final free = PortfolioDay.capture(
      assets: [CashAccount(id: 'cash', currency: 'USD', balance: 100)],
      categories: [],
      stocks: [],
      cryptoUsd: 0,
      cryptoIncluded: false,
      now: DateTime(2026, 12, 1, 14),
      rates: {'USD': 1},
    )!;
    final pro = PortfolioDay.capture(
      assets: [CashAccount(id: 'cash', currency: 'USD', balance: 110)],
      categories: [],
      stocks: [],
      cryptoUsd: 500,
      cryptoIncluded: true,
      now: DateTime(2026, 12, 2, 14),
      rates: {'USD': 1},
    )!;
    expect(PortfolioDay.fromJson(free.toJson()).cryptoIncluded, isFalse);
    expect(pro.dailyChange([free], 'USD', includeCrypto: true), isNull);
    final legacy = PortfolioDay.fromJson(
      free.toJson()..remove('cryptoIncluded'),
    );
    expect(pro.dailyChange([legacy], 'USD', includeCrypto: true), isNull);
    expect(pro.dailyChange([free], 'USD', includeCrypto: false)?.total, 10);
  });

  test('总览拒绝跨过本地午夜、超时与设备时间回拨的采样', () {
    final started = DateTime(2026, 12, 25, 23, 59);
    expect(
      isCurrentPortfolioSample(started, DateTime(2026, 12, 25, 23, 59, 30)),
      isTrue,
    );
    expect(isCurrentPortfolioSample(started, DateTime(2026, 12, 26)), isFalse);
    expect(
      isCurrentPortfolioSample(started, DateTime(2026, 12, 25, 22, 59)),
      isFalse,
    );
    expect(
      isCurrentPortfolioSample(
        DateTime(2026, 12, 25, 9),
        DateTime(2026, 12, 25, 9, 15),
      ),
      isFalse,
    );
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

  test('多设备拒绝缺资产或不同加密货币账户的快照，免费设备仍可记录', () async {
    final cloud = await Directory('${dir.path}/coverage-cloud').create();
    AssetHistory store(String label) => AssetHistory(
      '${dir.path}/$label',
      support: () async => dir,
      cloudDirectory: cloud.path,
    );
    final phone = store('coverage-phone');
    final tablet = store('coverage-tablet');
    PortfolioDay sampleAt(
      int hour, {
      bool include = true,
      String account = 'wallet-a',
      bool includeSavings = true,
    }) => PortfolioDay.capture(
      assets: [
        CashAccount(id: 'checking', balance: 100.0 * hour),
        if (includeSavings) CashAccount(id: 'saving', balance: 50),
      ],
      categories: [],
      stocks: [],
      cryptoUsd: include ? 500 : 0,
      cryptoIncluded: include,
      cryptoCoverage: include ? storageFingerprint(account) : null,
      now: DateTime(2026, 12, 8, hour),
      rates: {'USD': 1},
    )!;

    final first = sampleAt(10);
    expect(await phone.recordSample(first), SampleWriteResult.written);
    expect(await phone.recordSample(first), SampleWriteResult.deduplicated);
    expect(
      await tablet.recordSample(sampleAt(11, includeSavings: false)),
      SampleWriteResult.skippedIncomplete,
    );
    expect(
      await tablet.recordSample(sampleAt(12, account: 'wallet-b')),
      SampleWriteResult.skippedIncomplete,
    );
    expect(
      await tablet.recordSample(sampleAt(13, include: false)),
      SampleWriteResult.written,
    );
    expect((await phone.read()).single.total('USD'), 1550);
    expect(
      (await phone.read(includeCrypto: false)).single
          .total('USD', includeCrypto: false),
      1350,
    );
    expect(await tablet.recordSample(sampleAt(14)), SampleWriteResult.written);
    expect((await phone.read()).single.total('USD'), 1950);

    expect(
      await tablet.recordSample(
        sampleAt(11),
        startedAt: DateTime(2026, 12, 8, 11),
      ),
      SampleWriteResult.skippedIncomplete,
    );
    final blocked = File('${dir.path}/blocked-path')
      ..writeAsStringSync('fixture');
    final broken = AssetHistory(
      '${blocked.path}/ledger',
      support: () async => dir,
    );
    expect(await broken.recordSample(first), SampleWriteResult.failed);
  });

  test('多设备允许已同步的资产增删，拒绝覆盖范围不同的落后设备', () async {
    final cloud = await Directory('${dir.path}/causal-coverage-cloud').create();
    AssetHistory peer(String name) => AssetHistory(
      '${dir.path}/causal-$name',
      support: () async => dir,
      cloudDirectory: cloud.path,
    );
    final one = peer('one'), two = peer('two'), stale = peer('stale');
    final empty = ReplicatedDocument();
    final before = empty.apply('one', {}, {'checking': 100});
    final added = before.apply('one', before.visible, {
      'checking': 100,
      'save': 50,
    });
    final removed = added.apply('two', added.visible, {'save': 50});
    final incomplete = empty.apply('stale', {}, {'checking': 100});
    PortfolioDay observation(int hour, ReplicatedDocument version) =>
        PortfolioDay.capture(
          assets: [
            for (final entry in version.visible.entries)
              CashAccount(
                id: entry.key,
                currency: 'USD',
                balance: (entry.value as int).toDouble(),
              ),
          ],
          categories: [],
          stocks: [],
          cryptoUsd: 0,
          cryptoIncluded: false,
          now: DateTime(2026, 12, 20, hour),
          rates: {'USD': 1},
        )!.withLedgerRevision(PortfolioDay.ledgerVersion(version, empty));
    expect(
      await one.recordSample(observation(9, before)),
      SampleWriteResult.written,
    );
    expect(
      await two.recordSample(observation(10, added)),
      SampleWriteResult.written,
    );
    expect((await one.read()).single.total('USD'), 150);
    expect(
      await one.recordSample(observation(11, removed)),
      SampleWriteResult.written,
    );
    expect(
      await stale.recordSample(observation(12, incomplete)),
      SampleWriteResult.skippedIncomplete,
    );
    expect((await two.read()).single.total('USD'), 50);
  });

  test('更早的离线未配置设备不能遮盖已核验的加密货币余额', () async {
    final cloud = await Directory('${dir.path}/empty-wallet-cloud').create();
    final one = AssetHistory(
      '${dir.path}/empty-wallet',
      support: () async => dir,
    );
    final two = AssetHistory(
      '${dir.path}/funded-wallet',
      support: () async => dir,
    );
    PortfolioDay capture(int hour, bool configured) => PortfolioDay.capture(
      assets: [CashAccount(id: 'cash', currency: 'USD', balance: 100)],
      categories: [],
      stocks: [],
      cryptoUsd: configured ? 500 : 0,
      cryptoIncluded: true,
      cryptoConfigured: configured,
      cryptoCoverage: storageFingerprint(configured),
      now: DateTime(2026, 12, 21, hour),
      rates: {'USD': 1},
    )!;
    expect(
      await one.recordSample(capture(9, false)),
      SampleWriteResult.written,
    );
    expect(
      await two.recordSample(capture(10, true)),
      SampleWriteResult.written,
    );
    one.store.cloudDirectory = two.store.cloudDirectory = cloud.path;
    await one.read();
    await two.read();
    expect((await one.read()).single.total('USD'), 600);
    expect((await two.read()).single.total('USD'), 600);
  });

  test('离线设备的不同覆盖范围同步后不替换既有快照', () async {
    final cloud = await Directory('${dir.path}/offline-coverage-cloud')
        .create();
    final phone = AssetHistory(
      '${dir.path}/offline-phone',
      support: () async => dir,
    );
    final tablet = AssetHistory(
      '${dir.path}/offline-tablet',
      support: () async => dir,
    );
    PortfolioDay sampleAt(int hour, double crypto, String account) =>
        PortfolioDay.capture(
          assets: [CashAccount(id: 'cash', balance: 100)],
          categories: [],
          stocks: [],
          cryptoUsd: crypto,
          cryptoIncluded: true,
          cryptoCoverage: storageFingerprint(account),
          now: DateTime(2026, 12, 9, hour),
          rates: {'USD': 1},
        )!;
    expect(
      await phone.recordSample(sampleAt(10, 500, 'wallet-a')),
      SampleWriteResult.written,
    );
    expect(
      await tablet.recordSample(sampleAt(12, 0, 'no-wallet')),
      SampleWriteResult.written,
    );
    phone.store.cloudDirectory = cloud.path;
    tablet.store.cloudDirectory = cloud.path;
    await phone.read();
    await tablet.read();
    expect((await phone.read()).single.total('USD'), 600);
    expect((await tablet.read()).single.total('USD'), 600);
  });

  test('云端启用时首次下载、账号未确认或来源报错均跳过写入', () {
    expect(
      canSampleCloudSources(
        syncEnabled: true,
        available: false,
        pending: false,
        sourceError: false,
      ),
      isFalse,
    );
    expect(
      canSampleCloudSources(
        syncEnabled: true,
        available: true,
        pending: true,
        sourceError: false,
      ),
      isFalse,
    );
    expect(
      canSampleCloudSources(
        syncEnabled: true,
        available: true,
        pending: false,
        sourceError: true,
      ),
      isFalse,
    );
    expect(
      canSampleCloudSources(
        syncEnabled: true,
        available: true,
        pending: false,
        sourceError: false,
      ),
      isTrue,
    );
    expect(
      canSampleCloudSources(
        syncEnabled: false,
        available: false,
        pending: false,
        sourceError: false,
      ),
      isTrue,
    );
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
  test('旧行情有效时，余额和加密货币变化均可推进今日采样', () async {
    await IcloudStorage.saveStocks([], {}, {});
    final clock = DateTime.now();
    final quoteTime = clock.subtract(const Duration(seconds: 10));
    for (final (cash, crypto) in [
      (100.0, 20.0),
      (110.0, 20.0),
      (110.0, 25.0),
    ]) {
      await IcloudStorage.saveAssets([
        CashAccount(id: 'checking', currency: 'USD', balance: cash),
      ]);
      final (assets, _, _) = await AssetDataManager.loadCategoryState();
      final startedAt = DateTime.now();
      final frame = PortfolioDay.current(
        assets,
        [],
        [],
        crypto,
        cryptoIncluded: true,
        cryptoConfigured: true,
        cryptoCoverage: storageFingerprint('test-wallet'),
      )!;
      expect(
        await IcloudStorage.recordPortfolioSample(
          frame,
          startedAt,
          quoteStartedAt: quoteTime,
          assetSource: IcloudStorage.assetSnapshotFor(assets)!,
        ),
        SampleWriteResult.written,
      );
      expect(
        (await IcloudStorage.portfolioDays()).last.total('USD'),
        cash + crypto,
      );
    }
  });

  test('持仓覆盖没变化也不能用旧股数写入总览', () async {
    await IcloudStorage.saveStocks(
      [stock()],
      {
        'TEST': [trade()],
      },
      {},
    );
    final old = await IcloudStorage.loadStockSnapshot();
    final (assets, _, _) = await AssetDataManager.loadCategoryState();
    final started = DateTime.now();
    final frame = PortfolioDay.current(
      assets,
      [],
      old.stocks,
      0,
      cryptoIncluded: false,
    )!;
    await IcloudStorage.saveStocks(
      [stock(shares: 20)],
      {
        'TEST': [trade(shares: 20)],
      },
      {},
    );
    expect(
      PortfolioDay.ledgerScope(
        assets,
        (await IcloudStorage.loadStockSnapshot()).stocks,
      ),
      frame.ledgerCoverage,
    );
    expect(
      await IcloudStorage.recordPortfolioSample(
        frame,
        started,
        stockSource: old,
        assetSource: IcloudStorage.assetSnapshotFor(assets)!,
      ),
      SampleWriteResult.skippedIncomplete,
    );
  });
}
