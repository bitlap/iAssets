import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/services/demo/demo_portfolio.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/utils/asset_calculator.dart';
import 'package:assets/utils/deposit_income.dart';
import 'package:assets/widgets/asset/asset_card.dart';
import 'package:assets/widgets/asset/asset_header.dart';
import 'package:assets/widgets/asset/assets_page.dart';
import 'package:assets/widgets/asset/deposit_income_sheet.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/demo_scope.dart';
import 'package:assets/widgets/common/detail_panel.dart';
import 'package:assets/widgets/common/monthly_amount_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/core_fixtures.dart';

TimeDeposit example(
  DateTime start, {
  int months = 12,
  String currency = 'USD',
}) => TimeDeposit(
  id: 'sample-$currency',
  name: 'Savings',
  startDate: start,
  durationMonths: months,
  categoryId: 'custom.deposit',
  currency: currency,
  principal: 100000,
  annualRate: 1.8,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storage;
  setUpAll(() async {
    storage = await initializeTestStorage();
    await initializeDateFormatting();
  });
  tearDownAll(() => storage.deleteSync(recursive: true));
  tearDown(() {
    PrivacyService.instance.hideAmounts.value = false;
    L10n.applyLanguage('zh');
  });
  test('只计入当前在存的存期，包含自定义分类，总资产仍含完整到期本息', () {
    final d = example(DateTime(2026, 1, 1, 14));
    final old = example(DateTime(2025, 7));
    final future = example(DateTime(2026, 7, 2));
    final all = [d, old, future];
    final snapshot = all.map((a) => a.toJson()).toList();
    final summary = DepositIncomeSummary(all, 'USD', DateTime(2026, 7, 1, 20));
    expect(summary.deposits, [d]);
    expect(summary.monthly, closeTo(150, .0001));
    expect(summary.accrued, closeTo(900, .0001));
    expect(summary.principal, 100000);
    expect(summary.maturity, 101800);
    expect(summary.interest, closeTo(1800, .0001));
    expect(AssetCalculator.calculateTotalAssets(all, 42, 'USD'), 305442);
    expect(all.map((a) => a.toJson()), snapshot);
    expect(DepositIncome.active(d, DateTime(2026)), isTrue);
    expect(DepositIncome.active(d, d.endDate), isFalse);
    expect(
      DepositIncomeSummary([old, future], 'USD', DateTime(2026, 7)).deposits,
      isEmpty,
    );
  });
  test('月底起存、闰年及跨年按存月分摊，到期月仅统计整期利息', () {
    final d = example(DateTime(2023, 12, 31), months: 3);
    final summary = DepositIncomeSummary([d], 'USD', DateTime(2024, 2, 29));
    expect(summary.accrued, closeTo(300, .0001));
    expect(summary.years, [2024, 2023]);
    final before = summary.byMonth(2023, atMaturity: false);
    final after = summary.byMonth(2024, atMaturity: false);
    expect(before.last, closeTo(150 / 31, .0001));
    expect(after.last, 0);
    expect(
      [...before, ...after].reduce((a, b) => a + b),
      closeTo(d.interest, .0001),
    );
    final due = summary.byMonth(2024, atMaturity: true);
    expect(due[2], closeTo(450, .0001));
    expect(due.where((e) => e != 0).length, 1);
    expect(DepositIncome.accrued(d, d.startDate), 0);
    expect(DepositIncome.accrued(d, DateTime(2025)), d.interest);
  });
  test('每个起存日和期限的月度分摊均与原估值一致，不推演自动续存', () {
    for (final day in [1, 15, 28, 29, 30, 31]) {
      for (final months in [1, 3, 6, 12, 24, 36, 60]) {
        final d = example(DateTime(2024, 1, day), months: months)
          ..autoRenew = true;
        final summary = DepositIncomeSummary([d], 'USD', d.startDate);
        for (final atMaturity in [true, false]) {
          final amounts = summary.years
              .expand((y) => summary.byMonth(y, atMaturity: atMaturity))
              .toList();
          expect(amounts.every((amount) => amount >= 0), isTrue);
          expect(amounts.reduce((a, b) => a + b), closeTo(d.interest, .00001));
        }
        final renewed = d.renewedThrough(d.endDate);
        final next = DepositIncomeSummary([renewed], 'USD', d.endDate);
        expect(next.principal, d.totalValue);
        expect(next.accrued, 0);
        expect(next.monthly, closeTo(d.totalValue * .018 / 12, .00001));
      }
    }
  });
  test('币种折算、缺失汇率和零利率不会改变本金或伪造收益', () {
    final d = example(DateTime(2026));
    final other = example(DateTime(2026), currency: 'CNY');
    final summary = DepositIncomeSummary([d, other], 'CNY', DateTime(2026, 2));
    expect(summary.monthly, closeTo(1200, .001));
    expect(summary.interest, closeTo(14400, .001));
    expect(summary.principal, 800000);
    final missing = DepositIncomeSummary([d, other], 'XXX', DateTime(2026, 2));
    expect(missing.maturity, isNaN);
    expect(missing.interest, isNaN);
    expect(missing.byMonth(2026, atMaturity: false).first, isNaN);
    expect(missing.byMonth(2026, atMaturity: true).first, 0);
    d.annualRate = 0;
    expect(DepositIncome.monthly(d), 0);
  });

  Widget host(Widget body) => MaterialApp(
    theme: AppTheme.data(AppColors.isDark ? Brightness.dark : Brightness.light),
    locale: L10n.currentLocale,
    supportedLocales: L10n.supportedLocales,
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Scaffold(body: body),
  );
  Widget header(List<TimeDeposit> deposits) => AssetHeader(
    deposits: deposits,
    totalAssets: 101800,
    stockTotalValue: 0,
    currency: 'USD',
    totalsByType: const {},
  );
  testWidgets('资产页与单笔定期金额仍为到期本息，月均收益独立展示且可隐藏', (tester) async {
    L10n.applyLanguage('zh');
    final portfolio = DemoPortfolio(DateTime.now());
    final active = example(DateTime.now())..categoryId = null;
    final expired = TimeDeposit(
      id: 'expired',
      principal: 100000,
      annualRate: 1.8,
      startDate: DateTime(2001),
    );
    await portfolio.saveAssets([active, expired]);
    await tester.pumpWidget(
      host(
        DemoScope(
          portfolio: portfolio,
          child: const AssetsPage(stockTotalValue: 100, currency: 'USD'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<AssetHeader>(find.byType(AssetHeader)).totalAssets,
      203700,
    );
    final row = find.byType(DepositIncomeRow);
    expect(
      find.descendant(of: row, matching: find.text('150.00')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('1,800.00')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('section_timeDeposit')));
    await tester.pumpAndSettle();
    final cards = tester.widgetList<AssetCardFrame>(
      find.byType(AssetCardFrame),
    );
    expect(cards.map((c) => c.amount), everyElement(r'$101,800.00'));
    expect(cards.map((c) => c.amountCaption).whereType<String>(), [
      r'月均收益 $150.00',
    ]);
    PrivacyService.instance.hideAmounts.value = true;
    await tester.pumpAndSettle();
    expect(find.textContaining(r'$150.00'), findsNothing);
    expect(find.textContaining(r'$1,800.00'), findsNothing);
    expect(
      find.descendant(of: row, matching: find.text('••••')),
      findsNWidgets(2),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final brightness in Brightness.values) {
    testWidgets('资产汇总入口、帮助、切换年和到期视图、隐藏金额 $brightness', (tester) async {
      tester.view.physicalSize = const Size(402, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      L10n.applyLanguage('zh');
      AppColors.applyBrightness(brightness);
      await tester.pumpWidget(host(header([example(DateTime(2000))])));
      expect(find.byType(DepositIncomeRow), findsNothing);
      final now = DateTime.now();
      final deposit = example(DateTime(now.year, 1), months: 24);
      await tester.pumpWidget(host(header([deposit])));
      final average = find.text('定期月均收益');
      final interest = find.text('未到期预计利息');
      expect(tester.getTopLeft(average).dy, tester.getTopLeft(interest).dy);
      expect(
        tester.getTopRight(average).dx,
        lessThan(tester.getTopLeft(interest).dx),
      );
      expect(
        tester.getTopLeft(find.text('150.00')).dy,
        tester.getTopLeft(find.text('3,600.00')).dy,
      );
      await tester.tap(brightness == Brightness.light ? interest : average);
      await tester.pumpAndSettle();
      final sheet = find.byType(DepositIncomeSheet);
      expect(sheet, findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.text(r'$150.00')),
        findsWidgets,
      );
      expect(
        find.descendant(of: sheet, matching: find.text(r'$3,600.00')),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: find.descendant(of: sheet, matching: find.byType(DetailAmount)),
          matching: find.text(L10n.t('depositMonthlyAverage')),
        ),
        findsOneWidget,
      );
      expect(find.text(r'$100,000.00 · 1.80%'), findsOneWidget);
      final note = find.text(L10n.t('depositIncomeNote'));
      expect(note, findsOneWidget);
      expect(
        tester.getTopLeft(note).dy,
        greaterThan(tester.getBottomLeft(find.text(deposit.name)).dy),
      );
      await tester.tap(find.byKey(const ValueKey('deposit-income-help')));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('depositIncomeHelp')), findsOneWidget);
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('月度预计收益').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('到期利息').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('${now.year}年').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('${now.year + 2}年').hitTestable());
      await tester.pumpAndSettle();
      final chart = tester.widget<MonthlyAmountChart>(
        find.byType(MonthlyAmountChart),
      );
      expect(chart.values.first, closeTo(3600, .01));
      await tester.tap(find.byKey(const ValueKey('monthly-bar-0')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(chart.amounts.first, findRichText: true),
        findsWidgets,
      );
      PrivacyService.instance.hideAmounts.value = true;
      await tester.pumpAndSettle();
      expect(find.textContaining(r'$'), findsNothing);
      expect(
        find.textContaining(chart.amounts.first, findRichText: true),
        findsNothing,
      );
      expect(find.text('••••'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('未到期利息支持大额数字，缺少汇率时两列都显示破折号', (tester) async {
    L10n.applyLanguage('zh');
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final large = example(DateTime.now())..principal = 100000000000;
    await tester.pumpWidget(host(header([large])));
    final big = find.text('1,800,000,000.00');
    expect(big, findsOneWidget);
    final row = find.byType(DepositIncomeRow);
    expect(
      tester.getTopRight(big).dx,
      lessThanOrEqualTo(tester.getTopRight(row).dx),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(
      host(header([example(DateTime.now(), currency: 'XXX')])),
    );
    expect(
      find.descendant(of: row, matching: find.text('—')),
      findsNWidgets(2),
    );
  });

  testWidgets('所有语言小屏大字和 iPad 横屏不溢出', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.display.size = const Size(320, 568);
    addTearDown(tester.view.display.resetSize);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final d = example(DateTime.now());
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpWidget(host(SingleChildScrollView(child: header([d]))));
      await tester.pumpAndSettle();
      // 长译文和辅助字号下，先滚动到可见区域，再验证入口与详情。
      await tester.ensureVisible(find.byType(DepositIncomeRow));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DepositIncomeRow).hitTestable());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: lang);
      expect(tester.getSize(find.byType(DepositIncomeSheet)).width, 320);
      await tester.tap(find.byKey(const ValueKey('deposit-income-help')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: lang);
      await tester.pumpWidget(const SizedBox.shrink());
    }
    tester.view.physicalSize = const Size(1180, 820);
    tester.view.display.size = tester.view.physicalSize;
    await tester.pumpWidget(host(header([d])));
    await tester.tap(find.byType(DepositIncomeRow));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(DepositIncomeSheet)).width, 560);
  });
}
