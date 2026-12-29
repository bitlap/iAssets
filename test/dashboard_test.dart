import 'dart:async';
import 'dart:io';

import 'package:assets/models/asset_account.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/models/asset_category.dart';
import 'package:assets/models/deposit_term.dart';
import 'package:assets/utils/center_toast.dart';
import 'package:assets/widgets/common/chart_period.dart';
import 'package:assets/widgets/common/portfolio_panes.dart';

import 'package:assets/services/asset_history.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/detail_list_sheet.dart';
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
  testWidgets('日线读取失败仅影响收益，后续日程仍显示正常空状态', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 1366);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalysisPage(
            active: true,
            currency: 'USD',
            currencyInHeader: true,
            onCurrencyChanged: (_) {},
            onRegister: (_, _) {},
            loadAnnualCloses: ({targetCurrency = 'USD'}) async =>
                throw const FormatException('invalid close'),
            loadTerms: () async => [],
            stocks: const [],
            operations: const {},
            dividends: const {},
            dashboard: (
              load: () async =>
                  const (<AssetBase>[], <AssetCategory>[], <String>[]),
              stockValue: 0.0,
              cryptoUsd: 0.0,
              includeCrypto: false,
              status: ValuationStatus.ready,
              loading: false,
              sampling: false,
              demo: false,
              historyRevision: 0,
              loadHistory: () async => [],
              refresh: () async => true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stock-explore')), findsNothing);
    expect(find.text(L10n.t('assetTotalAssets')), findsNothing);
    final schedule = find
        .ancestor(
          of: find.text(L10n.t('analysisUpcoming')),
          matching: find.byType(Container),
        )
        .first;
    expect(
      find.descendant(
        of: schedule,
        matching: find.text(L10n.t('profitNoData')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('overview-monthly')),
        matching: find.text(L10n.t('analysisUnavailable')),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await drainTestStorage(tester);
  });
  testWidgets('forecast supports tap-only modes, privacy and tablet panes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() => L10n.applyLanguage('zh'));
    for (final (width, lang) in [
      (402, 'zh'),
      (1194, 'en'),
      (320, 'de'),
      (340, 'ar'),
    ]) {
      tester.view.physicalSize = Size(width.toDouble(), 874);
      L10n.applyLanguage(lang);
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(lang),
          home: Scaffold(
            body: Directionality(
              textDirection: L10n.isRtl ? TextDirection.rtl : TextDirection.ltr,
              child: AnalysisPage(
                active: true,
                currency: 'USD',
                currencyInHeader: true,
                onCurrencyChanged: (_) {},
                onRegister: (_, _) {},
                stocks: [stock(symbol: 'ABC', custom: true, value: 15)],
                operations: const {},
                dividends: const {},
                dashboard: (
                  load: () async => const (<Never>[], <Never>[], <Never>[]),
                  stockValue: 120,
                  cryptoUsd: 30,
                  includeCrypto: true,
                  status: ValuationStatus.ready,
                  loading: false,
                  sampling: false,
                  demo: true,
                  historyRevision: 0,
                  loadHistory: () async => [],
                  refresh: () async => true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.byKey(const ValueKey('assetForecast'));
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      for (
        int i = 0;
        i < 40 && find.text(L10n.t('forecastCompare')).evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      final compare = find.byKey(const ValueKey('forecast-mode-1'));
      expect(compare, findsOneWidget);
      await tester.drag(compare, const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(find.text('3 / 5'), findsNothing);
      final limits = find.byKey(const ValueKey('forecastRequirements'));
      revealVertically(tester.element(limits), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(limits);
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('forecastMin')), findsOneWidget);
      expect(find.text(L10n.t('forecastSmartHint')), findsOneWidget);
      expect(find.text("1. ${L10n.t('forecastSmart')}"), findsOneWidget);
      expect(find.text(L10n.t('forecastMet')), findsWidgets);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      final cash = find.text(L10n.t('forecastCash'));
      revealVertically(tester.element(cash), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(cash);
      await tester.pumpAndSettle();
      revealVertically(tester.element(compare), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(compare);
      await tester.pumpAndSettle();
      expect(find.text('3 / 5'), findsOneWidget);
      final backtest = find.byKey(const ValueKey('forecast-mode-2'));
      if (backtest.hitTestable().evaluate().isEmpty) {
        final rtl =
            Directionality.of(tester.element(compare)) == TextDirection.rtl;
        await tester.drag(compare, Offset(rtl ? 180 : -180, 0));
        await tester.pumpAndSettle();
        expect(find.text('3 / 5'), findsOneWidget);
      }
      await tester.tap(backtest);
      await tester.pumpAndSettle();
      expect(find.text('MAPE'), findsOneWidget);
      PrivacyService.instance.hideAmounts.value = true;
      await tester.pump();
      expect(find.text('MAPE'), findsNothing);
      PrivacyService.instance.hideAmounts.value = false;
    }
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
                stocks: [
                  for (var i = 0; i < 8; i++)
                    stock(symbol: 'S$i', custom: true, value: 15),
                ],
                operations: const {},
                dividends: const {},
                dashboard: (
                  load: () async => const (<Never>[], <Never>[], <Never>[]),
                  stockValue: 120,
                  cryptoUsd: 30,
                  includeCrypto: true,
                  status: ValuationStatus.ready,
                  loading: false,
                  sampling: false,
                  demo: true,
                  historyRevision: 0,
                  loadHistory: () async => [],
                  refresh: () async => true,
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
      for (var i = 0; i < 8; i++) {
        expect(find.text('S$i company'), findsOneWidget);
      }
    }
  });
  for (final width in [360.0, 1024.0]) {
    for (final count in [6, 7]) {
      testWidgets('资产分布在图下展开其他，支持切换和再次收起 $width / $count', (tester) async {
        L10n.applyLanguage('zh');
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 1100);
        addTearDown(tester.view.reset);
        final assets = <AssetBase>[
          for (var i = 1; i <= count; i++)
            CashAccount(
              id: 'a$i',
              categoryId: 'g$i',
              currency: 'USD',
              balance: i * 10.0,
            ),
        ];
        final groups = [
          for (var i = 1; i <= count; i++)
            AssetCategory(
              id: 'g$i',
              calculationType: AssetType.cash,
              labelKey: '',
              customName: '分组$i',
            ),
        ];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AnalysisPage(
                active: true,
                currency: 'USD',
                currencyInHeader: true,
                onCurrencyChanged: (_) {},
                onRegister: (_, _) {},
                stocks: const [],
                operations: const {},
                dividends: const {},
                dashboard: (
                  load: () async => (assets, groups, <String>[]),
                  stockValue: 0.0,
                  cryptoUsd: 0.0,
                  includeCrypto: false,
                  status: ValuationStatus.ready,
                  loading: false,
                  sampling: false,
                  demo: false,
                  historyRevision: 0,
                  loadHistory: () async => [],
                  refresh: () async => true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final card = find.byKey(const ValueKey('overview-allocation'));
        Finder inside(String text) =>
            find.descendant(of: card, matching: find.text(text));
        Future<void> tapLegend(String label) async {
          final target = find
              .descendant(
                of: card,
                matching: find.widgetWithText(InkWell, label),
              )
              .first;
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        final other = '其他 +${count - 5}';
        expect(inside(other), findsOneWidget);
        expect(inside('分组1'), findsNothing);
        final height = tester.getSize(card).height;
        await tapLegend(other);
        expect(Navigator.of(tester.element(card)).canPop(), isFalse);
        expect(inside(other), findsNWidgets(count == 6 ? 2 : 3));
        for (final label in [
          '分组1',
          r'$10.00',
          if (count == 7) ...['分组2', r'$20.00', r'$30.00'],
        ]) {
          expect(inside(label), findsOneWidget);
        }
        expect(tester.getSize(card).height, greaterThan(height));
        await tapLegend(other);
        expect(inside('分组1'), findsNothing);
        expect(tester.getSize(card).height, height);
        await tapLegend(other);
        await tapLegend('分组6');
        expect(inside(r'$60.00'), findsOneWidget);
        expect(inside('分组1'), findsNothing);
        await tapLegend(other);
        expect(inside(r'$60.00'), findsNothing);
        expect(inside('分组1'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
    testWidgets('总览等待估值和历史时不显示空状态 $width', (tester) async {
      L10n.applyLanguage('zh');
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 950);
      addTearDown(tester.view.reset);
      final balances =
          Completer<(List<AssetBase>, List<AssetCategory>, List<String>)>();
      var history = Completer<List<PortfolioDay>>();
      var historyReads = 0;
      Widget shell({
        required bool loading,
        ValuationStatus status = ValuationStatus.ready,
        double cryptoUsd = 30,
        int revision = 0,
        double stockValue = 120,
      }) => MaterialApp(
        home: Scaffold(
          body: AnalysisPage(
            active: true,
            currency: 'USD',
            currencyInHeader: true,
            onCurrencyChanged: (_) {},
            onRegister: (_, _) {},
            stocks: [stock(custom: true, value: stockValue)],
            operations: const {},
            dividends: const {},
            dashboard: (
              load: () => balances.future,
              stockValue: stockValue,
              cryptoUsd: cryptoUsd,
              includeCrypto: status != ValuationStatus.checkingAccess,
              status: status,
              loading: loading,
              sampling: loading,
              demo: false,
              historyRevision: revision,
              loadHistory: () {
                historyReads++;
                return history.future;
              },
              refresh: () async => true,
            ),
          ),
        ),
      );
      final chart = find.byKey(const ValueKey('asset-history-chart'));
      final trendLoading = find.byKey(const ValueKey('overview-trend-loading'));
      final allocationLoading = find.byKey(
        const ValueKey('overview-allocation-loading'),
      );
      final trend = find.byKey(const ValueKey('overview-trend'));
      final allocation = find.byKey(const ValueKey('overview-allocation'));
      Finder inCard(Finder card, String label) =>
          find.descendant(of: card, matching: find.text(label));
      final unavailable = L10n.t('analysisUnavailable');
      final noTrend = find.descendant(
        of: trend,
        matching: find.byType(TrendEmpty),
      );

      await tester.pumpWidget(
        shell(
          loading: true,
          status: ValuationStatus.checkingAccess,
          cryptoUsd: 0,
        ),
      );
      expect(
        find.byKey(const ValueKey('overview-total-loading')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('overview-daily-loading')),
        findsOneWidget,
      );
      expect(allocationLoading, findsOneWidget);
      balances.complete(const (<AssetBase>[], <AssetCategory>[], <String>[]));
      await tester.pump();
      expect(trendLoading, findsOneWidget);
      expect(historyReads, 1);
      expect(allocationLoading, findsOneWidget);
      expect(inCard(trend, unavailable), findsNothing);
      expect(inCard(allocation, unavailable), findsNothing);

      final now = DateTime.now();
      PortfolioDay sample(int offset, double amount) => PortfolioDay.capture(
        assets: [],
        categories: [],
        stocks: [stock(custom: true, value: amount)],
        cryptoUsd: 30,
        rates: const {'USD': 1},
        now: DateTime(now.year, now.month, now.day - offset, 12),
      )!;
      history.complete([sample(1, 90), sample(0, 120)]);
      await tester.pumpAndSettle();
      expect(inCard(trend, r'$120.00'), findsNothing);
      expect(allocationLoading, findsOneWidget);
      expect(
        find.byKey(const ValueKey('overview-daily-loading')),
        findsOneWidget,
      );

      // 权益刚确认时，首个交易所返回的金额不是组合总额。
      await tester.pumpWidget(shell(loading: true, cryptoUsd: 5));
      await tester.pumpAndSettle();
      expect(inCard(trend, r'$125.00'), findsNothing);
      expect(inCard(trend, r'$150.00'), findsOneWidget);
      expect(inCard(allocation, '80.00%'), findsWidgets);
      expect(inCard(trend, unavailable), findsNothing);
      expect(inCard(allocation, unavailable), findsNothing);
      await tester.pumpWidget(shell(loading: false));
      await tester.pumpAndSettle();
      expect(allocationLoading, findsNothing);

      expect(chart, findsOneWidget);
      expect(
        tester
            .widget<ChartPeriodSelector>(find.byType(ChartPeriodSelector))
            .selected,
        ChartPeriod.month,
      );
      final metrics = find.byKey(const ValueKey('overview-metrics'));
      expect(inCard(metrics, r'+$30.00'), findsOneWidget);
      await tester.pumpWidget(shell(loading: false, stockValue: 200));
      expect(inCard(metrics, r'+$30.00'), findsOneWidget);
      expect(historyReads, 1);
      await tester.pumpWidget(shell(loading: false));

      await tester.pumpWidget(shell(loading: true));
      expect(chart, findsOneWidget);
      expect(inCard(allocation, '80.00%'), findsWidgets);
      expect(allocationLoading, findsNothing);
      expect(inCard(allocation, unavailable), findsNothing);

      for (final issue in [
        ValuationStatus.cryptoTimeout,
        ValuationStatus.cryptoIncomplete,
        ValuationStatus.stockIncomplete,
      ]) {
        await tester.pumpWidget(
          shell(loading: false, status: issue, cryptoUsd: 0),
        );
        await tester.pumpAndSettle();
        expect(inCard(trend, r'$150.00'), findsOneWidget);
        expect(inCard(metrics, r'+$30.00'), findsOneWidget);
        expect(inCard(allocation, '80.00%'), findsWidgets);
        expect(inCard(trend, issue.warning!), findsOneWidget);
        expect(find.textContaining(L10n.t('analysisCached')), findsNothing);
      }
      await tester.pumpWidget(shell(loading: false, cryptoUsd: 80));
      await tester.pumpAndSettle();
      expect(inCard(trend, r'$200.00'), findsOneWidget);
      expect(find.textContaining(L10n.t('analysisCached')), findsNothing);
      await tester.pumpWidget(shell(loading: false));
      await tester.pumpWidget(
        shell(loading: false, status: ValuationStatus.unavailable),
      );
      expect(chart, findsOneWidget);
      expect(inCard(allocation, '80.00%'), findsWidgets);
      expect(inCard(trend, L10n.t('analysisCached')), findsOneWidget);

      history = Completer<List<PortfolioDay>>();
      await tester.pumpWidget(
        shell(loading: true, stockValue: 160, revision: 1),
      );
      expect(historyReads, 1);
      await tester.pumpWidget(
        shell(loading: false, stockValue: 160, revision: 1),
      );
      expect(historyReads, 2);
      expect(inCard(trend, r'$150.00'), findsOneWidget);
      expect(inCard(metrics, r'+$30.00'), findsOneWidget);
      history.complete([sample(1, 90), sample(0, 160)]);
      await tester.pumpAndSettle();
      expect(inCard(trend, r'$190.00'), findsOneWidget);
      expect(inCard(metrics, r'+$70.00'), findsOneWidget);

      history = Completer<List<PortfolioDay>>();
      await tester.pumpWidget(shell(loading: false, revision: 2));
      expect(chart, findsOneWidget);
      history.complete([]);
      await tester.pumpAndSettle();
      expect(chart, findsNothing);
      expect(noTrend, findsOneWidget);

      await tester.ensureVisible(inCard(metrics, L10n.t('dashboardDaily')));
      await tester.tap(inCard(metrics, L10n.t('dashboardDaily')));
      await tester.pumpAndSettle();
      expect(find.textContaining(L10n.t('valuationMissing')), findsOneWidget);
      Navigator.pop(tester.element(find.byType(DetailListSheet)));
      await tester.pumpAndSettle();

      history = Completer<List<PortfolioDay>>();
      await tester.pumpWidget(shell(loading: false, revision: 3));
      history.complete([sample(1, 90), sample(0, 90.002)]);
      await tester.pumpAndSettle();
      await tester.ensureVisible(inCard(metrics, L10n.t('dashboardDaily')));
      await tester.tap(inCard(metrics, L10n.t('dashboardDaily')));
      await tester.pumpAndSettle();
      final sheet = find.byType(DetailListSheet);
      final zeroAmounts = inCard(sheet, r'$0.00');
      expect(zeroAmounts, findsNWidgets(4));
      for (final value in tester.widgetList<Text>(zeroAmounts)) {
        expect(value.style?.color, AppColors.textSecondary);
      }
      final zeroPercent = inCard(sheet, '0.00%');
      expect(zeroPercent, findsOneWidget);
      expect(
        tester.widget<Text>(zeroPercent).style?.color,
        AppColors.textSecondary,
      );
      expect(inCard(sheet, r'+$0.00'), findsNothing);
      Navigator.pop(tester.element(sheet));
      await tester.pumpAndSettle();
    });
  }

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
      const balances = (<AssetBase>[], <AssetCategory>[], <String>[]);
      Future<(List<AssetBase>, List<AssetCategory>, List<String>)> Function()
      load = () async => balances;
      Future<bool> Function() refresh = () async => true;
      final nextYear = DateTime.now().year + 1;
      final terms = [
        for (final (month, day, name) in [
          (1, 6, 'January bank'),
          (12, 24, 'December bank'),
        ])
          DepositTerm(
            TimeDeposit(
              id: name,
              name: name,
              durationMonths: 1,
              principal: 100,
              annualRate: 2,
              currency: 'USD',
              startDate: DateTime(nextYear, month - 1, day),
            ),
          ),
      ];
      ProfitSnapshot close(int month, double amount) {
        var d = DateTime.utc(nextYear - 1, month + 1, 0, 22);
        while (d.weekday > 5) {
          d = d.subtract(const Duration(days: 1));
        }
        return ProfitSnapshot(
          time: d,
          totalProfit: amount,
          holdingProfit: amount,
          holdingDividends: 0,
          closingRates: const {'USD': 1},
        );
      }

      final closes = [close(0, 90), close(1, 70)];
      final firstRead = Completer<List<ProfitSnapshot>>();
      Widget shell(String currency, {bool active = true}) => MaterialApp(
        home: Scaffold(
          body: AnalysisPage(
            active: active,
            loadTerms: () async => terms,
            loadAnnualCloses: ({targetCurrency = 'USD'}) async =>
                firstRead.future,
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
              load: load,
              stockValue: 120,
              cryptoUsd: 30,
              includeCrypto: true,
              status: ValuationStatus.ready,
              loading: false,
              sampling: false,
              demo: true,
              historyRevision: 0,
              loadHistory: () async => [],
              refresh: refresh,
            ),
          ),
        ),
      );
      await tester.pumpWidget(shell('USD'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(MonthlyAmountChart), findsNothing);
      firstRead.complete(closes);
      await tester.pumpAndSettle();
      expect(find.byType(AnalysisTab), findsNWidgets(6));
      expect(
        find.byKey(const ValueKey('portfolio-split')),
        width > 840 ? findsOneWidget : findsNothing,
      );
      expect(find.textContaining('150.00'), findsOneWidget);
      expect(
        tester
            .widget<ChartPeriodSelector>(find.byType(ChartPeriodSelector))
            .selected,
        ChartPeriod.month,
      );
      await tester.tap(find.text(L10n.t('dashboardDaily')).first);
      await tester.pumpAndSettle();
      final sheet = find.byType(DetailListSheet);
      expect(tester.widget<DetailListSheet>(sheet).itemCount, 2);
      Rect metric(String key) => tester.getRect(
        find.descendant(of: sheet, matching: find.text(L10n.t(key))),
      );
      final changeLabel = metric('activityChange');
      final percentLabel = metric('dashboardDailyPercent');
      final fxLabel = metric('dashboardDailyFx');
      final assetsLabel = metric('assetTotalAssets');
      expect(changeLabel.top, percentLabel.top);
      expect(fxLabel.top, assetsLabel.top);
      expect(fxLabel.top, greaterThan(changeLabel.bottom));
      expect(changeLabel.left, fxLabel.left);
      expect(percentLabel.right, assetsLabel.right);
      for (final (index, item) in L10n.dailyComparisonHelp(
        'dashboardDailyHelp',
      ).split('\n\n').indexed) {
        expect(
          find.descendant(of: sheet, matching: find.text('${index + 1}.')),
          findsOneWidget,
        );
        expect(find.text(item), findsOneWidget);
      }
      hide.value = true;
      await tester.pumpAndSettle();
      expect(tester.widget<DetailListSheet>(sheet).itemCount, 0);
      for (final (index, item) in L10n.dailyComparisonHelp(
        'dashboardDailyHelp',
      ).split('\n\n').indexed) {
        expect(
          find.descendant(of: sheet, matching: find.text('${index + 1}.')),
          findsOneWidget,
        );
        expect(find.text(item), findsOneWidget);
      }
      hide.value = false;
      await tester.pumpAndSettle();
      final stockRow = find
          .descendant(
            of: sheet,
            matching: find.widgetWithText(Row, L10n.t('tabStock')),
          )
          .first;
      final delta = find.descendant(
        of: stockRow,
        matching: find.byType(FittedBox),
      );
      expect(
        tester.getRect(delta).right,
        closeTo(tester.getRect(stockRow).right, .01),
      );
      for (final label in ['tabStock', 'cryptoTitle']) {
        expect(
          find.descendant(of: sheet, matching: find.text(L10n.t(label))),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(of: sheet, matching: find.textContaining('TEST')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: sheet,
          matching: find.text(L10n.t('dashboardDailyFx')),
        ),
        findsOneWidget,
      );
      hide.value = true;
      await tester.pumpAndSettle();
      expect(tester.widget<DetailListSheet>(sheet).itemCount, 0);
      expect(find.text(L10n.t('dashboardDailyFx')), findsNothing);
      hide.value = false;
      await tester.pumpAndSettle();
      Navigator.pop(tester.element(sheet));
      await tester.pumpAndSettle();
      await tester.pumpWidget(shell('USD', active: false));
      await tester.pumpAndSettle();
      final pending =
          Completer<(List<AssetBase>, List<AssetCategory>, List<String>)>();
      load = () => pending.future;
      await tester.pumpWidget(shell('USD'));
      await tester.pump();
      expect(find.textContaining('150.00'), findsOneWidget);
      expect(find.text('80.00%'), findsWidgets);
      expect(find.text('读取中…'), findsWidgets);
      expect(find.text('刷新中…'), findsNothing);
      pending.complete(balances);
      await tester.pumpAndSettle();
      final quotes = Completer<bool>();
      refresh = () => quotes.future;
      await tester.pumpWidget(shell('USD'));
      await tester.pumpAndSettle();
      final revision = CenterToast.revision;
      final refreshing = tester
          .widget<PortfolioPanes>(find.byType(PortfolioPanes).first)
          .onRefresh();
      await tester.pumpAndSettle();
      expect(CenterToast.revision, revision);
      final totalStatus = find.byKey(
        const ValueKey('overview-total-refreshing'),
      );
      expect(
        find.descendant(of: totalStatus, matching: find.text('刷新中…')),
        findsOneWidget,
      );
      final totalCard = find.byKey(const ValueKey('overview-trend'));
      final currencyLabel = find.descendant(
        of: totalCard,
        matching: find.text('USD'),
      );
      final title = find.text(L10n.t('assetTotalAssets'));
      final explore = find.byKey(const ValueKey('stock-explore'));
      expect(explore, findsNothing);
      expect(tester.getRect(totalStatus).left - tester.getRect(title).right, 6);
      expect(currencyLabel, findsNothing);
      expect(find.text('处理中…'), findsNothing);
      expect(
        find.byKey(const ValueKey('overview-allocation-refreshing')),
        findsOneWidget,
      );
      expect(find.textContaining('150.00'), findsOneWidget);
      quotes.complete(true);
      await refreshing;
      await tester.pumpAndSettle();
      expect(CenterToast.revision, revision + 1);
      expect(find.text('刷新中…'), findsNothing);
      expect(find.text(L10n.t('operationCompleted')), findsOneWidget);
      await tester.pump(CenterToast.duration);
      await tester.pumpAndSettle();

      refresh = () async => false;
      await tester.pumpWidget(shell('USD'));
      await tester.pumpAndSettle();
      await tester
          .widget<PortfolioPanes>(find.byType(PortfolioPanes).first)
          .onRefresh();
      await tester.pumpAndSettle();
      expect(CenterToast.revision, revision + 2);
      expect(find.text(L10n.t('operationCompleted')), findsNothing);
      await tester.pump(CenterToast.duration);
      await tester.pumpAndSettle();
      final chart = find.byKey(const ValueKey('asset-history-chart'));
      expect(tester.getSize(chart).height, width >= 840 ? 140 : 100);
      Rect section(String key) => tester.getRect(find.byKey(ValueKey(key)));
      final metricsCard = section('overview-metrics');
      expect(
        metricsCard.top - section('overview-trend').bottom,
        closeTo(8, .01),
      );
      final nextCard = section(
        width >= 840 ? 'overview-monthly' : 'overview-allocation',
      );
      expect(nextCard.top - metricsCard.bottom, closeTo(8, .01));
      final change = find.byKey(const ValueKey('asset-history-change'));
      expect(
        tester.getTopLeft(chart).dy - tester.getRect(change).bottom,
        closeTo(2, .01),
      );
      Map<String, Rect> layout() => {
        for (final key in [
          'overview-trend',
          'asset-history-chart',
          'overview-metrics',
          'overview-allocation',
          'overview-monthly',
        ])
          key: section(key),
      };
      final initialLayout = layout();
      final allocation = find.byKey(const ValueKey('overview-allocation'));
      List<String?> allocationText() => tester
          .widgetList<Text>(
            find.descendant(of: allocation, matching: find.byType(Text)),
          )
          .map((text) => text.data)
          .toList();
      final initialAllocation = allocationText();
      expect(initialAllocation, contains('80.00%'));
      final marker = find.byKey(const ValueKey('history-value'));
      final dateMarker = find.byKey(const ValueKey('history-date'));
      String? date() => tester
          .widget<Text>(
            find.descendant(of: dateMarker, matching: find.byType(Text)),
          )
          .data;

      await tester.tapAt(tester.getCenter(chart));
      await tester.pumpAndSettle();
      expect(layout(), initialLayout);
      expect(allocationText(), initialAllocation);
      expect(find.byKey(const ValueKey('history-close')), findsNothing);
      expect(marker, findsOneWidget);
      final firstSelection = date();
      final chartRect = tester.getRect(chart);
      final lastPoint = chartRect.centerRight - const Offset(1, 0);
      await tester.dragFrom(
        tester.getCenter(chart),
        lastPoint - chartRect.center,
      );
      await tester.pumpAndSettle();
      final selected = date();
      expect(selected, isNot(firstSelection));
      expect(layout(), initialLayout);
      expect(allocationText(), initialAllocation);
      expect(tester.getRect(chart).contains(tester.getCenter(marker)), isTrue);
      await tester.pumpWidget(shell('CNY'));
      await tester.pumpAndSettle();
      expect(date(), selected);
      expect(find.text(L10n.t('exchangeRateCannotValue')), findsNothing);
      final selectedLayout = layout();
      final currentAllocation = allocationText();
      await tester.tapAt(lastPoint);
      await tester.pumpAndSettle();
      expect(layout(), selectedLayout);
      expect(allocationText(), currentAllocation);
      expect(dateMarker, findsNothing);
      expect(marker, findsNothing);
      await tester.pumpWidget(shell('USD'));
      await tester.pumpAndSettle();
      final chartElement = tester.element(chart);
      await tester.tap(chart);
      await tester.pumpAndSettle();
      expect(dateMarker, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('analysisAnnual')));
      await tester.pumpAndSettle();
      expect(chart, findsNothing);
      await tester.ensureVisible(find.byKey(const ValueKey('cryptoOverview')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cryptoOverview')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));
      expect(tester.element(chart), same(chartElement));
      expect(allocationText(), initialAllocation);
      expect(dateMarker, findsNothing);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<MonthlyAmountChart>(find.byType(MonthlyAmountChart))
            .values
            .first,
        closes.last.time.isAfter(DateTime.now()) ? 9 : 9 - 20,
      );
      if (width > 840) {
        expect(find.text('TEST company'), findsOneWidget);
        expect(find.byKey(const ValueKey('heat-viewport')), findsOneWidget);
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
      final viewport = find.byKey(const ValueKey('heat-viewport'));
      if (width < 840) {
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -800),
        );
        await tester.pumpAndSettle();
      }
      if (width < 840) await tester.ensureVisible(viewport);
      await tester.pumpAndSettle();
      final center = tester.getCenter(viewport);
      await tester.dragFrom(center, const Offset(-150, 0));
      await tester.pumpAndSettle();
      expect(viewport.hitTestable(), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      final left = await tester.startGesture(center - const Offset(30, 0));
      final right = await tester.startGesture(center + const Offset(30, 0));
      for (final dx in [15.0, 30.0, 55.0, 70.0]) {
        await right.moveTo(center + Offset(30 + dx, 0));
        await left.moveTo(center - Offset(30 + dx, 0));
        await tester.pump();
      }
      await left.up();
      await right.up();
      await tester.pumpAndSettle();
      final label = find.text('TEST company');
      expect(tester.getSize(label).width, greaterThan(0));
      final fit = find.byKey(const ValueKey('heat-fit'));
      expect(
        find.descendant(of: fit, matching: find.text('100%')),
        findsNothing,
      );
      final x = tester.getCenter(label).dx;
      await tester.dragFrom(center, const Offset(70, 0));
      await tester.pumpAndSettle();
      expect(tester.getCenter(label).dx, greaterThan(x));
      final moved = tester.getCenter(label);
      await tester.dragFrom(center, const Offset(-80, -60));
      await tester.pumpAndSettle();
      expect(tester.getCenter(label).dx, lessThan(moved.dx));
      expect(tester.getCenter(label).dy, lessThan(moved.dy));
      await tester.tap(fit);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: fit, matching: find.text('100%')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('heat-plus')));
      await tester.pumpAndSettle();
      expect(find.text('200%'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('heat-minus')));
      await tester.pumpAndSettle();
      final firstEvent = find.text('January bank');
      final lastEvent = find.text('December bank');
      if (firstEvent.evaluate().isEmpty) {
        await tester.drag(
          find.byType(CustomScrollView).at(width >= 840 ? 1 : 0),
          const Offset(0, -600),
        );
        await tester.pumpAndSettle();
      }
      expect(tester.getTopLeft(firstEvent).dx, tester.getTopLeft(lastEvent).dx);
      final shortDate = find.text('1/6');
      final longDate = find.text('12/24');
      expect(tester.widget<Text>(shortDate).textAlign, TextAlign.end);
      expect(tester.widget<Text>(longDate).textAlign, TextAlign.end);
      expect(tester.getRect(shortDate).right, tester.getRect(longDate).right);
      final bar = find.byKey(const ValueKey('monthly-bar-0'));
      await tester.ensureVisible(bar);
      final before = tester
          .widget<MonthlyAmountChart>(find.byType(MonthlyAmountChart))
          .stockValues;
      if (!closes.last.time.isAfter(DateTime.now())) {
        expect(before?.first, -20);
      }
      await tester.tap(bar);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<MonthlyAmountChart>(find.byType(MonthlyAmountChart))
            .selectedMonth,
        0,
      );
      expect(tester.takeException(), isNull);
      expect(
        tester
            .widget<MonthlyAmountChart>(find.byType(MonthlyAmountChart))
            .stockValues,
        before,
      );
      await tester.ensureVisible(find.byKey(const ValueKey('cryptoOverview')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cryptoOverview')));
      await tester.pumpAndSettle();
      final jump = find.text("${L10n.t('incomeDetails')} ›");
      await tester.ensureVisible(jump);
      await tester.pumpAndSettle();
      await tester.tap(jump);
      await tester.pumpAndSettle();
      final details = find.text(L10n.t('incomeDetails')).hitTestable();
      expect(details, findsOneWidget);
      if (width >= 840) {
        expect(tester.getCenter(details).dx, greaterThan(width / 2));
      }
      await tester.ensureVisible(
        find.byKey(const ValueKey('analysisCalendar')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('analysisCalendar')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<AnalysisTab>(find.byKey(const ValueKey('analysisCalendar')))
            .selected,
        isTrue,
      );
      Rect bounds(String key) => tester.getRect(find.byKey(ValueKey(key)));
      final toolbar = bounds('calendar-toolbar');
      expect(toolbar.top - bounds('calendar-summary').bottom, closeTo(8, .01));
      expect(bounds('calendar-grid').top - toolbar.bottom, closeTo(8, .01));
    });
  }
}
