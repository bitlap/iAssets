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
  setUp(() {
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
