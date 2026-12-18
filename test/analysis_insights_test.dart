import 'dart:io';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/deposit_term.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/widgets/analysis/analysis_page.dart';
import 'package:assets/widgets/analysis/analysis_tabs.dart';
import 'package:assets/widgets/stock/stock_detail_row.dart';
import 'package:assets/widgets/dividend/global_dividend_page.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:assets/widgets/common/monthly_amount_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storage;
  setUpAll(() async {
    storage = await initializeTestStorage();
  });
  tearDownAll(() async {
    await storage.delete(recursive: true);
  });
  final now = DateTime.now();
  final deposit = TimeDeposit(
    id: 'travel',
    name: 'Travel',
    currency: 'USD',
    principal: 5000,
    annualRate: 2.7,
    durationMonths: 12,
    startDate: DateTime(now.year - 1, now.month, now.day),
  );
  final term = DepositTerm(deposit);
  final principal = deposit.principal;
  final paidDeposit = TimeDeposit(
    id: 'savings',
    name: 'Savings',
    currency: 'USD',
    principal: 1000,
    annualRate: 2,
    durationMonths: 12,
    startDate: DateTime(now.year - 1, 1),
  );
  final paid = DepositTerm(
    paidDeposit,
    receipt: DepositTerm(
      paidDeposit,
    ).record(20, DateTime(now.year, 1), false, now),
  );
  testWidgets('跨账户同股汇总，点击权重和从股息记录跳转时定位到对应持仓', (t) async {
    L10n.applyLanguage('zh');
    // 同时检查收入日历底部按证券去重的数据源状态。
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(500, 1800);
    addTearDown(t.view.reset);
    final a = stock(custom: true, value: 300).openIn('IBKR');
    final b = stock(custom: true, value: 200).openIn('FUTU');
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        home: Scaffold(
          body: AnalysisPage(
            active: true,
            currency: 'USD',
            currencyInHeader: true,
            onCurrencyChanged: (_) {},
            onRegister: (_, _) {},
            stocks: [a, b],
            operations: const {},
            dividends: {
              a.positionKey: [
                dividend(date: DateTime(now.year), amount: 3, tax: 0),
              ],
              b.positionKey: [
                dividend(date: DateTime(now.year), amount: 2, tax: 0),
              ],
            },
            loadTerms: () async => [],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await drainTestStorage(t);
    expect(find.text(L10n.t('analysisUnsupported')), findsOneWidget);
    Future<void> tap(Finder f) async {
      await Scrollable.ensureVisible(t.element(f), alignment: .5);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap(find.widgetWithText(AnalysisTab, L10n.t('analysisHoldings')));
    expect(find.text(r'$500.00'), findsWidgets);
    expect(find.text(r'$50.00'), findsWidgets);
    String chosen() => t
        .widget<StockDetailRow>(find.byType(StockDetailRow).first)
        .stock
        .positionKey;
    final group = find.byKey(
      ValueKey('holding-group-${a.marketType}/${a.symbol}/${a.secid}'),
    );
    expect(find.text("${L10n.t('tabStock')} (1)"), findsOneWidget);
    expect(
      find.descendant(of: group, matching: find.text(r'$500.00')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('holding-weights-${b.positionKey}')),
      findsNothing,
    );
    await tap(group);
    expect(find.text(r'$30.00'), findsWidgets);
    expect(find.text(r'$20.00'), findsWidgets);
    await tap(find.byKey(ValueKey('holding-weights-${b.positionKey}')));
    expect(chosen(), b.positionKey);
    await tap(find.byKey(ValueKey('holding-weights-${a.positionKey}')));
    expect(chosen(), a.positionKey);
    await tap(group);
    expect(
      find.byKey(ValueKey('holding-weights-${b.positionKey}')),
      findsNothing,
    );
    expect(
      t
          .widget<StockDetailRow>(find.byType(StockDetailRow).first)
          .stock
          .institutionId,
      isNull,
    );
    await tap(
      find.widgetWithText(AnalysisTab, L10n.t('dividendOverviewTitle')),
    );
    t.widget<GlobalDividendPage>(find.byType(GlobalDividendPage)).onHoldings!(
      b,
    );
    await t.pumpAndSettle();
    expect(chosen(), b.positionKey);
  });
  testWidgets('窄屏大字下无股息也按合计市值排序，展开后隐藏账户金额', (t) async {
    final hidden = PrivacyService.instance.hideAmounts;
    final original = hidden.value;
    addTearDown(() {
      hidden.value = original;
      t.view.reset();
      t.platformDispatcher.clearTextScaleFactorTestValue();
      L10n.applyLanguage('zh');
    });
    hidden.value = false;
    L10n.applyLanguage('en');
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 1260);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    final a = stock(custom: true, value: 300).openIn('IBKR');
    final b = stock(custom: true, value: 200).openIn('FUTU');
    final other = stock(custom: true, symbol: 'XYZ', value: 400);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        home: Scaffold(
          body: AnalysisPage(
            active: true,
            currency: 'USD',
            currencyInHeader: true,
            onCurrencyChanged: (_) {},
            onRegister: (_, _) {},
            stocks: [other, a, b],
            operations: const {},
            dividends: const {},
            loadTerms: () async => [],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await drainTestStorage(t);
    Future<void> tap(Finder f) async {
      await Scrollable.ensureVisible(t.element(f), alignment: .5);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap(find.widgetWithText(AnalysisTab, L10n.t('analysisHoldings')));
    final group = find.byKey(
      ValueKey('holding-group-${a.marketType}/${a.symbol}/${a.secid}'),
    );
    final single = find.byKey(ValueKey('holding-weights-${other.positionKey}'));
    expect(t.getTopLeft(group).dy, lessThan(t.getTopLeft(single).dy));
    await tap(group);
    final row = find.byKey(ValueKey('holding-weights-${a.positionKey}'));
    expect(
      find.descendant(of: row, matching: find.text(r'$300.00')),
      findsOneWidget,
    );
    hidden.value = true;
    await t.pumpAndSettle();
    expect(row, findsOneWidget);
    expect(find.text(r'$300.00'), findsNothing);
    expect(find.text(r'$200.00'), findsNothing);
  });
  for (final theme in Brightness.values) {
    for (final (lang, width, scale) in [
      ('zh', 1024.0, 1.0),
      ('en', 390.0, 1.0),
      ('de', 320.0, 2.0),
      ('ar', 320.0, 2.0),
    ]) {
      testWidgets('分析试算、日历和同比联动 $lang $theme', (tester) async {
        L10n.applyLanguage(lang);
        AppColors.applyBrightness(theme);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 1260);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        final hidden = PrivacyService.instance.hideAmounts;
        final original = hidden.value;
        hidden.value = false;
        addTearDown(() {
          hidden.value = original;
          tester.view.reset();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          L10n.applyLanguage('zh');
        });
        await tester.pumpWidget(
          MaterialApp(
            locale: L10n.currentLocale,
            supportedLocales: L10n.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: AppTheme.data(theme),
            home: Scaffold(
              body: AnalysisPage(
                active: true,
                currencyInHeader: true,
                currency: 'USD',
                onCurrencyChanged: (_) {},
                onRegister: (_, _) => fail('Simulation wrote a record'),
                stocks: [
                  stock(symbol: 'AAA', value: 9000, custom: true),
                  stock(symbol: 'BBB', value: 3000, custom: true),
                ],
                operations: const {},
                dividends: {
                  'AAA': [
                    dividend(date: DateTime(now.year, 1), amount: 10, tax: 0),
                    dividend(
                      date: DateTime(now.year - 1, 1),
                      amount: 8,
                      tax: 0,
                    ),
                  ],
                  'BBB': [
                    dividend(date: DateTime(now.year, 1), amount: 36, tax: 0),
                    dividend(
                      date: DateTime(now.year - 1, 1),
                      amount: 32,
                      tax: 0,
                    ),
                  ],
                },
                loadTerms: () async => [term, paid],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await drainTestStorage(tester);
        Finder key(String k) => find.byKey(ValueKey(k));
        Future<void> tap(Finder f) async {
          await Scrollable.ensureVisible(tester.element(f), alignment: .5);
          await tester.pumpAndSettle();
          await tester.tap(f);
          await tester.pumpAndSettle();
        }

        Future<void> tab(String k) =>
            tap(find.widgetWithText(AnalysisTab, L10n.t(k)));
        expect(key('income-month-list'), findsOneWidget);
        if (lang == 'zh') {
          final filter = key('income-filter');
          final month = key('calendar-week-toggle');
          expect(
            tester.getCenter(filter).dy,
            closeTo(tester.getCenter(month).dy, 1),
          );
          await tap(filter);
          await tester.tap(find.text(L10n.t('incomeDividends')).last);
          await tester.pumpAndSettle();
          expect(find.text(L10n.t('planPrincipal')), findsNothing);
          await tap(filter);
          await tester.tap(find.text(L10n.t('incomeTermInterest')).last);
          await tester.pumpAndSettle();
          expect(find.text(L10n.t('planPrincipal')), findsOneWidget);
        }
        await tap(find.text(L10n.t('planPrincipal')));
        expect(deposit.principal, principal);
        expect(deposit.autoRenew, isFalse);
        Future<void> top() async {
          final scroll = find
              .descendant(
                of: find.byType(CustomScrollView).first,
                matching: find.byType(Scrollable),
              )
              .first;
          tester.state<ScrollableState>(scroll).position.jumpTo(0);
          await tester.pumpAndSettle();
        }

        await top();
        await tester.longPress(key('calendar-week-toggle'));
        await tester.pumpAndSettle();
        final year = now.year - 1;
        tester
            .widget<AppFilterDropdown<int>>(key('calendar-year'))
            .onChanged(year);
        await tester.pumpAndSettle();
        await tap(key('calendar-month-1'));
        expect(find.byType(AppFormSheet), findsNothing);
        expect(
          find.descendant(
            of: key('income-month-list'),
            matching: find.text('Travel'),
          ),
          findsNothing,
        );
        await tap(find.text(L10n.t('analysisToday')));
        await tab('analysisHoldings');
        await tap(find.text('BBB company'));
        await tap(key('payout--50'));
        if (lang == 'zh') {
          expect(find.text(r'$280.00'), findsOneWidget);
          expect(find.text(r'-$15.00'), findsOneWidget);
          hidden.value = true;
          await tester.pumpAndSettle();
          expect(find.text(r'$280.00'), findsNothing);
          expect(find.byType(LinearProgressIndicator), findsNothing);
          hidden.value = false;
          await tester.pumpAndSettle();
        }
        await tap(key('payout--100'));
        await tab('analysisAnnual');
        final chart = find.byType(MonthlyAmountChart);
        final history = find.text(L10n.t('incomeHistory'));
        if (width >= 840) {
          expect(tester.widget<MonthlyAmountChart>(chart).plotHeight, 160);
          void checkHistory() {
            expect(history, findsOneWidget);
            expect(tester.getCenter(history).dx, lessThan(width / 2));
            expect(
              tester.getTopLeft(history).dy,
              greaterThan(tester.getBottomLeft(chart).dy),
            );
            expect(key('annual-history'), findsNothing);
          }

          checkHistory();
          expect(find.text('持股数量变化影响'), findsOneWidget);
          expect(find.text('每股派息变化影响'), findsOneWidget);
          expect(find.text('定期利息变化'), findsOneWidget);
          expect(find.text('定期利息'), findsWidgets);
          await tap(key('interest-change'));
          expect(find.widgetWithText(AppFormSheet, '定期利息变化'), findsOneWidget);
          await tap(find.byIcon(Icons.close).last);
          expect(
            tester.getCenter(find.text(L10n.t('incomeDrivers'))).dx,
            greaterThan(width / 2),
          );
          await tap(key('annual-kind-IncomeSource.dividend'));
          checkHistory();
          await tap(key('annual-kind-IncomeSource.all'));
          checkHistory();
        } else if (scale == 1) {
          expect(tester.widget<MonthlyAmountChart>(chart).plotHeight, 100);
        }
        await tap(key('monthly-bar-0'));
        if (scale > 1) {
          final scroll = find
              .descendant(
                of: find.byType(CustomScrollView).first,
                matching: find.byType(Scrollable),
              )
              .first;
          await tester.scrollUntilVisible(
            find.text(L10n.t('incomeDrivers')),
            240,
            scrollable: scroll,
          );
          await tester.pumpAndSettle();
          expect(find.text(L10n.t('incomeDrivers')), findsOneWidget);
          await tester.scrollUntilVisible(
            key('income-change-BBB'),
            240,
            scrollable: scroll,
          );
          await tester.pumpAndSettle();
        }
        if (scale == 1) {
          expect(find.text(L10n.t('incomeDrivers')), findsOneWidget);
        }
        await tap(key('income-change-BBB'));
        expect(find.byType(AppFormSheet), findsOneWidget);
        for (final k in ['incomeShares', 'incomeUnit']) {
          expect(find.widgetWithText(AppFormSheet, L10n.t(k)), findsOneWidget);
        }
        await tap(find.byIcon(Icons.close).last);
        await top();
        final picker = tester.widget<AppFilterDropdown<int>>(
          key('annual-year'),
        );
        expect(picker.items.any((item) => item.value == now.year - 2), isTrue);
        picker.onChanged(year);
        await tester.pumpAndSettle();
        expect(find.text(L10n.t('incomeDrivers')), findsNothing);
        if (width >= 840) {
          expect(tester.getCenter(history).dx, lessThan(width / 2));
          expect(
            tester.getCenter(find.text(L10n.t('incomeDetails'))).dx,
            greaterThan(width / 2),
          );
          expect(find.text('AAA company'), findsOneWidget);
          await tap(key('monthly-bar-1'));
          expect(find.text('AAA company'), findsNothing);
          expect(history, findsOneWidget);
          expect(find.text(L10n.t('profitNoData')), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await drainTestStorage(tester);
      });
    }
  }
}
