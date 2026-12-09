import 'dart:io';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/widgets/stock/trade_entry_sheet.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/core_fixtures.dart';
import 'time_deposit_rollover_test.dart' show host;

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  tearDown(() => L10n.applyLanguage('zh'));
  testWidgets(
    'filled actions keep readable white text and uniform field spacing in both themes',
    (tester) async {
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      addTearDown(() => AppColors.applyBrightness(previous));
      for (final brightness in Brightness.values) {
        AppColors.applyBrightness(brightness);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: Scaffold(
              body: TradeEntrySheet(stock: stock(), mode: TradeEntryMode.open),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final button = find.byKey(const ValueKey('trade-submit'));
        final surface = tester.widget<Container>(
          find.descendant(of: button, matching: find.byType(Container)).first,
        );
        final label = tester.widget<Text>(
          find.descendant(of: button, matching: find.byType(Text)),
        );
        expect(label.data, L10n.t('btnSave'));
        final background = (surface.decoration! as BoxDecoration).color!;
        final foreground = label.style!.color!;
        expect(background, AppColors.primaryButton);
        expect(
          (foreground.computeLuminance() + .05) /
              (background.computeLuminance() + .05),
          greaterThanOrEqualTo(4.5),
        );
        for (final pair in [
          ('trade-price-group', 'trade-shares-group'),
          ('trade-shares-group', 'trade-fee-group'),
        ]) {
          final before = tester.getRect(find.byKey(ValueKey(pair.$1)));
          final after = tester.getRect(find.byKey(ValueKey(pair.$2)));
          expect(after.top - before.bottom, closeTo(AppFormSpacing.field, .01));
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    },
  );
  testWidgets('全部语言的派息和减仓表单适配窄屏及大字体', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      for (final mode in [TradeEntryMode.dividend, TradeEntryMode.reduce]) {
        await tester.pumpWidget(
          host(
            MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 900),
                textScaler: TextScaler.linear(1.4),
              ),
              child: TradeEntrySheet(stock: stock(shares: 100), mode: mode),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('trade-fee-group')),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$language/$mode');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    }
  });

  Future<void> open(WidgetTester tester, TradeEntrySheet sheet) async {
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              builder: (_) => sheet,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  for (final brightness in Brightness.values) {
    for (final editing in [false, true]) {
      testWidgets('派息税率菜单贴合字段并保存选择：$brightness/edit=$editing', (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
        AppColors.applyBrightness(brightness);
        addTearDown(() => AppColors.applyBrightness(previous));
        DividendRecord? saved;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: Scaffold(
              body: TradeEntrySheet(
                stock: stock(shares: 100),
                mode: TradeEntryMode.dividend,
                dividend: editing
                    ? DividendRecord(
                        date: DateTime(2026, 12, 1),
                        amount: 2,
                        shares: 100,
                        taxRate: .23,
                        currency: 'USD',
                      )
                    : null,
                onDividend: (record) => saved = record,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (!editing) {
          await tester.enterText(find.byType(TextField).first, '2');
        }
        final field = find.byType(DropdownButtonFormField<double>);
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        final anchor = tester.getRect(field);
        await tester.tap(field);
        await tester.pumpAndSettle();
        final option = find.text('20.00%').last;
        final menu = find
            .ancestor(of: option, matching: find.byType(Material))
            .first;
        final bounds = tester.getRect(menu);
        expect(bounds.left, greaterThanOrEqualTo(anchor.left - 1));
        expect(bounds.right, lessThanOrEqualTo(anchor.right + 1));
        expect(bounds.height, lessThanOrEqualTo(844 * .45 + 1));
        final selector = tester.widget<DropdownButton<double>>(
          find.descendant(
            of: field,
            matching: find.byType(DropdownButton<double>),
          ),
        );
        expect(selector.dropdownColor, AppColors.surfaceMenu);
        expect(selector.borderRadius, BorderRadius.circular(12));
        if (editing) expect(find.text('23.00%'), findsWidgets);
        await tester.tap(option);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: field, matching: find.text('20.00%')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('trade-submit')));
        await tester.pumpAndSettle();
        expect(saved, isNotNull);
        expect(saved!.taxRate, .2);
        expect(saved!.afterTaxAmount, closeTo(160, .001));
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('dividend quantity is independent and zero cannot be saved', (
    tester,
  ) async {
    L10n.applyLanguage('en');
    DividendRecord? saved;
    await open(
      tester,
      TradeEntrySheet(
        stock: stock(shares: 100),
        mode: TradeEntryMode.dividend,
        onDividend: (r) => saved = r,
      ),
    );
    await tester.enterText(find.byType(TextField).at(0), '.25');
    await tester.enterText(find.byType(TextField).at(1), '0');
    await tester.tap(find.byKey(const ValueKey('trade-submit')));
    await tester.pump();
    expect(saved, isNull);
    expect(find.byKey(const ValueKey('trade-error')), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(1), '80');
    await tester.pump();
    expect(find.text('\$18.00'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('trade-submit')));
    expect(saved!.shares, 80);
    expect(saved!.afterTaxAmount, 18);
    expect(stock(shares: 100).shares, 100);
  });
  testWidgets(
    'sell overflow and all-shares cancellation keep state unchanged',
    (tester) async {
      L10n.applyLanguage('en');
      var saved = false;
      await open(
        tester,
        TradeEntrySheet(
          stock: stock(shares: 100),
          mode: TradeEntryMode.reduce,
          onTrade: (_, _, _, _) => saved = true,
        ),
      );
      await tester.enterText(find.byType(TextField).at(1), '101');
      await tester.tap(find.byKey(const ValueKey('trade-submit')));
      await tester.pump();
      expect(saved, isFalse);
      await tester.ensureVisible(find.byKey(const ValueKey('trade-sell-all')));
      await tester.tap(find.byKey(const ValueKey('trade-sell-all')));
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        '100.0',
      );
      await tester.tap(find.byKey(const ValueKey('trade-submit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(saved, isFalse);
    },
  );
  testWidgets(
    'manual fee survives price changes and all languages fit narrow screens',
    (tester) async {
      tester.view.physicalSize = const Size(320, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final language in L10n.languages.keys) {
        L10n.applyLanguage(language);
        await open(
          tester,
          TradeEntrySheet(stock: stock(), mode: TradeEntryMode.open),
        );
        await tester.enterText(find.byType(TextField).at(1), '10');
        await tester.ensureVisible(find.byType(TextField).at(2));
        await tester.enterText(find.byType(TextField).at(2), '7');
        await tester.ensureVisible(find.byType(TextField).at(0));
        await tester.enterText(find.byType(TextField).at(0), '20');
        expect(
          tester
              .widget<TextField>(find.byType(TextField).at(2))
              .controller!
              .text,
          '7',
        );
        expect(tester.takeException(), isNull, reason: language);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    },
  );
}
