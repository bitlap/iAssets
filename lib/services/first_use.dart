import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'icloud_storage.dart';
import 'settings_service.dart';

/// Check before app startup creates settings, logos or sync documents.
/// Local only. Never infer a new installation from zero current holdings.
class FirstUse {
  static Future<bool> claim({Directory? documents, Directory? support}) async {
    try {
      final root = support ?? await getApplicationSupportDirectory();
      final marker = File('${root.path}/iAssets-guide-seen');
      if (await marker.exists()) return false;
      final docs = documents ?? await getApplicationDocumentsDirectory();
      final fresh =
          await docs.list().isEmpty &&
          !await Directory('${root.path}/iAssetsSync').exists();
      await marker.create(exclusive: true);
      return fresh;
    } on Exception {
      // If storage is unavailable, the guide is still reachable in Settings.
      return false;
    }
  }

  static Future<bool> isEmptyAfterSync() async {
    try {
      await IcloudStorage.loadSettings();
      final settings = await SettingsService.getAll();
      // Startup may have initialized the regional market colors and sync flag.
      if (IcloudStorage.accountChangePending ||
          settings.keys.any(
            (key) =>
                key != SettingsService.keyRedUpGreenDown &&
                key != SettingsService.keySyncSettings,
          )) {
        return false;
      }
      final stocks = await IcloudStorage.loadStockSnapshot();
      if (stocks.stocks.isNotEmpty ||
          stocks.closed.isNotEmpty ||
          stocks.operations.isNotEmpty ||
          stocks.dividends.isNotEmpty) {
        return false;
      }
      return (await IcloudStorage.loadAssets(renewDeposits: false)).isEmpty &&
          (await IcloudStorage.loadAssetActivity()).isEmpty;
    } on Exception {
      return false;
    }
  }
}
