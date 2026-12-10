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
  test(
    'legacy baseline, edits, moves and deletion persist without duplicate records',
    () async {
      final original = CashAccount(
        id: 'cash',
        name: 'Reserve',
        balance: 200,
        currency: 'USD',
      );
      File(
        '${storage.path}/assets.json',
      ).writeAsStringSync(jsonEncode(assetsToJson([original])));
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
    },
  );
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
    final cash = AssetCategory.builtIns.firstWhere((c) => c.id == 'cash');
    await AssetDataManager.saveCategoryState([cash.renamed('原分类')], [cash.id]);
    await IcloudStorage.saveAssets([
      CashAccount(id: 'concurrent-category', balance: 50),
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

  test('内置分类重命名支持未显式设置 categoryId 的资产', () async {
    final cash = AssetCategory.builtIns.firstWhere((c) => c.id == 'cash');
    await IcloudStorage.saveAssets([
      CashAccount(id: 'built-in', balance: 50),
    ], restoredActivity: []);
    await AssetDataManager.saveCategoryState([cash.renamed('日常现金')], [cash.id]);
    final record = (await IcloudStorage.loadAssetActivity()).single;
    expect(record.before!['_categoryName'], isNull);
    expect(record.after!['_categoryName'], '日常现金');
    expect(record.action, 'edit');
  });

  test('分类记录写入失败后保留旧基线，恢复后只补记一次已发生的变化', () async {
    final cash = AssetCategory.builtIns.firstWhere((c) => c.id == 'cash');
    await AssetDataManager.saveCategoryState([cash.renamed('原分类')], [cash.id]);
    await IcloudStorage.saveAssets([
      CashAccount(id: 'retry', balance: 50),
    ], restoredActivity: []);
    await SettingsService.setAssetCategories([cash.renamed('新分类').toJson()]);
    final file = File('${storage.path}/asset_state.json');
    file.renameSync('${file.path}.bak');
    final blocker = Directory(file.path)..createSync();
    await expectLater(
      IcloudStorage.saveAssets([
        CashAccount(id: 'retry', balance: 50),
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
    final cash = AssetCategory.builtIns.firstWhere((c) => c.id == 'cash');
    await AssetDataManager.saveCategoryState(
      [cash.renamed('已保存分类')],
      [cash.id],
    );
    await IcloudStorage.saveAssets([
      CashAccount(id: 'settings-failure', balance: 50),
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

  test('旧状态建立分类基线不补历史，备份恢复保留改名快照', () async {
    await setTestPro();
    final cash = AssetCategory.builtIns.firstWhere((c) => c.id == 'cash');
    await SettingsService.setAssetCategories([cash.renamed('升级前分类').toJson()]);
    await IcloudStorage.saveAssets([
      CashAccount(id: 'legacy-category', balance: 10),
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
    'balances and journal commit atomically and restored records are not regenerated',
    () async {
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
    },
  );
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

  test(
    'newer legacy-device changes reconcile once and damaged state is not overwritten',
    () async {
      await IcloudStorage.saveAssets([CashAccount(id: 'cash', balance: 10)]);
      final legacy = File('${storage.path}/assets.json');
      legacy.writeAsStringSync(
        jsonEncode(assetsToJson([CashAccount(id: 'cash', balance: 20)])),
      );
      legacy.setLastModifiedSync(
        DateTime.now().add(const Duration(seconds: 1)),
      );
      expect(
        ((await IcloudStorage.loadAssets()).single as CashAccount).balance,
        20,
      );
      expect(await IcloudStorage.loadAssetActivity(), hasLength(2));
      expect(
        ((await IcloudStorage.loadAssets()).single as CashAccount).balance,
        20,
      );
      expect(await IcloudStorage.loadAssetActivity(), hasLength(2));
      final state = File('${storage.path}/asset_state.json');
      state.writeAsStringSync('{bad json');
      await expectLater(IcloudStorage.saveAssets([]), throwsFormatException);
      expect(state.readAsStringSync(), '{bad json');
    },
  );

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
