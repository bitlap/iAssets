import 'package:assets/widgets/analysis/monthly_income_review_card.dart';
import 'package:assets/widgets/analysis/annual_dividend_card.dart';
import 'package:assets/widgets/dividend/dividend_receipt_card.dart';

import 'support/material_finders.dart';

import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/deposit_term.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/widgets/analysis/analysis_page.dart';
import 'package:assets/widgets/analysis/analysis_tabs.dart';
import 'package:assets/widgets/analysis/income_filters.dart';
import 'package:assets/utils/income_review.dart';
import 'package:assets/widgets/dividend/dividend_header.dart';
import 'package:assets/widgets/dividend/dividend_accounts.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:assets/widgets/stock/stock_detail_row.dart';
import 'package:assets/widgets/stock/stock_entry_header.dart';
import 'package:assets/widgets/stock/stock_logo.dart';
import 'package:assets/widgets/common/detail_panel.dart';
import 'package:assets/widgets/dividend/global_dividend_page.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:assets/widgets/common/monthly_amount_chart.dart';
import 'package:material_ui/material_ui.dart';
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
    receipt: DepositTerm(paidDeposit)
        .record(20, DateTime(now.year, 1), false, now),
  );
  testWidgets('跨账户同股汇总，点击权重和从股息记录跳转时定位到对应持仓', (t) async {
    L10n.applyLanguage('zh');
    // 同时检查收益日历底部按证券去重的数据源状态。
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
    expect(find.byType(DividendAccountRow), findsNothing);
    expect(
      t
          .widget<DividendReceiptCard>(find.byType(DividendReceiptCard))
          .accounts
          .expand((account) => account.entries),
      hasLength(2),
    );
    t.widget<GlobalDividendPage>(find.byType(GlobalDividendPage)).onHoldings!(
      b,
    );
    await t.pumpAndSettle();
    expect(
      find.byKey(ValueKey('holding-weights-${b.positionKey}')),
      findsOneWidget,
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
    await tap(find.byType(DividendReceiptCard));
    await tap(find.byKey(const ValueKey('dividend-holdings')));
    expect(
      find.byKey(ValueKey('holding-weights-${b.positionKey}')),
      findsOneWidget,
    );
    expect(
      t
          .widget<StockDetailRow>(find.byType(StockDetailRow).first)
          .stock
          .institutionId,
      isNull,
    );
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
  testWidgets('切换页面清空日历、年度和股息筛选，底部切换保留顶部标签', (t) async {
    L10n.applyLanguage('zh');
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(430, 1800);
    addTearDown(t.view.reset);
    final holding = stock(custom: true);
    final records = [
      dividend(date: now),
      dividend(date: DateTime(now.year - 1)),
    ];
    Future<void> show(bool active) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnalysisPage(
              active: active,
              currencyInHeader: true,
              currency: 'USD',
              stocks: [holding],
              operations: const {},
              dividends: {'TEST': records},
              onCurrencyChanged: (_) {},
              onRegister: (_, _) {},
              loadTerms: () async => [term],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    Future<void> tap(Finder finder) async {
      await t.ensureVisible(finder);
      await t.pumpAndSettle();
      await t.tap(finder);
      await t.pumpAndSettle();
    }

    Finder key(String id) => find.byKey(ValueKey(id));
    Future<void> tab(String id) =>
        tap(find.widgetWithText(AnalysisTab, L10n.t(id)));
    IncomeRangeFilters calendar() => t.widget(find.byType(IncomeRangeFilters));
    IncomeFilters annual() => t.widget(find.byType(IncomeFilters));
    MonthlyAmountChart chart() => t.widget(find.byType(MonthlyAmountChart));
    DividendHeader header() => t.widget(find.byType(DividendHeader));
    await show(true);
    await drainTestStorage(t);
    await tap(find.text(L10n.t('planPrincipal')));
    await tap(key('upcoming-range-180'));
    calendar().onSourceChanged(IncomeSource.interest);
    await t.pumpAndSettle();
    await tap(key('calendar-week-toggle'));
    await tap(findTooltip(L10n.t('analysisPreviousMonth')));
    expect(calendar().range, IncomeRange.days180);
    expect(calendar().source, IncomeSource.interest);
    await tab('analysisAnnual');
    expect(key('annual-year'), findsNothing);
    await tap(key('annual-filters'));
    annual().onSourceChanged(IncomeSource.dividend);
    await t.pumpAndSettle();
    t
        .widget<AppFilterDropdown<int>>(key('annual-year'))
        .onChanged(now.year - 1);
    t
        .widget<AppFilterDropdown<PositionScope>>(
          find.byType(AppFilterDropdown<PositionScope>),
        )
        .onChanged(PositionScope.held);
    await t.pumpAndSettle();
    chart().onSelected!(0);
    await t.pumpAndSettle();
    expect(chart().selectedMonth, 0);
    expect(chart().year, now.year - 1);
    await tab('analysisCalendar');
    expect(calendar().source, IncomeSource.all);
    expect(calendar().range, IncomeRange.days30);
    expect(
      find.text(DateFormat.yMMMMEEEEd(L10n.intlLocale).format(now)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: key('calendar-week-toggle'),
        matching: find.byIcon(Icons.expand_more),
      ),
      findsOneWidget,
    );
    expect(
      t
          .widget<FilterPill>(
            find.widgetWithText(FilterPill, L10n.t('planCash')),
          )
          .selected,
      isTrue,
    );
    await tab('analysisAnnual');
    expect(key('annual-year'), findsNothing);
    await tap(key('annual-filters'));
    expect(annual().source, IncomeSource.all);
    expect(chart().year, now.year);
    expect(chart().selectedMonth, isNull);
    annual().onSourceChanged(IncomeSource.dividend);
    await t.pumpAndSettle();
    expect(
      t
          .widget<AppFilterDropdown<PositionScope>>(
            find.byType(AppFilterDropdown<PositionScope>),
          )
          .value,
      PositionScope.all,
    );
    await tab('dividendOverviewTitle');
    await tap(key('dividend-filters'));
    header().onFilter(now.year - 1, holding.marketType, PositionScope.held);
    await t.pumpAndSettle();
    expect(header().year, now.year - 1);
    await show(true);
    expect(header().scope, PositionScope.held);
    expect(key('dividend-year'), findsOneWidget);
    await show(false);
    await show(true);
    expect(
      t.widget<AnalysisTab>(find.byType(AnalysisTab).last).selected,
      isTrue,
    );
    expect(header().year, now.year);
    expect(header().market, isNull);
    expect(header().scope, PositionScope.all);
    expect(key('dividend-year'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
    await drainTestStorage(t);
  });

  testWidgets('派息试算随分析标签或底部页面切换重置，普通重建保留试算', (t) async {
    L10n.applyLanguage('zh');
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(393, 920);
    addTearDown(t.view.reset);
    final holding = stock(custom: true);
    final paid = dividend(date: now);
    Future<void> show(bool active) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnalysisPage(
              active: active,
              currencyInHeader: true,
              currency: 'USD',
              stocks: [holding],
              operations: const {},
              dividends: {
                'TEST': [paid],
              },
              onCurrencyChanged: (_) {},
              onRegister: (_, _) => fail('试算不能写入派息记录'),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    Future<void> tab(String name) async {
      final target = find.widgetWithText(AnalysisTab, L10n.t(name));
      await t.ensureVisible(target);
      await t.tap(target);
      await t.pumpAndSettle();
    }

    Slider slider() => t.widget<Slider>(
      find.byKey(const ValueKey('dividend-scenario-slider')),
    );
    Future<void> adjust() async {
      slider().onChanged!(10);
      await t.pumpAndSettle();
      expect(slider().value, 10);
    }

    await show(true);
    await drainTestStorage(t);
    await tab('analysisHoldings');
    expect(slider().value, 0);
    await adjust();
    await show(true);
    expect(slider().value, 10);
    await show(false);
    await show(true);
    expect(slider().value, 0);
    await adjust();
    await tab('analysisAnnual');
    await tab('analysisHoldings');
    expect(slider().value, 0);
    await adjust();
    await t.drag(
      find.byKey(const ValueKey('analysis-pages')),
      const Offset(320, 0),
    );
    await t.pumpAndSettle();
    expect(find.byType(MonthlyAmountChart), findsNothing);
    expect(find.byKey(const ValueKey('calendar-week-toggle')), findsOneWidget);
    await tab('analysisHoldings');
    expect(slider().value, 0);
    await t.pumpWidget(const SizedBox.shrink());
    await drainTestStorage(t);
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
        // 窄屏大字下，日历下方的明细可能尚未进入滚动列表的构建范围。
        if (width < 840) {
          final calendarScroll = find
              .descendant(
                of: find.byType(CustomScrollView).first,
                matching: find.byType(Scrollable),
              )
              .first;
          await tester.scrollUntilVisible(
            key('income-month-list'),
            240,
            scrollable: calendarScroll,
          );
          await tester.pumpAndSettle();
        }
        expect(key('income-month-list'), findsOneWidget);
        if (lang == 'zh') {
          final filter = key('income-filter');
          final month = key('calendar-week-toggle');
          expect(
            tester.getBottomLeft(filter).dy,
            lessThan(tester.getTopLeft(month).dy),
          );
          expect(
            tester.getCenter(filter).dx,
            greaterThan(tester.getCenter(month).dx),
          );
          expect(
            tester.getCenter(key('upcoming-range-30')).dy,
            greaterThan(tester.getCenter(filter).dy),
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
        Offset heading(String id) => tester.getTopLeft(find.text(L10n.t(id)));
        final market = heading('analysisMarketDistribution');
        final breakdown = heading('analysisProfitBreakdown');
        final allocation = heading('incomeAllocation');
        final scenario = heading('scenarioDividend');
        if (width >= 840) {
          expect(allocation.dx, lessThan(width / 2));
          expect(scenario.dx, greaterThan(width / 2));
          expect(allocation.dy, greaterThan(market.dy));
          expect(scenario.dy, greaterThan(breakdown.dy));
        } else {
          expect(breakdown.dy, greaterThan(market.dy));
          expect(
            allocation.dy,
            greaterThan(
              tester
                  .getTopLeft(
                    find.text(
                      L10n.t('analysisHoldingsNotice').split('\n\n').first,
                    ),
                  )
                  .dy,
            ),
          );
          expect(scenario.dy, greaterThan(allocation.dy));
        }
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
        await tap(key('annual-filters'));
        final chart = find.byType(MonthlyAmountChart);
        final history = find.text(L10n.t('incomeSamePeriod'));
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
          final depositChange = key('income-interest-change-savings');
          expect(depositChange, findsOneWidget);
          expect(tester.getCenter(depositChange).dx, lessThan(width / 2));
          await tap(depositChange);
          final depositSheet = find.byType(AppFormSheet);
          expect(
            find.descendant(of: depositSheet, matching: find.text('Savings')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: depositSheet,
              matching: find.text(L10n.t('priorPeriod')),
            ),
            findsOneWidget,
          );
          await tap(find.byIcon(Icons.close).last);
          // Return to the left overview after checking the deposit comparison.
          for (final view in tester.stateList<ScrollableState>(
            find.byWidgetPredicate(
              (w) =>
                  w is Scrollable &&
                  axisDirectionToAxis(w.axisDirection) == Axis.vertical,
            ),
          )) {
            view.position.jumpTo(0);
          }
          await tester.pumpAndSettle();
          expect(
            tester.getCenter(find.text(L10n.t('incomeDrivers'))).dx,
            lessThan(width / 2),
          );
          await tap(key('annual-kind-IncomeSource.dividend'));
          checkHistory();
          await tap(key('annual-kind-IncomeSource.all'));
          checkHistory();
        } else if (scale == 1) {
          expect(tester.widget<MonthlyAmountChart>(chart).plotHeight, 100);
        }
        await tap(key('monthly-bar-0'));
        final recap = find.byType(MonthlyIncomeReviewCard);
        if (width < 840) {
          final view = find
              .descendant(
                of: find.byType(CustomScrollView).first,
                matching: find.byType(Scrollable),
              )
              .first;
          await tester.scrollUntilVisible(recap, 160, scrollable: view);
          await tester.pumpAndSettle();
        }
        expect(recap, findsOneWidget);
        final review = tester.widget<MonthlyIncomeReviewCard>(recap).review;
        expect(review.month, 1);
        expect(
          find.text(
            '${L10n.t('incomeYoY')} · ${DateFormat.MMM(L10n.intlLocale).format(DateTime(now.year, 1))}',
          ),
          findsNothing,
        );
        if (width >= 840) {
          expect(tester.getCenter(recap).dx, lessThan(width / 2));
        } else {
          expect(tester.getTopLeft(recap).dy, greaterThanOrEqualTo(0));
        }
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
        // 股息分红列表沿用股票卡片的图标、名称和代码，图标与两行文字垂直居中。
        final changeRow = key('income-change-BBB');
        // 复盘与同比分析在到账明细前；按需滚入股票同比条目。
        final views = tester
            .stateList<ScrollableState>(
              find.byWidgetPredicate(
                (w) =>
                    w is Scrollable &&
                    axisDirectionToAxis(w.axisDirection) == Axis.vertical,
              ),
            )
            .toList();
        for (var i = 0; i < 20 && changeRow.evaluate().isEmpty; i++) {
          final p = views.last.position;
          p.jumpTo(
            (p.pixels + 180).clamp(p.minScrollExtent, p.maxScrollExtent),
          );
          await tester.pumpAndSettle();
        }
        final logo = find.descendant(
          of: changeRow,
          matching: find.byType(StockLogo),
        );
        final company = find.descendant(
          of: changeRow,
          matching: find.text('BBB company'),
        );
        final symbol = find.descendant(
          of: changeRow,
          matching: find.text('BBB'),
        );
        expect(logo, findsOneWidget);
        expect(company, findsOneWidget);
        expect(symbol, findsOneWidget);
        final logoRect = tester.getRect(logo);
        final companyRect = tester.getRect(company);
        final symbolRect = tester.getRect(symbol);
        expect(logoRect.width, 40);
        expect(
          (companyRect.top + symbolRect.bottom) / 2,
          closeTo(logoRect.center.dy, .01),
        );
        final companyText = tester.widget<Text>(company);
        expect(companyText.style?.fontSize, TextStyles.smallBold.fontSize);
        expect(companyText.style?.fontWeight, FontWeight.bold);
        expect(companyText.style?.height, 1.2);
        expect(tester.widget<Text>(symbol).style?.height, 1.2);
        if (width < 840) {
          final position = Scrollable.of(tester.element(changeRow)).position;
          final savedOffset = position.pixels;
          final analysisBottom =
              savedOffset + tester.getBottomLeft(changeRow).dy;
          final receiptsHeading = find.text(L10n.t('incomeDetails'));
          for (var i = 0; i < 40 && receiptsHeading.evaluate().isEmpty; i++) {
            position.jumpTo(
              (position.pixels + 180).clamp(
                position.minScrollExtent,
                position.maxScrollExtent,
              ),
            );
            await tester.pumpAndSettle();
          }
          expect(receiptsHeading, findsOneWidget);
          expect(
            position.pixels + tester.getTopLeft(receiptsHeading).dy,
            greaterThan(analysisBottom),
          );
          position.jumpTo(
            savedOffset.clamp(
              position.minScrollExtent,
              position.maxScrollExtent,
            ),
          );
          await tester.pumpAndSettle();
        }
        await tap(changeRow);
        final changeSheet = find.byType(AppFormSheet);
        expect(changeSheet, findsOneWidget);
        // 股票同比弹窗沿用派息详情格式，但标题保持为「同比变化」。
        expect(
          find.widgetWithText(AppFormSheet, L10n.t('incomeYoYChange')),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(AppFormSheet, L10n.t('analysisDetails')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: changeSheet,
            matching: find.byType(StockEntryHeader),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: changeSheet, matching: find.byType(DetailPanel)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: changeSheet, matching: find.byType(DetailAmount)),
          findsOneWidget,
        );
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
          expect(history, findsNothing);
          expect(
            tester.getCenter(find.byType(AnnualDividendCard).first).dx,
            greaterThan(width / 2),
          );
          expect(find.text('AAA company'), findsOneWidget);
          await tap(key('monthly-bar-1'));
          expect(find.text('AAA company'), findsNothing);
          expect(history, findsNothing);
          expect(find.text(L10n.t('profitNoData')), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await drainTestStorage(tester);
      });
    }
  }
}
