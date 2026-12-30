import 'package:assets/models/asset_activity.dart';
import 'package:assets/models/asset_movement.dart';
import 'package:decimal/decimal.dart';
import 'package:assets/services/asset_data_manager.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/models/asset_category.dart';
import 'package:assets/services/backup_service.dart';

import '../support/pro_fixtures.dart';

import 'dart:convert';
import 'dart:io';

import 'package:assets/models/asset_account.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/serde/converters.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  setUp(() async {
    await SettingsService.setAssetCategories([]);
    for (final file in storage.listSync()) {
      file.deleteSync(recursive: true);
    }
  });
  test('legacy baseline, edits, moves and deletion persist without duplicate records', () async {
    final original = CashAccount(
      id: 'cash',
      name: 'Reserve',
      balance: 200,
      currency: 'USD',
    );
    File('${storage.path}/assets.json')
        .writeAsStringSync(jsonEncode(assetsToJson([original])));
    expect(await IcloudStorage.loadAssetActivity(), isEmpty);
    await IcloudStorage.saveAssets([original]);
    expect(await IcloudStorage.loadAssetActivity(), isEmpty);
    original.balance = 150;
    await IcloudStorage.saveAssets([original]);
    original.sortOrder = 5;
    original.updatedAt = DateTime.now();
    await IcloudStorage.saveAssets([original]);
    original.categoryId = 'custom.travel';
    await IcloudStorage.saveAssets([original]);
    await IcloudStorage.saveAssets([]);
    final records = await IcloudStorage.loadAssetActivity();
    expect(records.map((r) => r.action), ['edit', 'move', 'delete']);
    expect(records.first.before!['balance'], 200);
    expect(records.first.after!['balance'], 150);
    expect(records.last.before!['name'], 'Reserve');
    expect(await IcloudStorage.loadAssets(), isEmpty);
    await IcloudStorage.saveAssets([]);
    expect(await IcloudStorage.loadAssetActivity(), hasLength(3));
  });
  test('资产改名、移动及分类重命名保存独立快照，读取不重复', () async {
    final cash = AssetCategory.builtIns.firstWhere((c) => c.id == 'cash');
    final target = AssetCategory(
      id: 'custom.reserve',
      calculationType: AssetType.cash,
      labelKey: 'cash',
      customName: '备用金',
    );
    await AssetDataManager.saveCategoryState(
      [cash, target],
      [cash.id, target.id],
    );
    final asset = CashAccount(id: 'name-test', name: '旧账户', balance: 100);
    await IcloudStorage.saveAssets([asset], restoredActivity: []);
    asset.name = '新账户';
    await IcloudStorage.saveAssets([asset]);
    final moved = target.moveAsset(asset);
    await IcloudStorage.saveAssets([moved]);
    await AssetDataManager.saveCategoryState(
      [cash, target.renamed('紧急储备')],
      [cash.id, target.id],
    );
    final records = await IcloudStorage.loadAssetActivity();
    expect(records.map((r) => r.action), ['edit', 'move', 'edit']);
    expect(records[0].before!['name'], '旧账户');
    expect(records[0].after!['name'], '新账户');
    expect(records[1].after!['_categoryName'], '备用金');
    expect(records[2].before!['_categoryName'], '备用金');
    expect(records[2].after!['_categoryName'], '紧急储备');
    expect(records[2].before!['balance'], records[2].after!['balance']);
    await IcloudStorage.loadAssetActivity();
    await IcloudStorage.saveAssets([moved]);
    expect(await IcloudStorage.loadAssetActivity(), hasLength(3));
    expect(records[1].after!['_categoryName'], '备用金');
  });

  test('连续并发分类改名保留每一步变化', () async {
    final cash = AssetCategory.custom('Custom cash', AssetType.cash);
    await AssetDataManager.saveCategoryState([cash.renamed('原分类')], [cash.id]);
    await IcloudStorage.saveAssets([
      CashAccount(id: 'concurrent-category', categoryId: cash.id, balance: 50),
    ], restoredActivity: []);
    await Future.wait([
      AssetDataManager.saveCategoryState([cash.renamed('中间分类')], [cash.id]),
      AssetDataManager.saveCategoryState([cash.renamed('最终分类')], [cash.id]),
    ]);
    final records = await IcloudStorage.loadAssetActivity();
    expect(records, hasLength(2));
    expect(records[0].before!['_categoryName'], '原分类');
    expect(records[0].after!['_categoryName'], '中间分类');
    expect(records[1].before!['_categoryName'], '中间分类');
    expect(records[1].after!['_categoryName'], '最终分类');
  });

  test('内置分类拒绝改名且不产生操作记录', () async {
    final cash = AssetCategory.builtIns.firstWhere((c) => c.id == 'cash');
    await IcloudStorage.saveAssets([
      CashAccount(id: 'built-in', balance: 50),
    ], restoredActivity: []);
    expect(() => cash.renamed('日常现金'), throwsStateError);
    expect(await IcloudStorage.loadAssetActivity(), isEmpty);
    expect((await IcloudStorage.loadAssets()).single.categoryKey, cash.id);
  });

  test('分类记录写入失败后保留旧基线，恢复后只补记一次已发生的变化', () async {
    final cash = AssetCategory.custom('Custom cash', AssetType.cash);
    await AssetDataManager.saveCategoryState([cash.renamed('原分类')], [cash.id]);
    await IcloudStorage.saveAssets([
      CashAccount(id: 'retry', categoryId: cash.id, balance: 50),
    ], restoredActivity: []);
    await SettingsService.setAssetCategories([cash.renamed('新分类').toJson()]);
    final file = File('${storage.path}/asset_state.json');
    file.renameSync('${file.path}.bak');
    final blocker = Directory(file.path)..createSync();
    await expectLater(
      IcloudStorage.saveAssets([
        CashAccount(id: 'retry', categoryId: cash.id, balance: 50),
      ], requireSuccess: true),
      throwsA(isA<FileSystemException>()),
    );
    blocker.deleteSync();
    File('${file.path}.bak').renameSync(file.path);
    final records = await IcloudStorage.loadAssetActivity();
    expect(records.single.before!['_categoryName'], '原分类');
    expect(records.single.after!['_categoryName'], '新分类');
    expect(await IcloudStorage.loadAssetActivity(), hasLength(1));
  });

  test('分类设置保存失败不记日志，也不保留未落盘名称', () async {
    final cash = AssetCategory.custom('Custom cash', AssetType.cash);
    await AssetDataManager.saveCategoryState(
      [cash.renamed('已保存分类')],
      [cash.id],
    );
    await IcloudStorage.saveAssets([
      CashAccount(id: 'settings-failure', categoryId: cash.id, balance: 50),
    ], restoredActivity: []);
    final file = File('${storage.path}/settings.json');
    file.renameSync('${file.path}.bak');
    final blocker = Directory(file.path)..createSync();
    await expectLater(
      AssetDataManager.saveCategoryState([cash.renamed('未保存分类')], [cash.id]),
      throwsA(isA<FileSystemException>()),
    );
    blocker.deleteSync();
    File('${file.path}.bak').renameSync(file.path);
    expect(
      (await SettingsService.getAssetCategories()).single['customName'],
      '已保存分类',
    );
    expect(await IcloudStorage.loadAssetActivity(), isEmpty);
  });

  test('同银行多卡备份保留明细顺序、别名、前导零尾号和历史归属', () async {
    await setTestPro();
    final original = CashAccount(
      id: 'legacy',
      institutionId: 'CMB',
      balance: 10,
    );
    final travel = CashAccount(
      id: 'travel',
      institutionId: 'CMB',
      walletCardId: 'trip',
      balance: 20,
    );
    final reserve = CashAccount(
      id: 'reserve',
      institutionId: 'CMB',
      walletCardId: 'trip',
      balance: 30,
    );
    const display = {
      'alias.institution:CMB:card:trip': 'Travel',
      'digits.institution:CMB:card:trip': '0082',
      'members.institution:CMB:card:trip': '["reserve","travel"]',
      'items.banks': '["institution:CMB:card:trip","institution:CMB"]',
    };
    await IcloudStorage.saveAssets([original], restoredActivity: []);
    await IcloudStorage.saveAssets([original, travel, reserve]);
    await SettingsService.saveWalletPreferences(display);
    final backup = await BackupService.exportAll();
    await IcloudStorage.saveAssets([original]);
    await SettingsService.saveWalletPreferences({});
    expect(await BackupService.importAll(backup, throwOnError: true), isTrue);
    final restored = await IcloudStorage.loadAssets();
    expect(restored.map((a) => a.walletCardId), [null, 'trip', 'trip']);
    expect(await SettingsService.walletPreferences(), display);
    final activity = await IcloudStorage.loadAssetActivity();
    expect(
      activity.where((row) => row.after?['walletCardId'] == 'trip'),
      hasLength(2),
    );
    await SettingsService.saveWalletPreferences({});
  });

  test('旧状态建立分类基线不补历史，备份恢复保留改名快照', () async {
    await setTestPro();
    final cash = AssetCategory.custom('Custom cash', AssetType.cash);
    await SettingsService.setAssetCategories([cash.renamed('升级前分类').toJson()]);
    await IcloudStorage.saveAssets([
      CashAccount(id: 'legacy-category', categoryId: cash.id, balance: 10),
    ], restoredActivity: []);
    final file = File('${storage.path}/asset_state.json');
    final old = jsonDecode(file.readAsStringSync()) as List;
    (old.single as Map).remove('categoryNames');
    file.writeAsStringSync(jsonEncode(old));
    expect(await IcloudStorage.loadAssetActivity(), isEmpty);
    await AssetDataManager.saveCategoryState(
      [cash.renamed('升级后分类')],
      [cash.id],
    );
    final before = (await IcloudStorage.loadAssetActivity()).single;
    expect(before.before!['_categoryName'], '升级前分类');
    expect(before.after!['_categoryName'], '升级后分类');
    final backup = await BackupService.exportAll();
    expect(await BackupService.importAll(backup), isTrue);
    final restored = await IcloudStorage.loadAssetActivity();
    expect(restored, hasLength(1));
    expect(restored.single.toJson(), before.toJson());
  });

  test(
    'same-currency movement commits both assets and one retained journal row',
    () async {
      await setTestPro();
      final current = CurrentAccount(
        id: 'current',
        currency: 'CNY',
        balance: 1200.10,
      );
      final wealth = WealthProduct(
        id: 'wealth',
        currency: 'CNY',
        shares: 200,
        nav: 1.25,
      );
      final usd = ProvidentFundAccount(
        id: 'usd',
        currency: 'USD',
        balance: 500,
      );
      await IcloudStorage.saveAssets([
        current,
        wealth,
        usd,
      ], restoredActivity: []);
      final transfer = AssetMovement(
        kind: AssetMovementKind.transfer,
        source: current,
        destination: wealth,
        amount: Decimal.parse('100.10'),
        note: '  划拨  ',
      );
      final saved = await IcloudStorage.recordAssetMovement(transfer);
      expect((saved[0] as CurrentAccount).balance, 1100);
      expect((saved[1] as WealthProduct).shares, 280.08);
      expect((saved[1] as WealthProduct).nav, 1.25);
      expect((saved[2] as ProvidentFundAccount).balance, 500);
      await expectLater(
        IcloudStorage.recordAssetMovement(transfer),
        throwsA(AssetMovementProblem.unavailable),
      );
      await expectLater(
        IcloudStorage.recordAssetMovement(
          AssetMovement(
            kind: AssetMovementKind.transfer,
            source: saved.first,
            destination: usd,
            amount: Decimal.one,
          ),
        ),
        throwsA(AssetMovementProblem.unavailable),
      );
      final row = (await IcloudStorage.loadAssetActivity()).single;
      expect(row.action, 'transfer');
      expect(row.assetId, 'current');
      expect(row.destinationId, 'wealth');
      expect(row.before!['balance'], 1200.10);
      expect(row.after!['balance'], 1100);
      expect(row.destinationBefore!['shares'], 200);
      expect(row.destinationAfter!['shares'], 280.08);
      expect(row.movementAmount, '100.1');
      expect(row.note, '划拨');
      // Build 112 only knows these top-level keys when exporting or editing notes.
      final raw = row.toJson();
      final olderBackup = {
        for (final key in [
          'id',
          'assetId',
          'action',
          'time',
          'before',
          'after',
        ])
          key: raw[key],
        'note': '旧版重新保存',
      };
      final restoredByNewClient = AssetActivity.fromJson(olderBackup);
      expect(restoredByNewClient.destinationAfter, row.destinationAfter);
      expect(restoredByNewClient.movementAmount, row.movementAmount);
      expect(restoredByNewClient.note, '旧版重新保存');
      expect(restoredByNewClient.after, row.after);

      await IcloudStorage.annotateAssetActivity(row.id, '已核对');
      final backup = await BackupService.exportAll();
      await IcloudStorage.saveAssets([], restoredActivity: []);
      expect(await BackupService.importAll(backup), isTrue);
      expect(
        (await IcloudStorage.loadAssetActivity()).single.toJson(),
        row.withNote('已核对').toJson(),
      );
    },
  );

  test(
    'deposit movements use principal and zero principal disables renewal',
    () async {
      final deposit = TimeDeposit(
        id: 'deposit',
        currency: 'CNY',
        principal: 100,
        annualRate: 5,
        autoRenew: true,
      );
      final fund = ProvidentFundAccount(
        id: 'fund',
        currency: 'CNY',
        balance: 100,
      );
      await IcloudStorage.saveAssets([deposit, fund], restoredActivity: []);
      await expectLater(
        IcloudStorage.recordAssetMovement(
          AssetMovement(
            kind: AssetMovementKind.decrease,
            source: deposit,
            amount: Decimal.parse('105'),
          ),
        ),
        throwsA(AssetMovementProblem.insufficient),
      );
      final increased = await IcloudStorage.recordAssetMovement(
        AssetMovement(
          kind: AssetMovementKind.increase,
          source: fund,
          amount: Decimal.parse('0.20'),
        ),
      );
      expect((increased[1] as ProvidentFundAccount).balance, 100.2);
      final reduced = await IcloudStorage.recordAssetMovement(
        AssetMovement(
          kind: AssetMovementKind.decrease,
          source: deposit,
          amount: Decimal.fromInt(100),
        ),
      );
      final updated = reduced.first as TimeDeposit;
      expect(updated.principal, 0);
      expect(updated.annualRate, 5);
      expect(updated.endDate, deposit.endDate);
      expect(updated.autoRenew, isFalse);
      expect((await IcloudStorage.loadAssetActivity()).map((r) => r.action), [
        'increase',
        'decrease',
      ]);
    },
  );

  test('balances and journal commit atomically and restored records are not regenerated', () async {
    await IcloudStorage.saveAssets([CashAccount(id: 'cash', balance: 10)]);
    final history = await IcloudStorage.loadAssetActivity();
    final file = File('${storage.path}/asset_state.json');
    final saved = file.readAsStringSync();
    file.renameSync('${file.path}.bak');
    final blocker = Directory(file.path)..createSync();
    await expectLater(
      IcloudStorage.saveAssets([], requireSuccess: true),
      throwsA(isA<FileSystemException>()),
    );
    blocker.deleteSync();
    File('${file.path}.bak').renameSync(file.path);
    expect(file.readAsStringSync(), saved);
    expect((await IcloudStorage.loadAssets()).single.id, 'cash');
    expect(await IcloudStorage.loadAssetActivity(), hasLength(1));
    await IcloudStorage.saveAssets([
      CashAccount(id: 'cash', balance: 10),
    ], restoredActivity: history);
    expect(await IcloudStorage.loadAssetActivity(), hasLength(1));
  });
  test(
    'notes and deleted snapshots survive backup restoration without new events',
    () async {
      await setTestPro();
      await IcloudStorage.saveAssets([CashAccount(id: 'cash', balance: 25)]);
      await IcloudStorage.saveAssets([]);
      final record = (await IcloudStorage.loadAssetActivity()).last;
      await IcloudStorage.annotateAssetActivity(record.id, 'Account closed');
      expect(await IcloudStorage.loadAssetActivity(), hasLength(2));
      final backup = await BackupService.exportAll();
      await IcloudStorage.saveAssets([], restoredActivity: []);
      expect(await BackupService.importAll(backup), isTrue);
      final restored = await IcloudStorage.loadAssetActivity();
      expect(restored, hasLength(2));
      expect(restored.last.note, 'Account closed');
      expect(restored.last.before!['balance'], 25);
      expect(await IcloudStorage.loadAssets(), isEmpty);
    },
  );

  test('newer legacy mirror cannot replace canonical state; damage cannot be overwritten', () async {
    await IcloudStorage.saveAssets([CashAccount(id: 'cash', balance: 10)]);
    final legacy = File('${storage.path}/assets.json');
    legacy.writeAsStringSync(
      jsonEncode(assetsToJson([CashAccount(id: 'cash', balance: 20)])),
    );
    legacy.setLastModifiedSync(DateTime.now().add(const Duration(seconds: 1)));
    expect(
      ((await IcloudStorage.loadAssets()).single as CashAccount).balance,
      10,
    );
    expect(await IcloudStorage.loadAssetActivity(), hasLength(1));
    expect(
      ((await IcloudStorage.loadAssets()).single as CashAccount).balance,
      10,
    );
    expect(await IcloudStorage.loadAssetActivity(), hasLength(1));
    final state = File('${storage.path}/asset_sync_state.json');
    state.writeAsStringSync('{bad json');
    await expectLater(IcloudStorage.saveAssets([]), throwsFormatException);
    expect(state.readAsStringSync(), '{bad json');
  });

  test('automatic renewals have one durable before/after record', () async {
    await IcloudStorage.saveAssets([
      TimeDeposit(
        id: 'deposit',
        principal: 1000,
        annualRate: 4,
        startDate: DateTime(2026, 1, 1),
        durationMonths: 12,
      ),
    ]);
    final deposit =
        (await IcloudStorage.loadAssets(renewDeposits: false)).single
            as TimeDeposit;
    deposit.autoRenew = true;
    await IcloudStorage.saveAssets([deposit]);
    await IcloudStorage.loadAssets(asOf: DateTime(2027, 1, 1));
    await IcloudStorage.loadAssets(asOf: DateTime(2027, 1, 1));
    final history = await IcloudStorage.loadAssetActivity();
    final renewal = history.where((r) => r.action == 'renew').single;
    expect(renewal.before!['principal'], 1000);
    expect(renewal.after!['principal'], 1040);
  });
}
