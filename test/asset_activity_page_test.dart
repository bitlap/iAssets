import 'dart:io';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/widgets/asset/asset_activity_page.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/core_fixtures.dart';
import 'time_deposit_rollover_test.dart' show host, settleStorage;

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  tearDown(() => L10n.applyLanguage('zh'));
  testWidgets('资产记录筛选和详情支持全部语言的窄屏大字体', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      await IcloudStorage.saveAssets([], restoredActivity: []);
      await IcloudStorage.saveAssets([
        CashAccount(id: 'cash', name: '日常备用金', balance: 200),
      ]);
    });
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      await tester.pumpWidget(
        host(
          const MediaQuery(
            data: MediaQueryData(
              size: Size(320, 900),
              textScaler: TextScaler.linear(1.4),
            ),
            child: AssetActivityPage(),
          ),
        ),
      );
      await settleStorage(tester);
      expect(tester.takeException(), isNull, reason: language);
      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(TextField));
      expect(tester.takeException(), isNull, reason: '$language/详情');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
  for (final brightness in Brightness.values) {
    testWidgets(
      'deleted asset details and editable notes survive navigation in $brightness',
      (tester) async {
        L10n.applyLanguage('zh');
        AppColors.applyBrightness(brightness);
        tester.view.physicalSize = const Size(320, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.runAsync(() async {
          await IcloudStorage.saveAssets([], restoredActivity: []);
          await IcloudStorage.saveAssets([
            CashAccount(id: 'cash', name: '日常备用金', balance: 200),
          ]);
          await IcloudStorage.saveAssets([]);
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: const AssetActivityPage(),
          ),
        );
        await settleStorage(tester);
        await tester.tap(find.byType(ListTile).first);
        await tester.pumpAndSettle();
        expect(find.text('变更前'), findsOneWidget);
        await tester.ensureVisible(find.byType(TextField));
        await tester.enterText(find.byType(TextField), '账户已停用');
        await tester.ensureVisible(find.text('保存备注'));
        await tester.tap(find.text('保存备注'));
        for (
          var i = 0;
          i < 150 && find.text('资产操作记录').evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        await settleStorage(tester);
        expect(find.text('资产操作记录'), findsOneWidget);
        await tester.tap(find.byType(ListTile).first);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byType(TextField));
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          '账户已停用',
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }
}
