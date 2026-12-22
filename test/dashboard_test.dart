import 'dart:io';

import 'package:assets/services/privacy_service.dart';
import 'package:assets/widgets/analysis/analysis_page.dart';
import 'package:assets/widgets/analysis/analysis_tabs.dart';
import 'package:assets/widgets/common/monthly_amount_chart.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUpAll(() async {
    dir = await initializeTestStorage();
  });
  tearDownAll(() async {
    await dir.delete(recursive: true);
  });
  testWidgets('窄屏大字与长译文，深色总览仍可滚动查看热力图', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    tester.platformDispatcher.textScaleFactorTestValue = 1.7;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(() => L10n.applyLanguage('zh'));
    for (final language in ['zh', 'en', 'de', 'ar', 'ja']) {
      L10n.applyLanguage(language);
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(language),
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Directionality(
              textDirection: L10n.isRtl ? TextDirection.rtl : TextDirection.ltr,
              child: AnalysisPage(
                active: true,
                currency: 'USD',
                currencyInHeader: true,
                onCurrencyChanged: (_) {},
                onRegister: (_, _) {},
                stocks: [stock(custom: true)],
                operations: const {},
                dividends: const {},
                dashboard: (
                  load: () async => const (<Never>[], <Never>[], <Never>[]),
                  stockValue: 120,
                  todayProfit: 1,
                  todayPercent: 1,
                  cryptoUsd: 30,
                  includeCrypto: true,
                  ready: true,
                  demo: true,
                  refresh: () async {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(
        find.byType(CustomScrollView).first,
        const Offset(0, -1400),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(L10n.t('dashboardHeat')),
        findsOneWidget,
        reason: language,
      );
    }
  });
  for (final width in [360.0, 1024.0]) {
    testWidgets('总览布局、隐私与月份跳转 $width', (tester) async {
      L10n.applyLanguage('zh');
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 950);
      addTearDown(tester.view.reset);
      final hide = PrivacyService.instance.hideAmounts;
      addTearDown(() {
        hide.value = false;
      });
      Widget shell(String currency) => MaterialApp(
        home: Scaffold(
          body: AnalysisPage(
            active: true,
            stocks: [
              stock(custom: true, value: 60),
              stock(custom: true, value: 60).openIn('IBKR'),
            ],
            operations: const {},
            dividends: {
              'TEST': [dividend(date: DateTime(DateTime.now().year))],
            },
            currency: currency,
            currencyInHeader: true,
            onCurrencyChanged: (_) {},
            onRegister: (_, _) {},
            dashboard: (
              load: () async => const (<Never>[], <Never>[], <Never>[]),
              stockValue: 120,
              todayProfit: 1,
              todayPercent: 1,
              cryptoUsd: 30,
              includeCrypto: true,
              ready: true,
              demo: true,
              refresh: () async {},
            ),
          ),
        ),
      );
      await tester.pumpWidget(shell('USD'));
      await tester.pumpAndSettle();
      expect(find.byType(AnalysisTab), findsNWidgets(5));
      expect(
        find.byKey(const ValueKey('portfolio-split')),
        width > 840 ? findsOneWidget : findsNothing,
      );
      expect(find.textContaining('150.00'), findsOneWidget);
      final chart = find.byKey(const ValueKey('asset-history-chart'));
      expect(tester.getSize(chart).height, width >= 840 ? 140 : 100);
      await tester.tapAt(tester.getCenter(chart));
      await tester.pumpAndSettle();
      final close = find.byKey(const ValueKey('history-close'));
      String? date() => tester
          .widget<Text>(find.descendant(of: close, matching: find.byType(Text)))
          .data;
      final firstSelection = date();
      final marker = find.byKey(const ValueKey('history-value'));
      expect(marker, findsOneWidget);
      await tester.dragFrom(
        tester.getCenter(chart),
        Offset(tester.getSize(chart).width * .35, 0),
      );
      await tester.pumpAndSettle();
      final selected = date();
      expect(selected, isNot(firstSelection));
      expect(tester.getRect(chart).contains(tester.getCenter(marker)), isTrue);
      expect(find.byKey(const ValueKey('history-date')), findsOneWidget);
      await tester.pumpWidget(shell('CNY'));
      await tester.pumpAndSettle();
      expect(date(), selected);
      expect(find.text(L10n.t('exchangeRateCannotValue')), findsNothing);
      await tester.tap(close);
      await tester.pumpWidget(shell('USD'));
      await tester.pumpAndSettle();
      expect(close, findsNothing);
      expect(marker, findsNothing);
      expect(
        tester
            .widget<MonthlyAmountChart>(find.byType(MonthlyAmountChart))
            .values
            .first,
        9,
      );
      if (width > 840) {
        expect(find.text('TEST company'), findsOneWidget);
        expect(find.textContaining('Top 1'), findsOneWidget);
        await tester.tap(find.text(L10n.t('fxType')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(L10n.t('tradingAccount')).last);
        await tester.pumpAndSettle();
        expect(find.text('50.00%'), findsWidgets);
      }
      hide.value = true;
      await tester.pumpAndSettle();
      expect(find.textContaining('150.00'), findsNothing);
      expect(find.textContaining('80.00%'), findsNothing);
      expect(find.textContaining('50.00%'), findsNothing);
      expect(find.text('TEST company'), findsNothing);
      hide.value = false;
      await tester.pumpAndSettle();
      final bar = find.byKey(const ValueKey('monthly-bar-0'));
      await tester.ensureVisible(bar);
      await tester.tap(bar);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<MonthlyAmountChart>(find.byType(MonthlyAmountChart))
            .selectedMonth,
        0,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('cryptoOverview')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('analysisCalendar')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<AnalysisTab>(find.byKey(const ValueKey('analysisCalendar')))
            .selected,
        isTrue,
      );
    });
  }
}
