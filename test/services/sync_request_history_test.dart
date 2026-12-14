import 'dart:io';
import 'package:assets/services/backup_export_policy.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/serde/sync_request_history.dart';
import 'package:assets/services/serde/reliable_profit_store.dart';
import 'package:assets/models/stock_model.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'history is persistent and a failed attempt retains the last success',
    () async {
      final dir = await Directory.systemTemp.createTemp('sync-history-');
      addTearDown(() => dir.delete(recursive: true));
      final store = SyncRequestHistoryStore('${dir.path}/new-directory');
      expect((await store.read()).completedAt, isNull);
      final first = DateTime.utc(2026, 12, 13, 8);
      final completed = first.add(const Duration(seconds: 3));
      await store.record(first);
      expect((await store.read()).completedAt, isNull);
      await store.record(completed, completed: true);
      final later = first.add(const Duration(hours: 1));
      await store.record(later);
      final restored = await SyncRequestHistoryStore(
        '${dir.path}/new-directory',
      ).read();
      expect(restored.attemptedAt, later);
      expect(restored.completedAt, completed);
      expect(
        BackupExportPolicy.fileNameForInput('sync_request_history'),
        isNull,
      );
    },
  );

  test(
    'completion retains the current request start even if the initial write was unavailable',
    () async {
      final dir = await Directory.systemTemp.createTemp('sync-history-');
      addTearDown(() => dir.delete(recursive: true));
      final store = SyncRequestHistoryStore(dir.path);
      final start = DateTime.utc(2026, 12, 13, 10);
      await store.record(
        start.add(const Duration(seconds: 2)),
        completed: true,
        attemptedAt: start,
      );
      expect((await store.read()).attemptedAt, start);
    },
  );

  test('corrupt history is reported and kept intact', () async {
    final dir = await Directory.systemTemp.createTemp('sync-history-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/$syncRequestHistoryFile');
    await file.writeAsString('{damaged');
    final store = SyncRequestHistoryStore(dir.path);
    await expectLater(store.read(), throwsFormatException);
    await expectLater(store.record(DateTime.now()), throwsFormatException);
    expect(await file.readAsString(), '{damaged');
  });

  test(
    'only a successful enabled resync updates completion; cache reads and failures do not',
    () async {
      final dir = await initializeTestStorage();
      final cloud = await Directory.systemTemp.createTemp(
        'sync-history-cloud-',
      );
      addTearDown(() async {
        await dir.delete(recursive: true);
        await cloud.delete(recursive: true);
      });
      var available = true, pending = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('org.bitlap.assets/icloud'),
            (call) async => switch (call.method) {
              'getContainerUrl' => available ? cloud.path : null,
              'prepareSync' => {'pending': pending},
              _ => null,
            },
          );
      await SettingsService.reload();
      await SettingsService.setSyncSettings(true);
      await IcloudStorage.saveStocks([stock()], {}, {});
      await IcloudStorage.saveAssets([]);
      expect((await IcloudStorage.syncRequestHistory()).completedAt, isNull);
      final peerDir = await Directory('${dir.path}/profit-peer').create();
      final peer = ReliableProfitStore(
        peerDir.path,
        cloudDirectory: cloud.path,
      );
      await peer.saveHistory('daily', [
        ProfitSnapshot(time: DateTime.utc(2026, 12, 12), totalProfit: 12),
      ]);
      await peer.saveHistory('intraday', [
        ProfitSnapshot(time: DateTime.utc(2026, 12, 13), totalProfit: 15),
      ]);
      await peer.saveBaseline('2026-12-13', 10);
      final one = IcloudStorage.retrySync(), two = IcloudStorage.retrySync();
      expect(identical(one, two), isTrue);
      await one;
      final synced = await IcloudStorage.exportProfitHistory();
      expect((synced['daily'] as List).single['totalProfit'], 12);
      expect((synced['intraday'] as List).single['totalProfit'], 15);
      expect((synced['baselines'] as List).single['baseline'], 10);
      expect(
        await Directory('${cloud.path}/$profitSyncStateFile.replicas').exists(),
        isTrue,
      );
      final success = await IcloudStorage.syncRequestHistory();
      expect(success.attemptedAt, isNotNull);
      expect(success.completedAt, isNotNull);
      expect(success.completedAt!.isBefore(success.attemptedAt!), isFalse);
      await IcloudStorage.loadStockSnapshot();
      expect(
        (await IcloudStorage.syncRequestHistory()).completedAt,
        success.completedAt,
      );
      available = false;
      await expectLater(
        IcloudStorage.retrySync(),
        throwsA(isA<PlatformException>()),
      );
      final failed = await IcloudStorage.syncRequestHistory();
      expect(failed.completedAt, success.completedAt);
      expect(failed.attemptedAt!.isAfter(success.attemptedAt!), isTrue);
      available = true;
      pending = true;
      await expectLater(
        IcloudStorage.retrySync(),
        throwsA(isA<PlatformException>()),
      );
      expect(
        (await IcloudStorage.syncRequestHistory()).completedAt,
        success.completedAt,
      );
      await SettingsService.setSyncSettings(false);
      final disabled = await IcloudStorage.syncRequestHistory();
      await IcloudStorage.retrySync();
      expect(
        (await IcloudStorage.syncRequestHistory()).attemptedAt,
        disabled.attemptedAt,
      );
      // 本机时间记录异常不会阻止真实数据同步；下次正常记录后恢复显示。
      pending = false;
      final path = '${dir.path}/iAssetsSync/$syncRequestHistoryFile';
      await File(path).rename('$path.saved');
      await Directory(path).create();
      await SettingsService.setSyncSettings(true);
      await IcloudStorage.retrySync();
      await expectLater(
        IcloudStorage.syncRequestHistory(),
        throwsA(isA<FileSystemException>()),
      );
      await Directory(path).delete();
      await File('$path.saved').rename(path);
      await IcloudStorage.retrySync();
      expect(
        (await IcloudStorage.syncRequestHistory()).completedAt!.isAfter(
          success.completedAt!,
        ),
        isTrue,
      );
    },
  );
}
