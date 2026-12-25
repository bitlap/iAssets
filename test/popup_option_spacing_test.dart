import 'dart:io';
import 'dart:math' as math;

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_category.dart';
import 'package:assets/widgets/asset/asset_category_sheet.dart';
import 'package:assets/widgets/asset/asset_dialogs.dart';
import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_option_tile.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_popup_menu.dart';
import 'package:assets/widgets/records/records_dialog.dart';
import 'package:assets/widgets/common/backup_dialog.dart';
import 'package:assets/widgets/stock/add_stock_sheet.dart';
import 'package:assets/widgets/stock/edit_delete_dialogs.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  tearDown(() => L10n.applyLanguage('zh'));

  for (final (width, scale, language, brightness) in [
    (390.0, 1.0, 'zh', Brightness.light),
    (1024.0, 1.0, 'zh', Brightness.dark),
    (320.0, 2.0, 'en', Brightness.dark),
    (1024.0, 2.0, 'de', Brightness.light),
  ]) {
    testWidgets('股票浮窗无标题，首尾对称并适应长文案 $width / $language', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 844);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      L10n.applyLanguage(language);
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      AppColors.applyBrightness(brightness);
      addTearDown(() => AppColors.applyBrightness(previous));
      for (final menu in [
        StockRecordsMenu(anchored: true, stock: stock(), onSelect: (_) {}),
        MoreOptionsDialog(
          anchored: true,
          stock: stock(),
          onChangeAccount: () {},
          onAdjust: () {},
          onDelete: () {},
        ),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: Scaffold(
              body: Center(
                child: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => showAnchoredPanel<void>(
                      context: context,
                      constraints: const BoxConstraints(maxWidth: 280),
                      child: menu,
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final rows = find.byType(AppSheetAction);
        final count = menu is StockRecordsMenu ? 2 : 3;
        expect(rows, findsNWidgets(count));
        expect(find.textContaining('TEST'), findsNothing);
        expect(
          find.descendant(of: find.byWidget(menu), matching: find.byType(Text)),
          findsNWidgets(count),
        );
        final panel = tester.getRect(find.byWidget(menu));
        expect(tester.getRect(rows.first).top - panel.top, closeTo(4, .01));
        if (tester.getRect(rows.last).bottom > panel.bottom) {
          await tester.drag(find.byWidget(menu), Offset(0, -panel.height));
          await tester.pumpAndSettle();
        }
        expect(rows.last.hitTestable(), findsOneWidget);
        expect(
          panel.bottom - tester.getRect(rows.last).bottom,
          closeTo(4, .01),
        );
        final labels = find.descendant(
          of: rows,
          matching: find.byType(RichText),
        );
        final longestLabel = tester
            .renderObjectList<RenderParagraph>(labels)
            .map((label) => label.getMaxIntrinsicWidth(double.infinity))
            .reduce(math.max);
        // 左右内边距、图标、箭头和两侧间隔。
        const rowDecorationWidth = 12.0 * 2 + 32 + 18 + 8 * 2;
        expect(
          panel.width,
          closeTo(math.min(280, longestLabel + rowDecorationWidth), .01),
        );
        for (var i = 0; i < count; i++) {
          final rect = tester.getRect(rows.at(i));
          expect(
            rect.height,
            scale == 1 ? closeTo(48, .01) : greaterThanOrEqualTo(48),
          );
          if (i > 0) {
            expect(
              rect.top - tester.getRect(rows.at(i - 1)).bottom,
              closeTo(1, .01),
            );
          }
        }
        expect(tester.takeException(), isNull);
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
      }
    });
  }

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
            3,
            (context) => showAppBottomSheet<void>(
              context: context,
              builder: (_) => MoreOptionsDialog(
                stock: stock(),
                onDelete: () {},
                onAdjust: () {},
                onChangeAccount: () {},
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
