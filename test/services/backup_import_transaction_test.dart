import 'dart:async';
import 'dart:io';
import 'package:assets/models/asset_account.dart';
import 'package:assets/services/backup_service.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/serde/converters.dart';
import 'package:assets/services/serde/replicated_document.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/core_fixtures.dart';
import '../support/pro_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUpAll(() async => dir = await initializeTestStorage());
  tearDownAll(() => dir.delete(recursive: true));
  setUp(() async {
    for (final file in dir.listSync()) {
      await file.delete(recursive: true);
    }
    await setTestPro();
    await SettingsService.reload();
    await SettingsService.setSyncSettings(false);
  });
  test(
    'late invalid recovery archive rolls back stocks, settings, assets and the backup',
    () async {
      await IcloudStorage.saveStocks([stock(symbol: 'BEFORE')], {}, {});
      await SettingsService.setDefaultCurrency('EUR');
      await IcloudStorage.saveAssets([CashAccount(id: 'cash', balance: 10)]);
      await File('${dir.path}/backup.bak').writeAsString('prior backup');
      final before = await BackupService.exportAll();
      expect(
        await BackupService.importAll({
          'version': 2, 'stocks': stocksToJson([stock(symbol: 'AFTER')]),
          'operationRecords': [], 'dividendRecords': [],
          'settings': {'default_currency': 'HKD'},
          'assets': assetsToJson([CashAccount(id: 'cash', balance: 99)]),
          // Envelope is valid; business content fails only after all prior scopes are saved.
          'syncRecovery': {
            'stocks': {
              'stock/BAD': [
                RecordVersion(
                  {'bad': 1},
                  {
                    'data': {'symbol': 'BAD'},
                  },
                ).toJson(),
              ],
            },
          },
        }),
        isFalse,
      );
      final after = await BackupService.exportAll();
      before.remove('exportedAt');
      after.remove('exportedAt');
      expect(after, before);
      expect(
        await File('${dir.path}/backup.bak').readAsString(),
        'prior backup',
      );
    },
  );
  test(
    'asset and settings saves queued during import complete after it without deadlock',
    () async {
      await IcloudStorage.saveAssets([CashAccount(id: 'cash', balance: 10)]);
      final entered = Completer<void>(), release = Completer<void>();
      final importing = IcloudStorage.importAtomically(() async {
        entered.complete();
        await release.future;
        await SettingsService.setDefaultCurrency('EUR');
        await IcloudStorage.saveAssets([CashAccount(id: 'cash', balance: 20)]);
      });
      await entered.future;
      final asset = IcloudStorage.saveAssets([
        CashAccount(id: 'cash', balance: 30),
      ]);
      final settings = SettingsService.setDefaultCurrency('HKD');
      release.complete();
      await Future.wait([
        importing,
        asset,
        settings,
      ]).timeout(const Duration(seconds: 10));
      expect(
        ((await IcloudStorage.loadAssets()).single as CashAccount).balance,
        30,
      );
      expect(await SettingsService.getDefaultCurrency(), 'HKD');
    },
  );
}
