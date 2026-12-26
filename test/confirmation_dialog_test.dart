import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:assets/config/app_config.dart';
import 'package:assets/config/institution.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/confirm_delete_dialog.dart';
import 'package:assets/widgets/stock/edit_delete_dialogs.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;

import 'support/core_fixtures.dart' show stock;
import 'time_deposit_rollover_test.dart' show host;

void main() {
  testWidgets('股票删除提示区分持仓周期和派息记录，取消不删除', (tester) async {
    L10n.applyLanguage('zh');
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    final sale = DateTime(2026, 12, 3, 15, 30, 47);
    final custom = confirmStockDeletion(
      context,
      stock: stock(custom: true),
      hasDividends: false,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('持仓分析'), findsOneWidget);
    expect(find.textContaining('收益日历'), findsNothing);
    await tester.tap(find.text(AppConfig.btnCancel));
    await tester.pumpAndSettle();
    expect(await custom, isFalse);
    for (final closed in [false, true]) {
      for (final paid in [false, true]) {
        final result = confirmStockDeletion(
          context,
          stock: stock(symbol: 'TEST').openIn('IBKR'),
          closedAt: closed ? sale : null,
          hasDividends: paid,
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('TEST company · TEST'), findsOneWidget);
        expect(find.textContaining(Institution.label('IBKR')), findsOneWidget);
        expect(find.textContaining('无法撤销'), findsOneWidget);
        expect(
          find.textContaining(AppDateTime.timestamp(sale, seconds: true)),
          closed ? findsOneWidget : findsNothing,
        );
        expect(
          find.textContaining('减仓 → 全部卖出'),
          closed ? findsNothing : findsOneWidget,
        );
        expect(
          find.textContaining('持仓分析'),
          closed ? findsNothing : findsOneWidget,
        );
        expect(
          find.textContaining('收益日历'),
          !closed || paid ? findsOneWidget : findsNothing,
        );
        for (final label in ['年度统计', '股息记录']) {
          expect(
            find.textContaining(label),
            paid ? findsOneWidget : findsNothing,
          );
        }
        await tester.tap(find.text(AppConfig.btnCancel));
        await tester.pumpAndSettle();
        expect(await result, isFalse);
      }
    }
  });

  testWidgets('中文删除提示按断句换行，宽屏可合并为一行', (tester) async {
    L10n.applyLanguage('zh');
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      L10n.applyLanguage('zh');
    });
    for (final width in [390.0, 700.0]) {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(width),
          locale: L10n.currentLocale,
          supportedLocales: L10n.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const Scaffold(),
        ),
      );
      await tester.pumpAndSettle();
      final result = confirmStockDeletion(
        tester.element(find.byType(Scaffold)),
        stock: stock(symbol: 'TEST'),
        hasDividends: false,
      );
      await tester.pumpAndSettle();
      final first = find.text('本次持仓及其交易和派息记录');
      final second = find.text('将永久删除，无法撤销。');
      final keep = find.text('若已清仓并想保留记录，');
      final path = find.textContaining('请选择「减仓 → 全部卖出」。');
      expect(first, findsOneWidget);
      expect(second, findsOneWidget);
      expect(keep, findsOneWidget);
      expect(path, findsOneWidget);
      if (width < 500) {
        expect(
          tester.getTopLeft(second).dy,
          greaterThan(tester.getTopLeft(first).dy),
        );
        expect(
          tester.getTopLeft(path).dy,
          greaterThan(tester.getTopLeft(keep).dy),
        );
      } else {
        expect(
          tester.getTopLeft(second).dy,
          closeTo(tester.getTopLeft(first).dy, .01),
        );
        expect(
          tester.getTopLeft(path).dy,
          closeTo(tester.getTopLeft(keep).dy, .01),
        );
      }
      await tester.tap(find.text(AppConfig.btnCancel));
      await tester.pumpAndSettle();
      expect(await result, isFalse);
    }
  });

  testWidgets('31 种语言的股票删除提示使用实际入口名称，窄屏大字可确认', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      L10n.applyLanguage('zh');
    });
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      await tester.pumpWidget(
        MaterialApp(
          locale: L10n.currentLocale,
          supportedLocales: L10n.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const Scaffold(),
        ),
      );
      await tester.pumpAndSettle();
      final result = confirmStockDeletion(
        tester.element(find.byType(Scaffold)),
        stock: stock().openIn('IBKR'),
        hasDividends: true,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining(Institution.label('IBKR')), findsOneWidget);
      for (final key in [
        'analysisCalendar',
        'analysisHoldings',
        'analysisAnnual',
        'dividendOverviewTitle',
        'opReducePosition',
        'entrySellAll',
      ]) {
        expect(
          find.textContaining(L10n.t(key)),
          findsWidgets,
          reason: '$language/$key',
        );
      }
      expect(find.textContaining(RegExp(r'\{\w+\}')), findsNothing);
      final action = find.text(AppConfig.btnDelete);
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      expect(action.hitTestable(), findsOneWidget, reason: language);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(await result, isTrue, reason: language);
      expect(tester.takeException(), isNull, reason: language);
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('确认弹窗在全部语言的小屏大字体下可滚动并返回结果：$brightness', (tester) async {
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      AppColors.applyBrightness(brightness);
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 200);
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(() {
        AppColors.applyBrightness(previous);
        L10n.applyLanguage('zh');
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewInsets();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      for (final language in L10n.languages.keys) {
        L10n.applyLanguage(language);
        bool? confirmed;
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(language),
            theme: AppTheme.data(brightness),
            locale: L10n.currentLocale,
            supportedLocales: L10n.supportedLocales,
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async =>
                      confirmed = await ConfirmDeleteDialog.show(
                        context,
                        title: StockConfig.opClosePosition,
                        content: StockConfig.closeArchiveHint,
                        confirmColor: AppColors.primaryButton,
                        confirmText: AppConfig.btnSave,
                      ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final action = find.text(AppConfig.btnSave);
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: language);
        final button = tester.widget<FilledButton>(
          find.ancestor(of: action, matching: find.byType(FilledButton)),
        );
        expect(button.style!.foregroundColor!.resolve({}), AppColors.onAccent);
        final contrast =
            (AppColors.onAccent.computeLuminance() + .05) /
            (AppColors.primaryButton.computeLuminance() + .05);
        expect(contrast, greaterThanOrEqualTo(4.5));
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(confirmed, isTrue, reason: language);
      }
    });
  }

  testWidgets('删除组件的取消不执行回调，确认仅执行一次', (tester) async {
    var deleted = 0;
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => ConfirmDeleteDialog(
                title: 'Delete asset',
                content: 'Remove this asset?',
                onConfirm: () => deleted++,
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppConfig.btnCancel));
    await tester.pumpAndSettle();
    expect(deleted, 0);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppConfig.btnDelete));
    await tester.pumpAndSettle();
    expect(deleted, 1);
    expect(find.byType(Dialog), findsNothing);
  });
}
