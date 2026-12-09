import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_category.dart';
import 'package:assets/widgets/asset/asset_category_sheet.dart';
import 'package:assets/widgets/asset/asset_dialogs.dart';
import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_option_tile.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/backup_dialog.dart';
import 'package:assets/widgets/common/currency_selector.dart';
import 'package:assets/widgets/stock/add_stock_sheet.dart';
import 'package:assets/widgets/stock/edit_delete_dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  tearDown(() => L10n.applyLanguage('zh'));

  for (final brightness in Brightness.values) {
    for (final scale in [1.0, 1.8]) {
      testWidgets('弹窗选项间距一致：$brightness / $scale', (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
        AppColors.applyBrightness(brightness);
        addTearDown(() => AppColors.applyBrightness(previous));
        L10n.applyLanguage('zh');
        await tester.runAsync(() async {
          await File('${storage.path}/backup.bak').writeAsString('{}');
        });
        final menus = <String, (int, void Function(BuildContext))>{
          'backup': (
            3,
            (context) => showAppBottomSheet<void>(
              context: context,
              builder: (_) => BackupDialog(rootContext: context),
            ),
          ),
          'stock actions': (
            4,
            (context) => showAppBottomSheet<void>(
              context: context,
              builder: (_) => MoreOptionsDialog(
                stock: stock(),
                onAdd: () {},
                onReduce: () {},
                onDelete: () {},
                onDividend: () {},
              ),
            ),
          ),
          'stock method': (2, showAddStockMethodSheet),
          'asset type': (5, showAddAssetSheet),
          'asset category': (
            AssetCategory.builtIns.length,
            (context) => showAssetCategorySheet(
              context,
              categories: AssetCategory.builtIns,
              usedCategoryIds: {for (final c in AssetCategory.builtIns) c.id},
              onCreate: (_) async => true,
              onRename: (_, _) async => true,
              onDelete: (_) async => true,
            ),
          ),
          'currency': (
            0,
            (context) => CurrencySelector.show(
              context: context,
              selectedCurrency: 'USD',
              onCurrencyChanged: (_) {},
            ),
          ),
        };
        for (final entry in menus.entries) {
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey(entry.key),
              theme: AppTheme.data(brightness),
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => entry.value.$2(context),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Open'));
          for (var i = 0; i < 20; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
          }
          await tester.pumpAndSettle();
          final rows = find.byType(ListTile);
          if (entry.value.$1 > 0) {
            expect(rows, findsNWidgets(entry.value.$1), reason: entry.key);
          } else {
            expect(rows.evaluate().length, greaterThan(1));
          }
          for (var i = 0; i < rows.evaluate().length; i++) {
            final rect = tester.getRect(rows.at(i));
            expect(rect.height, greaterThanOrEqualTo(AppOptionSpacing.height));
            if (i > 0) {
              final previous = tester.getRect(rows.at(i - 1));
              expect(
                rect.top - previous.bottom,
                closeTo(1, .01),
                reason: '${entry.key}: 第 $i 项之前不应额外留白',
              );
            }
          }
          expect(tester.takeException(), isNull, reason: entry.key);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        }
      });
    }
  }
}
