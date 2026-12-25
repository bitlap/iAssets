import 'package:assets/widgets/common/form_sheet.dart';
import 'package:assets/widgets/stock/trade_entry_sheet.dart';
import 'package:assets/widgets/stock/search_stock_dialog.dart';
import 'package:assets/widgets/records/records_dialog.dart';
import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/common/backup_dialog.dart';
import 'package:assets/widgets/common/file_browser_dialog.dart';
import 'package:assets/widgets/stock/edit_delete_dialogs.dart';

import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_category.dart';
import 'package:assets/services/crypto/crypto_store.dart';
import 'package:assets/widgets/asset/asset_category_sheet.dart';
import 'package:assets/widgets/asset/asset_dialogs.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/crypto/add_exchange_sheet.dart';
import 'package:assets/widgets/stock/add_stock_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  tearDown(() => L10n.applyLanguage(L10n.langZh));

  for (final brightness in Brightness.values) {
    testWidgets('tablet dialogs center and resize in $brightness', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.display.resetSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      L10n.applyLanguage(L10n.langEn);
      final store = CryptoStore();
      addTearDown(store.dispose);
      final sheets = <String, void Function(BuildContext)>{
        'stock search': (context) => showAppBottomSheet<void>(
          context: context,
          builder: (_) => SearchStockDialog(onStockAdded: (_, _) {}),
        ),
        for (final mode in TradeEntryMode.values)
          'trade ${mode.name} form': (context) => showAppBottomSheet<void>(
            context: context,
            builder: (_) => TradeEntrySheet(stock: stock(), mode: mode),
          ),
        'stock method': showAddStockMethodSheet,
        'custom stock': (context) => showCustomStockSheet(
          context,
          initialCurrency: 'USD',
          existingSymbols: {},
        ),
        'asset type': showAddAssetSheet,
        'asset category': (context) => showAssetCategorySheet(
          context,
          categories: AssetCategory.builtIns,
          onCreate: (_) async => true,
          onRename: (_, _) async => true,
          onDelete: (_) async => true,
        ),
        'stock record selector': (context) => showAppBottomSheet<void>(
          context: context,
          builder: (_) => StockRecordsMenu(stock: stock(), onSelect: (_) {}),
        ),
        'stock records': (context) => showAppBottomSheet<void>(
          context: context,
          builder: (_) => RecordsDialog(
            stock: stock(),
            operationRecords: [trade()],
            dividendRecords: [dividend()],
          ),
        ),
        'stock actions': (context) => showAppBottomSheet<void>(
          context: context,
          builder: (_) => MoreOptionsDialog(
            stock: stock(),
            onAdd: () {},
            onReduce: () {},
            onDelete: () {},
            onDividend: () {},
            onAdjust: () {},
            onChangeAccount: () {},
          ),
        ),
        'backup': (context) => showAppBottomSheet<void>(
          context: context,
          builder: (_) => BackupDialog(rootContext: context),
        ),
        'export file': (context) => FileBrowserDialog.show(
          context,
          isSaveMode: true,
          defaultFileName: 'backup.json',
        ),
        'cash form': (context) =>
            showCashAssetDialog(context, defaultCurrency: 'USD', assetCount: 0),
        'current form': (context) => showCurrentAssetDialog(
          context,
          defaultCurrency: 'USD',
          assetCount: 0,
        ),
        'provident form': (context) => showProvidentFundAssetDialog(
          context,
          defaultCurrency: 'USD',
          assetCount: 0,
        ),
        'deposit form': (context) => showTimeDepositDialog(
          context,
          defaultCurrency: 'USD',
          assetCount: 0,
        ),
        'wealth form': (context) => showWealthProductDialog(
          context,
          defaultCurrency: 'USD',
          assetCount: 0,
        ),
        'exchange': (context) => showAddExchangeSheet(context, store),
      };
      for (final entry in sheets.entries) {
        tester.view.display.size = const Size(768, 1024);
        tester.view.physicalSize = const Size(768, 1024);
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(entry.key),
            theme: AppTheme.data(brightness),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => entry.value(context),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        // 文件浏览器的目录读取使用真实文件系统，需要退出测试虚拟时钟。
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
          if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
        }
        await tester.pumpAndSettle();
        // Resize an already open route: rotation and Split View must also adapt.
        for (final size in const [
          Size(768, 1024),
          Size(1024, 768),
          Size(1366, 1024),
          Size(600, 900),
          Size(390, 844),
        ]) {
          tester.view.physicalSize = size;
          await tester.pumpAndSettle();
          expect(find.byType(BottomSheet), findsNothing);
          final rect = tester.getRect(find.byType(AppSheetDialog));
          expect(
            (rect.center - size.center(Offset.zero)).distance,
            lessThan(.01),
            reason: entry.key,
          );
          expect(
            rect.width,
            (size.width - 32).clamp(0, 560),
            reason: entry.key,
          );
          expect(rect.height, lessThan(size.height), reason: entry.key);
          expect(tester.takeException(), isNull, reason: entry.key);
        }
        if (entry.key == 'cash form' ||
            entry.key == 'stock actions' ||
            entry.key == 'stock records') {
          tester.view.physicalSize = const Size(390, 1100);
          await tester.pumpAndSettle();
          final originalHeight = tester
              .getSize(find.byType(AppSheetDialog))
              .height;
          tester.view.physicalSize = const Size(390, 1500);
          await tester.pumpAndSettle();
          expect(
            tester.getSize(find.byType(AppSheetDialog)).height,
            closeTo(originalHeight, .01),
            reason: entry.key,
          );
        }
        if (entry.key.endsWith('form') || entry.key == 'export file') {
          tester.view.physicalSize = const Size(320, 568);
          tester.view.viewInsets = const FakeViewPadding(bottom: 260);
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '${entry.key}: keyboard',
          );
          tester.view.resetViewInsets();
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    });
  }
}
