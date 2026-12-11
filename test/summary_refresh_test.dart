import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/asset/asset_header.dart';
import 'package:assets/widgets/stock/stock_header_card.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/config/stock_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/currency_selector.dart';
import 'package:assets/widgets/common/profit_chart.dart';
import 'package:assets/widgets/common/summary_metric.dart';
import 'package:assets/widgets/common/exchange_rate_notice.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => '/tmp/iassets-tests',
        );
  });

  for (final brightness in Brightness.values) {
    testWidgets('summary cards omit internal refresh bars in $brightness', (
      tester,
    ) async {
      AppColors.applyBrightness(brightness);
      Widget page(Widget child) => MaterialApp(
        theme: AppTheme.data(brightness),
        home: Scaffold(body: SingleChildScrollView(child: child)),
      );

      Widget stock() => StockHeaderCard(
        selectedCurrency: 'USD',
        totalAssets: 100,
        totalMarketValue: 100,
        totalCost: 80,
        totalProfit: 20,
        totalRealizedPL: 0,
        totalProfitPercent: 25,
        todayProfit: 1,
        todayProfitPercent: 1,
        totalAfterTaxDividends: 0,
        totalSellAmount: 0,
        onCurrencyChanged: (_) {},
      );

      await tester.pumpWidget(page(stock()));
      final metrics = find.byType(SummaryMetric);
      expect(metrics, findsNWidgets(2));
      final total = tester.getRect(find.text(r'$100.00'));
      expect(tester.getRect(metrics.first).top - total.bottom, closeTo(8, .01));
      for (final metric in metrics.evaluate()) {
        final widget = metric.widget as SummaryMetric;
        final labelRow = find
            .descendant(of: find.byWidget(widget), matching: find.byType(Row))
            .first;
        expect(
          tester.getRect(find.byWidget(widget.value)).top -
              tester.getRect(labelRow).bottom,
          closeTo(4, .01),
        );
        expect(
          tester.getSize(find.byWidget(widget)).height,
          greaterThanOrEqualTo(44),
        );
      }
      final toggle = find.widgetWithIcon(TextButton, Icons.expand_more);
      final toggleRect = tester.getRect(toggle);
      expect(toggleRect.height, closeTo(28, .01));
      expect(
        toggleRect.top -
            tester.getRect(find.byKey(const ValueKey('profit-preview'))).bottom,
        closeTo(4, .01),
      );
      final notice = find.byType(ExchangeRateNotice);
      final noticeContent = find
          .descendant(of: notice, matching: find.byType(Column))
          .first;
      final footer = tester.getRect(notice);
      expect(footer.top, closeTo(toggleRect.bottom, .01));
      final footerContainer = tester.widget<Container>(
        find.descendant(of: notice, matching: find.byType(Container)).first,
      );
      expect(footerContainer.margin, const EdgeInsets.only(top: 4));
      final content = tester.getRect(noticeContent);
      // 顶部 margin 不属于分隔线以内的页脚，边框与卡片各半点。
      expect(content.top - footer.top - 4, closeTo(8.5, .01));
      expect(footer.bottom - content.bottom, closeTo(8, .01));
      expect(content.center.dx, closeTo(footer.center.dx, .01));
      final stockGradient =
          tester
                  .widget<SummaryCardFrame>(find.byType(SummaryCardFrame))
                  .gradient
              as LinearGradient;
      expect(
        stockGradient.colors.first.computeLuminance(),
        brightness == Brightness.light ? greaterThan(.7) : lessThan(.1),
      );
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(
        tester
            .getRect(
              find.textContaining('${L10n.t('exchangeRateStatus')}:').first,
            )
            .top,
        greaterThan(tester.getRect(find.byType(ProfitChartWidget)).bottom),
      );
      expect(tester.takeException(), isNull);

      Widget asset() => AssetHeader(
        totalAssets: 100,
        stockTotalValue: 50,
        currency: 'USD',
        onCurrencyTap: (_) {},
        totalsByType: const {},
      );

      await tester.pumpWidget(page(asset()));
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(
        tester
            .getRect(
              find.textContaining('${L10n.t('exchangeRateStatus')}:').first,
            )
            .top,
        greaterThan(tester.getRect(find.text(StockConfig.tabStock)).bottom),
      );
      final assetGradient =
          tester
                  .widget<SummaryCardFrame>(find.byType(SummaryCardFrame))
                  .gradient
              as LinearGradient;
      expect(
        assetGradient.colors.first.computeLuminance(),
        brightness == Brightness.light ? greaterThan(.7) : lessThan(.1),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('today profit icons and amount follow the market color setting', (
    tester,
  ) async {
    AppColors.applyBrightness(Brightness.light);
    AppColors.applyMarketColorPreference(true);
    addTearDown(() => AppColors.applyMarketColorPreference(true));

    double todayProfit = 10;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: AppColors.marketColorNotifier,
            builder: (context, _, _) => StockHeaderCard(
              selectedCurrency: 'USD',
              totalAssets: 100,
              totalMarketValue: 100,
              totalCost: 80,
              totalProfit: 20,
              totalRealizedPL: 0,
              totalProfitPercent: 25,
              todayProfit: todayProfit,
              todayProfitPercent: todayProfit,
              totalAfterTaxDividends: 0,
              totalSellAmount: 0,
              onCurrencyChanged: (_) {},
            ),
          ),
        ),
      ),
    );

    Color? todayIconColor() =>
        tester.widget<Icon>(find.byIcon(Icons.today)).color;
    Color? todayHelpColor() => tester
        .widget<Icon>(
          find.descendant(
            of: find.byTooltip(StockConfig.assetTodayProfitHelp),
            matching: find.byIcon(Icons.help_outline),
          ),
        )
        .color;

    expect(todayIconColor(), AppColors.danger);
    expect(todayHelpColor(), AppColors.danger);
    expect(
      tester.widget<Text>(find.text('+10.00')).style?.color,
      AppColors.danger,
    );

    AppColors.applyMarketColorPreference(false);
    await tester.pump();
    expect(todayIconColor(), AppColors.success);
    expect(todayHelpColor(), AppColors.success);
    expect(
      tester.widget<Text>(find.text('+10.00')).style?.color,
      AppColors.success,
    );

    todayProfit = -10;
    AppColors.applyMarketColorPreference(true);
    await tester.pump();
    expect(todayIconColor(), AppColors.success);
    expect(todayHelpColor(), AppColors.success);
    expect(
      tester.widget<Text>(find.text('-10.00')).style?.color,
      AppColors.success,
    );
  });

  for (final language in L10n.languages.keys) {
    testWidgets(
      'asset help fits a narrow screen with large text in $language',
      (tester) async {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        L10n.applyLanguage(language);
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        Widget page(Widget child) => MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: Scaffold(body: SingleChildScrollView(child: child)),
        );
        await tester.pumpWidget(
          page(
            StockHeaderCard(
              selectedCurrency: 'USD',
              totalAssets: 90,
              totalMarketValue: 90,
              totalCost: 40,
              totalProfit: 50,
              totalRealizedPL: 0,
              totalProfitPercent: 50,
              todayProfit: 0,
              todayProfitPercent: 0,
              totalAfterTaxDividends: 0,
              totalSellAmount: 60,
              onCurrencyChanged: (_) {},
            ),
          ),
        );
        await tester.tap(find.byIcon(Icons.help_outline).first);
        await tester.pumpAndSettle();
        expect(find.text(StockConfig.assetTotalAssetsHelp), findsOneWidget);
        expect(find.text(StockConfig.assetTotalSellAmount), findsNothing);
        expect(find.text(StockConfig.assetTotalDividends), findsNothing);
        expect(find.text(StockConfig.assetTotalCost), findsNothing);
        expect(tester.takeException(), isNull);

        Navigator.of(
          tester.element(find.text(StockConfig.assetTotalAssetsHelp)),
        ).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.help_outline).at(1));
        await tester.pumpAndSettle();
        expect(find.text(StockConfig.assetTotalProfitHelp), findsOneWidget);
        expect(find.text(StockConfig.assetCostDetailLabel), findsOneWidget);
        // 标题已统一为持仓盈亏，同名文字在弹窗中只能出现一次。
        expect(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.text(StockConfig.assetFloatProfitLabel),
          ),
          findsOneWidget,
        );
        expect(find.text(StockConfig.assetTotalRealizedPL), findsNothing);
        expect(tester.takeException(), isNull);
        Navigator.of(
          tester.element(find.text(StockConfig.assetTotalProfitHelp)),
        ).pop();
        await tester.pumpAndSettle();
        await tester.pumpWidget(
          page(
            AssetHeader(
              totalAssets: 150,
              stockTotalValue: 90,
              currency: 'USD',
              onCurrencyTap: (_) {},
              totalsByType: const {},
            ),
          ),
        );
        await tester.tap(find.byIcon(Icons.help_outline).first);
        await tester.pumpAndSettle();
        expect(find.text(StockConfig.assetOverallAssetsHelp), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final language in [L10n.langZh, L10n.langEn, L10n.langZhHant]) {
    testWidgets(
      'daily performance does not shift the asset total in $language',
      (tester) async {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        L10n.applyLanguage(language);
        Widget page(Widget child) => MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: Scaffold(body: SingleChildScrollView(child: child)),
        );
        await tester.pumpWidget(
          page(
            StockHeaderCard(
              selectedCurrency: 'USD',
              totalAssets: 100,
              totalMarketValue: 100,
              totalCost: 80,
              totalProfit: 20,
              totalRealizedPL: 0,
              totalProfitPercent: 25,
              todayProfit: -123456.78,
              todayProfitPercent: -12.34,
              totalAfterTaxDividends: 0,
              totalSellAmount: 0,
              onCurrencyChanged: (_) {},
            ),
          ),
        );
        final stockAmount = tester.getRect(find.text(r'$100.00'));
        final currency = tester.getRect(find.byType(CurrencySelectorButton));
        expect(stockAmount.top - currency.bottom, inInclusiveRange(4, 5));
        expect(
          tester.getRect(find.text('-12.34%')).left,
          closeTo(tester.getRect(find.byIcon(Icons.today)).left, .01),
        );
        final today = tester.getRect(find.text(StockConfig.assetTodayProfit));
        expect(
          today.top,
          closeTo(
            tester.getRect(find.text(StockConfig.assetTotalProfit)).top,
            .01,
          ),
        );
        expect(
          today.bottom,
          lessThan(tester.getRect(find.byType(ProfitChartWidget)).top),
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(
          page(
            AssetHeader(
              totalAssets: 100,
              stockTotalValue: 100,
              currency: 'USD',
              onCurrencyTap: (_) {},
              totalsByType: const {},
            ),
          ),
        );
        expect(
          tester.getRect(find.text(r'$100.00')).top,
          closeTo(stockAmount.top, .01),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  test('refresh subtitle omits seconds', () {
    L10n.applyLanguage('en');
    addTearDown(() => L10n.applyLanguage('zh'));
    expect(
      formatRefreshTime(DateTime(2026, 11, 4, 9, 7, 59)),
      '11/4/2026 9:07\u202fAM',
    );
  });

  for (final brightness in Brightness.values) {
    testWidgets('股票汇总在窄屏、平板与大字体下保持可读：$brightness', (tester) async {
      tester.view.physicalSize = const Size(1024, 1366);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      L10n.applyLanguage(L10n.langEn);
      AppColors.applyBrightness(brightness);
      for (final sample in [
        for (final width in [320.0, 1024.0])
          for (final scale in [1.0, 2.0, 3.0]) (width, scale),
      ]) {
        tester.view.physicalSize = Size(sample.$1, 1800);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(sample.$2)),
                child: SingleChildScrollView(
                  child: StockHeaderCard(
                    selectedCurrency: 'USD',
                    totalAssets: 1000,
                    totalMarketValue: 1000,
                    totalCost: 700,
                    totalProfit: 300,
                    totalRealizedPL: 100,
                    totalProfitPercent: 30,
                    todayProfit: -12,
                    todayProfitPercent: -1.2,
                    totalAfterTaxDividends: 20,
                    totalSellAmount: 300,
                    onCurrencyChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        expect(find.text(StockConfig.assetTotalAssets), findsOneWidget);
        expect(find.text(StockConfig.assetTotalProfit), findsOneWidget);
        expect(find.text(StockConfig.assetTodayProfit), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
