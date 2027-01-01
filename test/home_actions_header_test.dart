import 'package:assets/widgets/common/app_glass.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:assets/l10n/l10n.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/section_title.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';

AnimatedHomeHeader header({
  double page = 0,
  VoidCallback? exitDemo,
  ValueChanged<String>? selected,
  DateTime? updated,
}) => AnimatedHomeHeader(
  page: page,
  onExitDemo: exitDemo,
  analysisUpdatedAt: updated,
  analysisTitle: L10n.t('analysisTitle'),
  onSelectCurrency: (_) => selected?.call('currency'),
  stockTitle: L10n.t('tabStock'),
  stockUpdatedAt: updated ?? DateTime(2026, 12, 9, 21, 30),
  cryptoUpdatedAt: updated,
  cryptoTitle: L10n.t('cryptoTitle'),
  assetUpdatedAt: updated,
  assetTitle: L10n.t('tabAsset'),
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
  testWidgets('投研和股票切换时标题、更新时间和菜单同步切换', (tester) async {
    L10n.applyLanguage('zh');
    final news = DateTime.now();
    final stock = news.subtract(const Duration(minutes: 15));
    for (final research in [true, false]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnimatedHomeHeader(
              page: research ? -1 : 1,
              stockTitle: '股票',
              assetTitle: '钱包',
              cryptoTitle: '加密货币',
              stockUpdatedAt: stock,
              researchUpdatedAt: news,
              researchActions: const Icon(Icons.settings_outlined),
              onSwitchWallet: () {},
              onSelectCurrency: (_) {},
              onBackup: () {},
              onSettings: () {},
              onPrivacy: () {},
            ),
          ),
        ),
      );
      expect(
        find.text(research ? L10n.t('exploreTitle') : '股票'),
        findsOneWidget,
      );
      expect(
        find.textContaining(AppDateTime.headerTime(research ? news : stock)),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('home-actions-menu')),
        research ? findsNothing : findsOneWidget,
      );
    }
  });

  testWidgets('钱包两页的时间独立显示在切换标题后，点时钟不会切换页面', (tester) async {
    var switches = 0;
    final now = DateTime.now();
    for (final crypto in [false, true]) {
      final at = crypto ? now.subtract(const Duration(minutes: 5)) : now;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnimatedHomeHeader(
              page: 2,
              stockTitle: '股票',
              assetTitle: '钱包',
              cryptoTitle: '加密货币',
              assetUpdatedAt: now,
              cryptoUpdatedAt: at,
              showCrypto: crypto,
              onSwitchWallet: () => switches++,
              onSelectCurrency: (_) {},
              onBackup: () {},
              onSettings: () {},
              onPrivacy: () {},
            ),
          ),
        ),
      );
      final clock = find.byIcon(Icons.schedule_rounded);
      expect(
        tester.getRect(clock).left,
        greaterThan(tester.getRect(find.text(crypto ? '钱包' : '加密货币')).right),
      );
      expect(find.textContaining(AppDateTime.headerTime(at)), findsOneWidget);
      await tester.tap(clock);
      await tester.pumpAndSettle();
      expect(find.textContaining(AppDateTime.headerTime(at)), findsNothing);
      expect(switches, 0);
      await tester.tap(clock);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('钱包和股票的更多菜单均不显示管理分类', (tester) async {
    final taps = <String>[];
    for (final page in [0.0, 2.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: header(page: page, selected: taps.add),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-actions-menu')));
      await tester.pumpAndSettle();
      expect(find.text('管理分类'), findsNothing);
      expect(find.text(L10n.t('homeMenuDisplayCurrency')), findsOneWidget);
      expect(find.text(L10n.t('walletAllActivity')), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(taps, isEmpty);
  });
  testWidgets('默认显示更新时间，收起后跨页保留，内容位置不变', (tester) async {
    L10n.applyLanguage('zh');
    final initial = L10n.deviceLocale;
    addTearDown(() => L10n.deviceLocale = initial);
    L10n.deviceLocale = const Locale('en', 'GB');
    Future<void> show(double page) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                header(page: page),
                const SizedBox(height: 4),
                const SizedBox(
                  key: ValueKey('summary-card-boundary'),
                  height: 100,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(0);
    final summary = find.byKey(const ValueKey('summary-card-boundary'));
    final top = tester.getTopLeft(summary);
    final updated = find.text('最近更新 2026/12/9 21:30');
    expect(updated, findsOneWidget);
    expect(top.dy, 52);
    await tester.tap(find.byIcon(Icons.schedule_rounded));
    await tester.pumpAndSettle();
    expect(updated, findsNothing);
    expect(tester.getTopLeft(summary), top);
    await show(.5);
    await show(1);
    await show(0);
    expect(updated, findsNothing);
    await tester.tap(find.text('股票'));
    await tester.pumpAndSettle();
    expect(updated, findsOneWidget);
    await show(1);
    expect(find.textContaining('最近更新'), findsNothing);
    await show(0);
    expect(updated, findsOneWidget);
    expect(tester.getTopLeft(summary), top);
  });

  testWidgets('四页在简中、香港繁中及英德法西语中共享时间开关，短时间和完整说明都不改变内容位置', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final at = DateTime.now();
    final previous = L10n.deviceLocale;
    addTearDown(() => L10n.deviceLocale = previous);
    for (final language in ['zh', 'zh_Hant', 'en', 'de', 'fr', 'es']) {
      L10n.deviceLocale = language == 'zh_Hant'
          ? const Locale('zh', 'HK')
          : L10n.localeOf(language);
      L10n.applyLanguage(language);
      final time = AppDateTime.headerTime(at);
      final full = L10n.t('homeSubtitleRefresh').replaceAll('{time}', time);
      Future<void> show(int index, double width) async {
        tester.view.physicalSize = Size(width, 768);
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(language),
            home: Scaffold(
              body: Column(
                children: [
                  header(page: index.toDouble(), updated: at),
                  const SizedBox(key: ValueKey('body'), height: 20),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.byKey(const ValueKey('body'))).dy, 48);
        expect(tester.takeException(), isNull, reason: language);
      }

      await show(-1, 1024);
      expect(find.text(full), findsOneWidget);
      await tester.tap(find.byIcon(Icons.schedule_rounded));
      await show(0, 1024);
      expect(find.textContaining(time), findsNothing);
      await tester.tap(find.byIcon(Icons.schedule_rounded));
      for (var index = -1; index <= 2; index++) {
        await show(index, 1024);
        expect(find.text(full), findsOneWidget);
      }
      await show(0, 420);
      expect(find.textContaining(time), findsOneWidget, reason: language);
    }
  });

  testWidgets('加密货币标题在窄屏两倍字号保持单行，点标题能查看跨日时间', (tester) async {
    L10n.applyLanguage('zh');
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final at = DateTime(2024, 1, 1, 14, 8);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: header(page: 1, updated: at)),
      ),
    );
    final title = find.text('加密货币');
    final before = tester.getRect(title);
    expect(before.height, lessThan(60));
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(find.text('最近更新 2024/1/1 14:08'), findsOneWidget);
    expect(tester.getRect(title), before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('分析页窄屏大字体使用浮层，币种通过更多菜单切换', (tester) async {
    L10n.applyLanguage('zh');
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final taps = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: header(page: -1, selected: taps.add)),
      ),
    );
    await tester.pumpAndSettle();
    final title = find.text('分析');
    final before = tester.getRect(title);
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(find.text('最近更新 -'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is PopupMenuItem), findsOneWidget);
    expect(
      find.ancestor(of: find.text('最近更新 -'), matching: find.byType(AppGlass)),
      findsOneWidget,
    );
    expect(tester.getRect(title), before);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('最近更新'), findsNothing);
    expect(find.text('USD'), findsNothing);
    await tester.pumpAndSettle();
    expect(taps, isEmpty);
    final menu = find.byKey(const ValueKey('home-actions-menu'));
    await tester.tapAt(tester.getTopLeft(menu) + const Offset(7, 5));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);
    await tester.tap(find.text('显示币种'));
    await tester.pumpAndSettle();
    expect(taps, ['currency']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('演示和正式四页共用标题和菜单', (tester) async {
    L10n.applyLanguage('zh');
    for (final width in [320.0, 430.0, 1024.0]) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.reset);
      for (final page in [-1.0, 0.0, 1.0, 2.0]) {
        final actions = <String>[];
        Future<List<Rect>> layout(bool demo) async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: header(
                  page: page,
                  selected: actions.add,
                  exitDemo: demo ? () {} : null,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          return [
            tester.getRect(
              find.text(['分析', '股票', '加密货币', '资产'][page.toInt() + 1]),
            ),
            tester.getRect(find.byKey(const ValueKey('home-actions-menu'))),
          ];
        }

        final real = await layout(false);
        expect(await layout(true), real);
        await tester.tap(find.byKey(const ValueKey('home-actions-menu')));
        await tester.pumpAndSettle();
        expect(find.text(L10n.t('homeMenuSettings')), findsNothing);
        await tester.tap(find.text(L10n.t('homeMenuDisplayCurrency')));
        await tester.pumpAndSettle();
        expect(actions, ['currency']);
      }
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('四页标题位置一致且只保留一个玻璃菜单按钮：$brightness', (tester) async {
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
          for (var page = -1; page < 3; page++) {
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.data(brightness),
                home: Scaffold(body: header(page: page.toDouble())),
              ),
            );
            await tester.pumpAndSettle();
            final title = tester.getRect(
              find.text(['分析', '股票', '加密货币', '资产'][page + 1]),
            );
            titlePosition ??= title;
            expect(title.topLeft, titlePosition.topLeft);
            expect(title.height, closeTo(titlePosition.height, .01));
            final menu = find.byKey(const ValueKey('home-actions-menu'));
            expect(find.text('USD'), findsNothing);
            menuPosition ??= tester.getTopLeft(menu);
            expect(tester.getTopLeft(menu), menuPosition);
            expect(find.byType(IconButton), findsOneWidget);
            expect(tester.getSize(menu).height, greaterThanOrEqualTo(44));
            final button = tester.widget<IconButton>(find.byType(IconButton));
            expect(
              button.style?.backgroundColor?.resolve({}),
              Colors.transparent,
            );
            expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
            expect(tester.getSize(menu).width, 48);
            expect(tester.getRect(menu).right, width - 8);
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
        ('显示币种', 'currency', Icons.currency_exchange_rounded),
        ('导入导出', 'backup', Icons.import_export),
        ('设置', 'settings', Icons.settings_outlined),
        ('隐藏金额', 'privacy', Icons.shield_outlined),
        ('显示金额', 'privacy', Icons.shield),
      ]) {
        final count = selections.length;
        await tester.tap(menu);
        await tester.pumpAndSettle();
        expect(find.text(L10n.t('dividendOverviewTitle')), findsNothing);
        final icon = tester.widget<Icon>(
          find.descendant(
            of: find.byWidgetPredicate((w) => w is PopupMenuItem),
            matching: find.byIcon(item.$3),
          ),
        );
        final label = tester.widget<Text>(find.text(item.$1));
        expect(icon.color, label.style!.color);
        expect(icon.size, 20);
        expect(label.style!.fontSize, 15);
        expect(label.style!.fontWeight, FontWeight.w400);
        final option = find.byWidgetPredicate((w) => w is PopupMenuItem).first;
        final bounds = tester.getRect(option);
        final iconBounds = tester.getRect(
          find.byIcon(Icons.currency_exchange_rounded),
        );
        final textBounds = tester.getRect(find.text('显示币种'));
        expect(iconBounds.left - bounds.left, closeTo(12, .01));
        expect(bounds.right - textBounds.right, closeTo(12, 1));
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
          home: Scaffold(body: header(page: -1)),
        ),
      );
      final title = find.text(L10n.t('analysisTitle'));
      final rect = tester.getRect(title);
      final clock = find.byIcon(Icons.schedule_rounded);
      await tester.tap(clock.evaluate().isEmpty ? title : clock);
      await tester.pumpAndSettle();
      expect(
        find.text(L10n.t('homeSubtitleRefresh').replaceAll('{time}', '-')),
        findsOneWidget,
        reason: language,
      );
      expect(tester.getRect(title), rect, reason: language);
      if (find
          .byWidgetPredicate((w) => w is PopupMenuItem)
          .evaluate()
          .isNotEmpty) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tap(title);
      }
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-actions-menu')));
      await tester.pumpAndSettle();
      expect(
        find.text(L10n.t('homeMenuDisplayCurrency')),
        findsOneWidget,
        reason: language,
      );
      for (final key in [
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
