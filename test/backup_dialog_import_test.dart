import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/services/backup_service.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/utils/center_toast.dart';
import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/common/backup_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';
import 'support/pro_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUpAll(() async {
    dir = await initializeTestStorage();
    await setTestPro();
    await SettingsService.setSyncSettings(false);
  });
  tearDownAll(() => dir.delete(recursive: true));

  testWidgets('备份弹窗关闭后完成导入和回滚，只显示一次真实结果', (t) async {
    const name = '0-export.json';
    await t.runAsync(() async {
      await IcloudStorage.commitStocks(
        [stock(symbol: 'OLD').copyWith(institutionId: 'IBKR')],
        {
          'OLD': [trade()],
          'PAST': [trade()],
        },
        {},
      );
      await BackupService.exportToFile('${dir.path}/$name', throwOnError: true);
      await IcloudStorage.commitStocks(
        [stock(symbol: 'NEW')],
        {
          'NEW': [trade()],
        },
        {},
      );
    });
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAppBottomSheet<void>(
                context: context,
                builder: (_) => BackupDialog(rootContext: context),
              ),
              child: const Text('backup'),
            ),
          ),
        ),
      ),
    );
    Future<void> tapLabel(String label) async {
      final target = find.text(label);
      await waitForTestCondition(
        t,
        () => target.evaluate().isNotEmpty,
        description: label,
      );
      await t.ensureVisible(target.last);
      await t.pumpAndSettle();
      await t.tap(target.last);
      if (label == StockConfig.backupImport) {
        await drainTestStorage(t, waitForSpinner: true);
      }
      await t.pumpAndSettle();
    }

    Future<void> verify(String confirm, String message, String symbol) async {
      final revision = IcloudStorage.dataRevision.value;
      final toast = CenterToast.revision;
      await tapLabel(confirm);
      expect(find.byType(BackupDialog), findsNothing);
      await waitForTestCondition(
        t,
        () => CenterToast.revision > toast,
        description: message,
        timeout: const Duration(seconds: 30),
        ioStep: const Duration(milliseconds: 1),
        pumpStep: const Duration(milliseconds: 1),
      );
      await t.pump(const Duration(milliseconds: 250));
      expect(IcloudStorage.dataRevision.value, revision + 1);
      expect(
        await t.runAsync(
          () async => (await IcloudStorage.loadStocks()).$1.single.symbol,
        ),
        symbol,
      );
      expect(find.text(message), findsOneWidget);
      expect(CenterToast.revision, toast + 1);
      await t.pump(CenterToast.duration);
      await t.pumpAndSettle();
      await drainTestStorage(t);
    }

    await tapLabel('backup');
    await tapLabel(StockConfig.backupImport);
    await tapLabel(name);
    await verify(
      StockConfig.fileBrowserImportConfirm,
      StockConfig.backupImportSuccess,
      'OLD',
    );
    await tapLabel('backup');
    await tapLabel(StockConfig.backupRollback);
    await verify(
      StockConfig.btnConfirmRollback,
      StockConfig.backupRollbackSuccess,
      'NEW',
    );
  });
}
