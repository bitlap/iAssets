import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/section_title.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

AnimatedHomeHeader header({double page = 0, ValueChanged<String>? selected}) =>
    AnimatedHomeHeader(
      page: page,
      stockTitle: L10n.t('homeTitle'),
      stockSubtitle: '最近更新：2026-12-09 21:30',
      cryptoTitle: L10n.t('cryptoTitle'),
      cryptoSubtitle: '',
      assetTitle: L10n.t('tabAsset'),
      assetSubtitle: '最近更新：2026-12-09 21:30',
      onDividendOverview: () => selected?.call('dividends'),
      onBackup: () => selected?.call('backup'),
      onSettings: () => selected?.call('settings'),
      onPrivacy: () {
        PrivacyService.instance.hideAmounts.value =
            !PrivacyService.instance.hideAmounts.value;
        selected?.call('privacy');
      },
    );

void main() {
  tearDown(() {
    L10n.applyLanguage('zh');
    PrivacyService.instance.hideAmounts.value = false;
  });
  testWidgets('顶部标题到汇总卡片不叠加底部内边距', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final width in [320.0, 1024.0]) {
      for (final scale in [1.0, 2.0]) {
        tester.view.physicalSize = Size(width, 1200);
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: Column(
                  children: [
                    header(),
                    const SizedBox(height: 8),
                    const SizedBox(
                      key: ValueKey('summary-card-boundary'),
                      height: 100,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final subtitle = tester.getRect(
          find.text('最近更新：2026-12-09 21:30').first,
        );
        final summary = tester.getRect(
          find.byKey(const ValueKey('summary-card-boundary')),
        );
        expect(summary.top - subtitle.bottom, closeTo(8, .01));
        expect(tester.takeException(), isNull);
      }
    }
  });
  for (final brightness in Brightness.values) {
    testWidgets('三页标题位置一致且只保留一个菜单按钮：$brightness', (tester) async {
      L10n.applyLanguage('zh');
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final width in [320.0, 390.0, 768.0]) {
        tester.view.physicalSize = Size(width, 1024);
        for (final scale in [1.0, 1.8, 2.0]) {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          Rect? titlePosition;
          Offset? menuPosition;
          for (var page = 0; page < 3; page++) {
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.data(brightness),
                home: Scaffold(body: header(page: page.toDouble())),
              ),
            );
            await tester.pumpAndSettle();
            final title = tester.getRect(find.text(['股票', '数字币', '资产'][page]));
            titlePosition ??= title;
            expect(title.topLeft, titlePosition.topLeft);
            expect(title.height, closeTo(titlePosition.height, .01));
            final menu = find.byKey(const ValueKey('home-actions-menu'));
            menuPosition ??= tester.getTopLeft(menu);
            expect(tester.getTopLeft(menu), menuPosition);
            expect(find.byType(IconButton), findsOneWidget);
            expect(tester.getSize(menu).height, greaterThanOrEqualTo(44));
            // 外层保留 Material 的 48 点触控区域，圆形视觉尺寸为 44 点。
            expect(tester.getSize(menu).width, 48);
            expect(tester.getRect(menu).right, width - 16);
            expect(find.byIcon(Icons.payments_outlined), findsNothing);
            expect(tester.takeException(), isNull);
          }
        }
      }
    });

    testWidgets('快捷菜单带图标并触发对应操作，隐私文案随状态更新：$brightness', (tester) async {
      L10n.applyLanguage('zh');
      final selections = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: Scaffold(body: header(selected: selections.add)),
        ),
      );
      final menu = find.byKey(const ValueKey('home-actions-menu'));
      for (final item in [
        ('股息记录', 'dividends', Icons.payments_outlined),
        ('导入导出', 'backup', Icons.import_export),
        ('系统设置', 'settings', Icons.settings_outlined),
        ('隐藏金额', 'privacy', Icons.shield_outlined),
        ('显示金额', 'privacy', Icons.shield),
      ]) {
        final count = selections.length;
        await tester.tap(menu);
        await tester.pumpAndSettle();
        expect(find.byIcon(item.$3), findsOneWidget);
        final option = find.byWidgetPredicate((w) => w is PopupMenuItem).first;
        final bounds = tester.getRect(option);
        final iconBounds = tester.getRect(find.byIcon(Icons.payments_outlined));
        final textBounds = tester.getRect(find.text('股息记录'));
        expect(iconBounds.left - bounds.left, closeTo(12, .01));
        expect(bounds.right - textBounds.right, closeTo(12, 1));
        expect(
          tester
              .getSize(find.byWidgetPredicate((w) => w is PopupMenuItem).first)
              .width,
          lessThanOrEqualTo(113),
        );
        await tester.tap(find.text(item.$1));
        await tester.pumpAndSettle();
        expect(selections, hasLength(count + 1));
        expect(selections.last, item.$2);
        expect(find.text(item.$1), findsNothing);
      }
      expect(PrivacyService.instance.hideAmounts.value, isFalse);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('股息记录'), findsNothing);
      expect(find.text('股票'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('全部语言的菜单支持窄屏大字体及 RTL', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(language),
          locale: L10n.currentLocale,
          supportedLocales: L10n.supportedLocales,
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(body: header()),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('home-actions-menu')));
      await tester.pumpAndSettle();
      for (final key in [
        'dividendOverviewTitle',
        'homeMenuImportExport',
        'privacyHideAmounts',
        'homeMenuSettings',
      ]) {
        expect(
          find.text(L10n.t(key)),
          findsOneWidget,
          reason: '$language/$key',
        );
      }
      for (final item
          in find.byWidgetPredicate((w) => w is PopupMenuItem).evaluate()) {
        expect(
          tester.getSize(find.byWidget(item.widget)).height,
          greaterThanOrEqualTo(48),
        );
      }
      expect(tester.takeException(), isNull, reason: language);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
  });
}
