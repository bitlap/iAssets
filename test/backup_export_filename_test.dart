import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/app_action_button.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/file_browser_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  late Directory dir;
  setUpAll(() async {
    dir = await initializeTestStorage();
    await File('${dir.path}/stocks.json').writeAsString('[]');
  });
  tearDownAll(() => dir.deleteSync(recursive: true));
  tearDown(() => L10n.applyLanguage('zh'));
  testWidgets('导入禁选内部文件，切换目录清除之前的选择', (t) async {
    final backup = File('${dir.path}/backup.JSON');
    final folder = Directory('${dir.path}/folder');
    await t.runAsync(() async {
      await backup.writeAsString('{}');
      await folder.create();
    });
    addTearDown(() {
      backup.deleteSync();
      folder.deleteSync();
    });
    await t.pumpWidget(
      const MaterialApp(home: Scaffold(body: FileBrowserDialog())),
    );
    await waitForTestCondition(
      t,
      () => find.text('stocks.json').evaluate().isNotEmpty,
      description: '加载文件列表',
    );
    ListTile tile(String name) => t.widget<ListTile>(
      find.ancestor(of: find.text(name), matching: find.byType(ListTile)),
    );
    expect(tile('stocks.json').onTap, isNull);
    expect(tile('backup.JSON').onTap, isNotNull);
    expect((tile('backup.JSON').trailing as Icon).icon, Icons.circle_outlined);
    await t.tap(find.text('backup.JSON'));
    await t.pumpAndSettle();
    expect((tile('backup.JSON').trailing as Icon).icon, Icons.check_circle);
    expect(
      t.widget<AppActionButton>(find.byType(AppActionButton)).onTap,
      isNotNull,
    );
    await t.tap(find.text('folder'));
    await t.pumpAndSettle();
    expect(
      t.widget<AppActionButton>(find.byType(AppActionButton)).onTap,
      isNull,
    );
  });
  for (final brightness in Brightness.values) {
    testWidgets('备份导出禁选内部文件，手动输入不可绕过且可改名：$brightness', (tester) async {
      L10n.applyLanguage('zh');
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      AppColors.applyBrightness(brightness);
      addTearDown(() => AppColors.applyBrightness(previous));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: const Scaffold(
            body: FileBrowserDialog(
              isSaveMode: true,
              defaultFileName: 'stocks',
            ),
          ),
        ),
      );
      for (
        var i = 0;
        i < 100 && find.text('stocks.json').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      final tile = tester.widget<ListTile>(
        find.ancestor(
          of: find.text('stocks.json'),
          matching: find.byType(ListTile),
        ),
      );
      expect(tile.onTap, isNull);
      expect(find.text(L10n.t('backupInvalidFileName')), findsOneWidget);
      expect(
        tester.widget<AppActionButton>(find.byType(AppActionButton)).onTap,
        isNull,
      );
      await tester.enterText(find.byType(TextField), 'weekly_backup');
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('backupInvalidFileName')), findsNothing);
      expect(
        tester.widget<AppActionButton>(find.byType(AppActionButton)).onTap,
        isNotNull,
      );
      expect(File('${dir.path}/stocks.json').readAsStringSync(), '[]');
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('所有语言保护提示在窄屏大字体下自然换行且禁用保存', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(language),
          locale: L10n.currentLocale,
          supportedLocales: L10n.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const Scaffold(
            body: FileBrowserDialog(
              isSaveMode: true,
              defaultFileName: 'records',
            ),
          ),
        ),
      );
      for (
        var i = 0;
        i < 100 && find.text('stocks.json').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(
        find.text(L10n.t('backupInvalidFileName')),
        findsOneWidget,
        reason: language,
      );
      expect(
        tester.widget<AppActionButton>(find.byType(AppActionButton)).onTap,
        isNull,
      );
      expect(tester.takeException(), isNull, reason: language);
    }
  });
}
