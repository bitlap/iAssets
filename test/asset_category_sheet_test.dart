import 'package:assets/widgets/common/app_popup_menu.dart';
import 'package:assets/config/asset_config.dart';
import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/asset_category.dart';
import 'package:assets/widgets/asset/asset_category_sheet.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('默认分类没有改名菜单，模板与自定义分类仍可改名：$brightness', (tester) async {
      L10n.applyLanguage('en');
      AppColors.applyBrightness(brightness);
      addTearDown(() {
        L10n.applyLanguage('zh');
        AppColors.applyBrightness(Brightness.light);
      });
      final template = AssetCategory.globalTemplates.first;
      final custom = AssetCategory.custom('My category', AssetType.cash);
      AssetCategory? renamed;
      String? newName;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAssetCategorySheet(
                  context,
                  categories: [
                    for (final c in AssetCategory.builtIns)
                      AssetCategory.fromJson({
                        ...c.toJson(),
                        'customName': '定期存款',
                      })!,
                    template,
                    custom,
                  ],
                  onCreate: (_) async => true,
                  onRename: (category, name) async {
                    renamed = category;
                    newName = name;
                    return true;
                  },
                  onDelete: (_) async => true,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Time Deposit'), findsOneWidget);
      expect(find.text('定期存款'), findsNothing);
      expect(find.byType(AppPopupMenuButton<String>), findsNWidgets(2));
      for (final label in ['Property', 'My category']) {
        final index = label == 'Property' ? 0 : 1;
        final menu = find.byType(AppPopupMenuButton<String>).at(index);
        await tester.ensureVisible(menu);
        await tester.tap(menu);
        await tester.pumpAndSettle();
        await tester.tap(find.text(AssetConfig.categoryRename));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '$label renamed');
        await tester.pump();
        await tester.tap(find.text(AssetConfig.categorySave));
        await tester.pumpAndSettle();
        expect(renamed?.id, label == 'Property' ? template.id : custom.id);
        expect(newName, '$label renamed');
        expect(find.text('$label renamed'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final scenario in [
    (Brightness.dark, 320.0, 1.4, 'zh'),
    (Brightness.light, 1024.0, 1.0, 'zh'),
    (Brightness.dark, 320.0, 2.0, 'de'),
  ]) {
    testWidgets('估值方式菜单与输入框等宽并支持选择：$scenario', (tester) async {
      L10n.applyLanguage(scenario.$4);
      AppColors.applyBrightness(scenario.$1);
      tester.view.physicalSize = Size(scenario.$2, 1000);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scenario.$3;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        L10n.applyLanguage('zh');
      });
      AssetCategory? created;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(scenario.$1),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAssetCategorySheet(
                  context,
                  categories: AssetCategory.builtIns,
                  onCreate: (category) async {
                    created = category;
                    return true;
                  },
                  onRename: (_, _) async => true,
                  onDelete: (_) async => true,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(AssetConfig.categoryCustom));
      await tester.tap(find.text(AssetConfig.categoryCustom));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Preview');
      final selector = find.byType(AppFilterDropdown<AssetType>);
      await tester.ensureVisible(selector);
      await tester.tap(selector);
      await tester.pumpAndSettle();
      final option = find.text(AssetConfig.categoryValueNav).last;
      final bounds = tester.getRect(
        find.ancestor(of: option, matching: find.byType(IntrinsicWidth)).first,
      );
      final fieldBounds = tester.getRect(selector);
      expect(bounds.overlaps(fieldBounds), isFalse);
      expect(bounds.width, closeTo(fieldBounds.width, 1));
      expect(bounds.left, closeTo(fieldBounds.left, 1));
      expect(bounds.left, greaterThanOrEqualTo(0));
      expect(bounds.right, lessThanOrEqualTo(scenario.$2));
      await tester.ensureVisible(option);
      await tester.pumpAndSettle();
      await tester.tap(option.hitTestable());
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(L10n.t('btnSave')));
      await tester.pump();
      await tester.tap(find.text(L10n.t('btnSave')));
      await tester.pumpAndSettle();
      expect(created?.calculationType, AssetType.wealthProduct);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('custom category can be created on a narrow English screen', (
    tester,
  ) async {
    L10n.applyLanguage(L10n.langEn);
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      L10n.applyLanguage(L10n.langZh);
    });
    AssetCategory? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  selected = await showAssetCategorySheet(
                    context,
                    categories: AssetCategory.builtIns,
                    onCreate: (_) async => true,
                    onRename: (_, _) async => true,
                    onDelete: (_) async => true,
                  );
                },
                child: const Text('Add'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Custom Category'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Custom Category'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Property');
    await tester.pump();
    await tester.tap(find.text(L10n.t('btnSave')));
    await tester.pumpAndSettle();
    expect(selected?.customName, 'Property');
    expect(selected?.calculationType, AssetType.cash);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'region menu stays in the window and shows only selected region templates',
    (tester) async {
      final previousLocale = L10n.deviceLocale;
      L10n.deviceLocale = const Locale('en', 'US');
      L10n.applyLanguage(L10n.langEn);
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        L10n.deviceLocale = previousLocale;
        L10n.applyLanguage(L10n.langZh);
      });
      AssetCategory? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  selected = await showAssetCategorySheet(
                    context,
                    categories: AssetCategory.builtIns,
                    onCreate: (_) async => true,
                    onRename: (_, _) async => true,
                    onDelete: (_) async => true,
                  );
                },
                child: const Text('Add'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(find.text('Investment Product'), findsOneWidget);
      expect(find.text('Provident Fund'), findsNothing);

      await tester.tap(find.text('Templates'));
      await tester.pumpAndSettle();
      expect(find.text('United States'), findsOneWidget);
      expect(find.text('401(k) / IRA'), findsOneWidget);
      expect(find.text('Other Assets'), findsNothing);
      expect(find.text('Property'), findsNothing);
      expect(find.text('Provident Fund'), findsNothing);

      final selector = find.byKey(
        const ValueKey('asset-template-region-selector'),
      );
      await tester.tap(selector);
      await tester.pumpAndSettle();
      // 内容高度自适应后，菜单按可用空间选择展开方向。
      final menuTop = tester
          .getTopLeft(find.byType(PopupMenuItem<String>).first)
          .dy;
      final menuBottom = tester
          .getBottomLeft(find.byType(PopupMenuItem<String>).last)
          .dy;
      expect(menuTop, greaterThanOrEqualTo(0));
      expect(menuBottom, lessThanOrEqualTo(568));
      await tester.tap(find.text('Mainland China').last);
      await tester.pumpAndSettle();
      expect(find.text('Provident Fund'), findsOneWidget);
      expect(find.text('401(k) / IRA'), findsNothing);
      expect(find.text('Other Assets'), findsNothing);

      await tester.tap(selector);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hong Kong').last);
      await tester.pumpAndSettle();
      expect(find.text('MPF'), findsOneWidget);
      expect(find.text('Provident Fund'), findsNothing);

      await tester.tap(selector);
      await tester.pumpAndSettle();
      await tester.tap(find.text('General').last);
      await tester.pumpAndSettle();
      expect(find.text('Property'), findsOneWidget);
      expect(find.text('Other Assets'), findsOneWidget);
      expect(find.text('MPF'), findsNothing);

      await tester.tap(selector);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mainland China').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Provident Fund'));
      await tester.pumpAndSettle();
      expect(selected?.id, 'providentFund');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('rename category remains usable in a narrow dark dialog', (
    tester,
  ) async {
    L10n.applyLanguage(L10n.langEn);
    final previousBrightness = AppColors.isDark
        ? Brightness.dark
        : Brightness.light;
    AppColors.applyBrightness(Brightness.dark);
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      AppColors.applyBrightness(previousBrightness);
      L10n.applyLanguage(L10n.langZh);
    });

    String? renamed;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                renamed = await showRenameAssetCategoryDialog(
                  context,
                  AssetCategory.custom('Old name', AssetType.cash),
                );
              },
              child: const Text('Rename'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'New name');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(renamed, 'New name');
    expect(tester.takeException(), isNull);
  });
}
