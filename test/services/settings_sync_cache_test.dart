import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/serde/reliable_settings_store.dart';

import '../support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'a second settings save must not revert an unseen remote field',
    () async {
      final local = await initializeTestStorage();
      final cloud = await Directory.systemTemp.createTemp('settings-cloud-');
      final remote = await Directory.systemTemp.createTemp('settings-device-');
      addTearDown(() async {
        await local.delete(recursive: true);
        await cloud.delete(recursive: true);
        await remote.delete(recursive: true);
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('org.bitlap.assets/icloud'),
            (call) async => switch (call.method) {
              'getContainerUrl' => cloud.path,
              'prepareSync' => {'protocol': 1, 'pending': false},
              _ => null,
            },
          );
      await SettingsService.setThemeMode('system');
      final b = ReliableSettingsStore(
        remote.path,
        syncEnabled: () => true,
        cloudDirectory: cloud.path,
      );
      final base = await b.read();
      await b.save({...base, 'theme_mode': 'dark'});
      await SettingsService.setDefaultCurrency('EUR');
      expect(await SettingsService.getThemeMode(), 'dark');
      await SettingsService.setSortColumn('name');
      await IcloudStorage.loadSettings();
      expect(await SettingsService.getThemeMode(), 'dark');
      expect((await b.read())['theme_mode'], 'dark');
      await Future.wait([
        SettingsService.setSortAscending(true),
        SettingsService.setDefaultFeeValue(9),
        SettingsService.setDefaultCurrency('HKD'),
      ]);
      await IcloudStorage.loadSettings();
      expect(await SettingsService.getSortAscending(), isTrue);
      expect(await SettingsService.getDefaultFeeValue(), 9);
      expect(await SettingsService.getDefaultCurrency(), 'HKD');
      expect(await SettingsService.getThemeMode(), 'dark');
      final oldGeneration = SettingsService.syncGeneration;
      await SettingsService.setDefaultCurrency('EUR');
      expect(
        SettingsService.acceptSynchronized({
          'default_currency': 'USD',
        }, generation: oldGeneration),
        isFalse,
      );
      expect(await SettingsService.getDefaultCurrency(), 'EUR');
    },
  );
}
