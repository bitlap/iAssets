import 'dart:io';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/serde/reliable_profit_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'partial local legacy files cannot hide a pending cloud profit download',
    () async {
      final local = await initializeTestStorage();
      final cloud = await Directory.systemTemp.createTemp(
        'profit-placeholder-',
      );
      addTearDown(() async {
        await local.delete(recursive: true);
        await cloud.delete(recursive: true);
      });
      var pending = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('org.bitlap.assets/icloud'),
            (call) async => switch (call.method) {
              'getContainerUrl' => cloud.path,
              'prepareSync' => {'pending': pending},
              _ => null,
            },
          );
      final daily = File('${local.path}/profit_history_daily.json');
      const content = '[{"time":"2026-12-12T14:00:00.000Z","totalProfit":12}]';
      await daily.writeAsString(content);
      await File(
        '${local.path}/settings.json',
      ).writeAsString('{"sync_settings":true}');
      await SettingsService.reload();
      await SettingsService.setSyncSettings(true);
      await expectLater(
        IcloudStorage.loadDailyProfitHistory(),
        throwsA(
          isA<PlatformException>().having(
            (e) => e.code,
            'code',
            'cloud_pending',
          ),
        ),
      );
      expect(await daily.readAsString(), content);
      expect(
        await File('${local.path}/$profitSyncStateFile').exists(),
        isFalse,
      );
      expect(
        await Directory('${cloud.path}/$profitSyncStateFile.replicas').exists(),
        isFalse,
      );
      // 下载就绪后同一次重新同步迁入三种数据，而不是忽略刚到达的旧文件。
      await File(
        '${cloud.path}/profit_history_intraday.json',
      ).writeAsString('[{"time":"2026-12-13T14:00:00.000Z","totalProfit":15}]');
      await File(
        '${cloud.path}/today_baseline.json',
      ).writeAsString('{"day":"2026-12-13","baseline":10}');
      pending = false;
      await IcloudStorage.retrySync();
      expect(
        (await IcloudStorage.loadDailyProfitHistory()).single.totalProfit,
        12,
      );
      expect(
        (await IcloudStorage.loadIntradayProfitHistory()).single.totalProfit,
        15,
      );
      expect(await IcloudStorage.loadTodayBaseline(), ('2026-12-13', 10));
    },
  );
}
