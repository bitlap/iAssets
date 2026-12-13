import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/serde/reliable_settings_store.dart';
import '../support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'first launch does not overwrite a synced preference with a regional default',
    () async {
      final local = await initializeTestStorage();
      final cloud = await Directory.systemTemp.createTemp('initial-cloud-');
      final remote = await Directory.systemTemp.createTemp('initial-device-');
      addTearDown(() async {
        await local.delete(recursive: true);
        await cloud.delete(recursive: true);
        await remote.delete(recursive: true);
      });
      final other = ReliableSettingsStore(
        remote.path,
        syncEnabled: () => true,
        cloudDirectory: cloud.path,
      );
      await other.save({'red_up_green_down': true, 'theme_mode': 'dark'});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('org.bitlap.assets/icloud'),
            (call) async => switch (call.method) {
              'getContainerUrl' => cloud.path,
              'prepareSync' => {'protocol': 1, 'pending': false},
              _ => null,
            },
          );
      expect(
        await SettingsService.getRedUpGreenDown(
          deviceLocale: const Locale('en', 'US'),
        ),
        isTrue,
      );
      expect(await SettingsService.getThemeMode(), 'dark');
      expect(
        (await IcloudStorage.pullSettingsFromCloud())['red_up_green_down'],
        isTrue,
      );
      expect((await other.read())['red_up_green_down'], isTrue);
    },
  );
}
