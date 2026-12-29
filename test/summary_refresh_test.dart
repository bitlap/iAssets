import 'package:assets/widgets/common/sensitive_text.dart';

import 'support/material_finders.dart';

import 'package:assets/widgets/stock/trading_account.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/asset/asset_header.dart';
import 'package:assets/widgets/stock/stock_header_card.dart';
import 'package:assets/widgets/stock/holding_summary_row.dart';
import 'package:assets/widgets/stock/stock_detail_row.dart';
import 'package:assets/widgets/stock/stock_logo.dart';
import 'package:assets/widgets/stock/holding_dividends_sheet.dart';
import 'package:assets/widgets/dividend/dividend_accounts.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/app_sliding_tab_track.dart';
import 'package:assets/config/stock_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/calculator_models.dart';
import 'package:assets/models/stock_model.dart' show ProfitSnapshot;
import 'package:assets/utils/trading_day_util.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/widgets/common/currency_selector.dart';
import 'package:assets/widgets/common/profit_chart.dart';
import 'package:assets/widgets/common/summary_metric.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:assets/widgets/common/detail_panel.dart';
import 'package:assets/widgets/records/record_list.dart';
import 'package:assets/widgets/common/exchange_rate_notice.dart';

import 'support/core_fixtures.dart' show stock, trade, dividend;

import 'package:assets/utils/stock_calculator.dart';

void checkHoldingSpacing(WidgetTester tester, {required bool hasTabs}) {
  final sheet = find.byType(AppFormSheet);
  final divider = find
      .descendant(of: sheet, matching: find.byType(AppDivider))
      .first;
  final track = find.byType(AppSlidingTabTrack);
  final header = tester.getRect(divider);
  final summary = find.byType(HoldingSummaryRow);
  final label = tester.getRect(
    find.descendant(
      of: summary,
      matching: find.text(
        hasTabs ? StockConfig.homeProfitHeader : StockConfig.recordsDivLabel,
      ),
    ),
  );
  final values = tester.getRect(
    find.descendant(of: summary, matching: find.byType(SensitiveText)).first,
  );
  if (hasTabs) {
    expect(
      tester.getRect(track).top - header.bottom,
      closeTo(AppFormSpacing.action, .1),
    );
  }
  final start = hasTabs ? tester.getRect(track).bottom : header.bottom;
  expect(label.top - start, closeTo(AppLayout.sectionGap, .1));
  expect(values.top - label.bottom, closeTo(AppLayout.listItemGap, .1));
  final next = find.byKey(const ValueKey('cumulative-summary'));
  expect(find.text(StockConfig.stockTotalValue), findsNothing);
  expect(
    find.text(L10n.t(hasTabs ? 'closedCumulative' : 'closedDividends')),
    findsOneWidget,
  );
  expect(
    find.text(L10n.t(hasTabs ? 'profitCumulative' : 'cumulativeDividends')),
    findsOneWidget,
  );
  final amounts = find.descendant(
    of: next,
    matching: find.byType(SensitiveText),
  );
  expect(amounts, findsNWidgets(2));
  final closed = tester.getRect(amounts.first);
  final cumulative = tester.getRect(amounts.last);
  expect(closed.right, lessThan(cumulative.left));
  final upper = find.descendant(
    of: summary,
    matching: find.byType(SensitiveText),
  );
  expect(tester.getRect(upper.first).left, closeTo(closed.left, .1));
  expect(tester.getRect(upper.last).right, closeTo(cumulative.right, .1));
  expect(closed.bottom, closeTo(cumulative.bottom, .1));
  expect(
    tester.getRect(next).bottom - cumulative.bottom,
    closeTo(AppLayout.sectionGap, .1),
  );
  expect(
    tester.getRect(find.byType(HoldingStockCard).first).top,
    closeTo(tester.getRect(next).bottom, .1),
  );
  expect(
    tester.getRect(next).top - values.bottom,
    closeTo(AppLayout.sectionGap, .1),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => '/tmp/iassets-tests',
        );
  });

  for (final wide in [false, true]) {
    testWidgets('同一股票按账户分列持仓盈亏，含息与不含息按各自盈亏金额降序，wide=$wide', (tester) async {
      tester.view.physicalSize = Size(wide ? 1024 : 390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final a = stock(symbol: 'AAA', profit: -10).openIn('FUTU');
      final b = stock(symbol: 'AAA', profit: 4).openIn('TIGER');
      final c = stock(symbol: 'BBB', profit: 2);
      final closed = stock(symbol: 'OLD', profit: 70, shares: 0);
      final summary = StockCalculator.calculateAssetSummary(
        [a, b, c, closed],
        {
          a.positionKey: [trade()],
          b.positionKey: [trade(price: 20)],
          c.positionKey: [trade()],
        },
        {
          a.positionKey: [
            dividend(amount: 1.5),
            dividend(date: DateTime(2100)),
          ],
          b.positionKey: [dividend(amount: .5)],
          closed.positionKey: [dividend()],
        },
        'USD',
      );
      expect(summary.holdingInvestment, 400);
      expect(summary.totalProfit, -4);
      expect(summary.holdingDividends.total, 18);
      var openedHistory = false;
      final rootPages = PageController(initialPage: 1);
      addTearDown(rootPages.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PageView(
              controller: rootPages,
              children: [
                const SizedBox.shrink(),
                SingleChildScrollView(
                  child: StockHeaderCard(
                    wide: wide,
                    selectedCurrency: 'USD',
                    totalAssets: summary.totalAssets,
                    totalMarketValue: summary.totalMarketValue,
                    totalCost: summary.totalCost,
                    totalProfit: summary.totalProfit,
                    totalRealizedPL: summary.totalRealizedPL,
                    totalProfitPercent: summary.totalProfitPercent,
                    holdingInvestment: summary.holdingInvestment,
                    onClosedHistory: () => openedHistory = true,
                    holdingProfits: summary.holdingProfits,
                    holdingDividends: summary.holdingDividends,
                    todayProfit: 3,
                    todayProfitPercent: 1,
                    totalSellAmount: 0,
                  ),
                ),
                const SizedBox.shrink(),
              ],
            ),
          ),
        ),
      );
      ProfitChartWidget chart() =>
          tester.widget<ProfitChartWidget>(find.byType(ProfitChartWidget));
      expect(chart().includeDividends, isTrue);
      expect(find.text('+14.00'), findsOneWidget);
      expect(find.text('+3.50%'), findsOneWidget);
      await tester.tap(find.text('+14.00'));
      await tester.pumpAndSettle();
      List<String> order() => tester
          .widgetList<HoldingStockCard>(find.byType(HoldingStockCard))
          .map((card) => card.stock.positionKey)
          .toList();
      // 含息时 8.50 > 3.50 > 2.00，不含息时 4.00 > 2.00 > -10.00。
      void checkSummary(String amount, String percent) {
        final row = find.byType(HoldingSummaryRow);
        expect(
          find.descendant(
            of: row,
            matching: find.text(StockConfig.stockTotalValue),
          ),
          findsNothing,
        );
        expect(
          find.descendant(of: row, matching: find.byType(SensitiveText)),
          findsNWidgets(2),
        );
        final values = [amount, percent]
            .map((text) => find.descendant(of: row, matching: find.text(text)))
            .toList();
        for (final value in values) {
          expect(value, findsOneWidget);
          expect(
            tester.getCenter(value).dy,
            closeTo(tester.getCenter(values.first).dy, .1),
          );
        }
        expect(find.byIcon(Icons.sort), findsNothing);
      }

      checkSummary(r'+$14.00', '+3.50%');
      checkHoldingSpacing(tester, hasTabs: true);
      expect(
        tester.getRect(find.text('+4.25%')).top -
            tester.getRect(find.text(r'+$8.50')).bottom,
        closeTo(AppLayout.listItemGap, .1),
      );
      final withDividends = [b.positionKey, a.positionKey, c.positionKey];
      final withoutDividends = [b.positionKey, c.positionKey, a.positionKey];
      expect(order(), withDividends);
      expect(find.byType(HoldingStockCard), findsNWidgets(3));
      expect(find.text('AAA company'), findsNWidgets(2));
      expect(find.text(r'+$8.50'), findsOneWidget);
      expect(find.text('+4.25%'), findsOneWidget);
      expect(find.text(r'+$3.50'), findsOneWidget);
      for (final pair in [('FUTU', r'+$3.50'), ('TIGER', r'+$8.50')]) {
        final card = find.ancestor(
          of: find.text(pair.$2),
          matching: find.byType(HoldingStockCard),
        );
        expect(
          find.descendant(
            of: card,
            matching: find.textContaining(accountName(pair.$1)),
          ),
          findsOneWidget,
        );
      }
      expect(find.text(r'+$2.00'), findsOneWidget);
      final indicator = find.byKey(
        const ValueKey('holding-profit-mode-indicator'),
      );
      final x = tester.getCenter(indicator).dx;
      final drag = await tester.startGesture(
        tester.getCenter(find.text('AAA company').first),
      );
      final pages = find.byKey(const ValueKey('holding-profit-pages'));
      final width = tester.getSize(pages).width;
      final left = tester.getTopLeft(pages).dx;
      final first = find.byKey(const ValueKey('holding-profit-page-included'));
      final second = find.byKey(const ValueKey('holding-profit-page-excluded'));
      await drag.moveBy(Offset(-width * .6, 0));
      await tester.pump();
      expect(
        tester.getCenter(indicator).dx,
        closeTo(x + tester.getSize(indicator).width * .6, .1),
      );
      expect(tester.getTopLeft(first).dx, closeTo(left - width * .6, .1));
      expect(tester.getTopLeft(second).dx, closeTo(left + width * .4, .1));
      await drag.up();
      await tester.pumpAndSettle();
      checkSummary(r'-$4.00', '-1.00%');
      expect(order(), withoutDividends);
      expect(find.text(r'-$10.00'), findsOneWidget);
      expect(find.text('-10.00%'), findsOneWidget);
      expect(find.text('-4.00'), findsOneWidget);
      expect(find.text('-1.00%'), findsNWidgets(2));
      expect(find.text('+3.00'), findsOneWidget);
      expect(chart().totalProfit, -4);
      expect(chart().includeDividends, isFalse);
      await tester.fling(pages, Offset(-width * .7, 0), 1500);
      await tester.pumpAndSettle();
      expect(rootPages.page, 1);
      expect(order(), withoutDividends);
      await tester.drag(
        find.text(L10n.t('profitWithoutDividends')),
        Offset(width * .65, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text(r'+$8.50'), findsOneWidget);
      expect(order(), withDividends);
      await tester.drag(
        find.text(L10n.t('profitWithDividends')),
        Offset(width * .72, 0),
      );
      await tester.pumpAndSettle();
      expect(rootPages.page, 1);
      expect(order(), withDividends);
      await tester.tap(find.text(L10n.t('profitWithoutDividends')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final progress =
          (tester.getCenter(indicator).dx - x) /
          tester.getSize(indicator).width;
      expect(progress, inExclusiveRange(0, 1));
      expect(tester.getTopLeft(first).dx, closeTo(left - width * progress, .1));
      expect(
        tester.getTopLeft(second).dx,
        closeTo(left + width * (1 - progress), .1),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(L10n.t('closedCumulative')));
      expect(openedHistory, isTrue);
      await tester.pumpAndSettle();
      expect(find.text('-4.00'), findsOneWidget);
      await tester.tap(find.text('-4.00'));
      await tester.pumpAndSettle();
      checkSummary(r'-$4.00', '-1.00%');
      expect(order(), withoutDividends);
      expect(find.text(r'-$10.00'), findsOneWidget);
      final hidden = PrivacyService.instance.hideAmounts;
      final old = hidden.value;
      addTearDown(() => hidden.value = old);
      hidden.value = true;
      await tester.pumpAndSettle();
      expect(find.text(r'-$10.00'), findsNothing);
      expect(find.text('-10.00%'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('点击持仓股息查看按税后金额倒排的明细，隐藏金额时不泄露金额和占比', (tester) async {
    final hidden = PrivacyService.instance.hideAmounts;
    final old = hidden.value;
    addTearDown(() => hidden.value = old);
    hidden.value = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StockHeaderCard(
              selectedCurrency: 'USD',
              totalAssets: 10000,
              totalMarketValue: 10000,
              totalCost: 9000,
              totalProfit: 1000,
              totalRealizedPL: 0,
              totalProfitPercent: 11.11,
              todayProfit: 10,
              todayProfitPercent: .1,
              totalSellAmount: 0,
              holdingDividends: HoldingDividends(
                items: [
                  HoldingDividendItem(
                    marketValue: 500,
                    trailingReceived: 10,
                    stock: stock(symbol: 'SMALL'),
                    byCurrency: const {'CNY': (original: 161, converted: 23)},
                  ),
                  HoldingDividendItem(
                    marketValue: 1000,
                    trailingReceived: 80,
                    stock: stock(symbol: 'LARGE'),
                    byCurrency: const {'USD': (original: 100, converted: 100)},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('123.00'), findsOneWidget);
    expect(find.text('1.23%'), findsOneWidget);
    final dividends = find.byType(SummaryMetric).last;
    expect(
      find.descendant(of: dividends, matching: find.byIcon(Icons.help_outline)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: dividends,
        matching: find.byIcon(Icons.chevron_right),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('123.00'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(AppFormSheet), findsOneWidget);
    // 汇总股息率按近 12 个月到账除以全部市值，含未派息的持仓。
    expect(find.text(L10n.t('incomeNetDividends')), findsNothing);
    expect(find.text(StockConfig.assetTotalDividendsHelp), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppFormSheet),
        matching: find.byType(DetailPanel),
      ),
      findsNothing,
    );
    expect(find.byType(RecordList), findsOneWidget);
    expect(find.text(r'$123.00'), findsNWidgets(2));
    expect(find.text('0.90%'), findsOneWidget);
    expect(find.text(StockConfig.recordsDivLabel), findsOneWidget);
    expect(find.text(L10n.t('holdingMarketYield')), findsOneWidget);
    expect(find.byIcon(Icons.sort), findsNothing);
    expect(find.text(r'$100.00'), findsOneWidget);
    expect(find.text('¥161.00'), findsOneWidget);
    expect(find.text(r'≈ $23.00'), findsOneWidget);
    expect(find.text(r'≈ $100.00'), findsNothing);
    final original = tester.getRect(find.text('¥161.00'));
    final converted = tester.getRect(find.text(r'≈ $23.00'));
    final single = tester.getRect(find.text(r'$100.00'));
    checkHoldingSpacing(tester, hasTabs: false);
    expect(converted.top - original.bottom, closeTo(AppLayout.listItemGap, .1));
    expect(original.right, closeTo(converted.right, .1));
    expect(single.right, closeTo(original.right, .1));
    final row = find.ancestor(
      of: find.text('LARGE company'),
      matching: find.byType(StockDetailRow),
    );
    final rowRect = tester.getRect(row);
    final yieldRect = tester.getRect(find.text('8.00%'));
    expect((single.top + yieldRect.bottom) / 2, closeTo(rowRect.center.dy, .1));
    expect(single.right, closeTo(yieldRect.right, .1));
    final iconRect = tester.getRect(
      find.descendant(of: row, matching: find.byType(StockLogo)),
    );
    final titleRect = tester.getRect(find.text('LARGE company'));
    final subtitleRect = tester.getRect(
      find.descendant(of: row, matching: find.textContaining('LARGE ·')),
    );
    expect(iconRect.center.dy, closeTo(rowRect.center.dy, .1));
    expect(
      (titleRect.top + subtitleRect.bottom) / 2,
      closeTo(rowRect.center.dy, .1),
    );
    expect(
      tester.getTopLeft(find.text('LARGE company')).dy,
      lessThan(tester.getTopLeft(find.text('SMALL company')).dy),
    );
    expect(
      tester.getTopLeft(find.text(StockConfig.assetTotalDividendsHelp)).dy,
      greaterThan(tester.getBottomLeft(find.text('SMALL company')).dy),
    );
    // 每只股票一张带边框的圆角卡片，卡片之间保留间距；说明跟随列表滚动。
    Rect cardRect(String name) {
      final row = find.ancestor(
        of: find.text(name),
        matching: find.byType(StockDetailRow),
      );
      final card = find
          .ancestor(of: row, matching: find.byType(DecoratedBox))
          .first;
      final decoration =
          tester.widget<DecoratedBox>(card).decoration as BoxDecoration;
      expect(
        decoration.borderRadius,
        BorderRadius.circular(AppLayout.cardRadius),
      );
      expect(decoration.border, isNotNull);
      return tester.getRect(card);
    }

    final sheetRect = tester.getRect(find.byType(AppFormSheet));
    final largeCard = cardRect('LARGE company');
    final smallCard = cardRect('SMALL company');
    for (final card in [largeCard, smallCard]) {
      expect(card.left, closeTo(sheetRect.left + 12, .01));
      expect(card.right, closeTo(sheetRect.right - 12, .01));
    }
    expect(
      smallCard.top - largeCard.bottom,
      closeTo(AppLayout.listItemGap, .01),
    );
    // 列表内不绘制分隔线，仅保留弹窗标题栏下方的一条。
    expect(
      find.descendant(
        of: find.byType(AppFormSheet),
        matching: find.byType(AppDivider),
      ),
      findsOneWidget,
    );
    final note = find.text(StockConfig.assetTotalDividendsHelp);
    expect(
      find.descendant(of: find.byType(RecordList), matching: note),
      findsOneWidget,
    );
    expect(tester.getTopLeft(note).dy, greaterThan(smallCard.bottom));
    hidden.value = true;
    await tester.pumpAndSettle();
    for (final value in [
      '123.00',
      '1.23%',
      '8.00%',
      '0.90%',
      r'$123.00',
      r'$100.00',
      '¥161.00',
      r'≈ $23.00',
    ]) {
      expect(find.text(value), findsNothing);
    }
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(AppFormSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('持仓股息同股分账户展示，按折算金额排序，原币和合计保持不变', (t) async {
    final s = stock(custom: true);
    final dividends = HoldingDividends(
      items: [
        HoldingDividendItem(
          marketValue: 500,
          trailingReceived: 10,
          stock: s.openIn(null),
          byCurrency: const {'HKD': (original: 80.004, converted: 10.004)},
        ),
        HoldingDividendItem(
          marketValue: 500,
          trailingReceived: 20,
          stock: s.openIn('IBKR'),
          byCurrency: const {'HKD': (original: 160.004, converted: 20.004)},
        ),
        HoldingDividendItem(
          marketValue: 400,
          trailingReceived: 0,
          stock: stock(symbol: 'OTHER', custom: true),
          byCurrency: const {'USD': (original: 18, converted: 18)},
        ),
      ],
    );
    await t.pumpWidget(const MaterialApp(home: Scaffold()));
    showHoldingDividendsSheet(
      t.element(find.byType(Scaffold)),
      dividends: dividends,
      marketValue: 1000,
      closedDividends: 5,
      currency: 'USD',
    );
    await t.pumpAndSettle();
    final rows = find.byType(StockDetailRow);
    expect(rows, findsNWidgets(3));
    expect(find.text(s.companyName), findsNWidgets(2));
    expect(find.byType(DividendAccountRow), findsNothing);
    expect(find.byIcon(Icons.keyboard_arrow_down), findsNothing);
    expect(t.widgetList<StockDetailRow>(rows).map((row) => row.stock.symbol), [
      'TEST',
      'OTHER',
      'TEST',
    ]);
    for (final (index, account, original, converted) in [
      (0, 'IBKR', r'HK$160.00', r'≈ $20.00'),
      (2, null, r'HK$80.00', r'≈ $10.00'),
    ]) {
      final row = rows.at(index);
      expect(
        find.descendant(
          of: row,
          matching: find.textContaining(accountName(account)),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text(original)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text(converted)),
        findsOneWidget,
      );
    }
    expect(find.byIcon(Icons.sort), findsNothing);
    expect(find.text(r'$5.00'), findsOneWidget);
    expect(find.text(r'$53.01'), findsOneWidget);
    expect(find.text('3.00%'), findsOneWidget);
    expect(find.text('4.00%'), findsOneWidget);
    expect(find.text('2.00%'), findsOneWidget);
    expect(dividends.total, closeTo(48.008, 1e-10));
    expect(dividends.items.first.stock.institutionId, isNull);
    final hidden = PrivacyService.instance.hideAmounts;
    addTearDown(() => hidden.value = false);
    hidden.value = true;
    await t.pumpAndSettle();
    expect(find.textContaining(r'$'), findsNothing);
    await t.tap(find.byIcon(Icons.close));
    await t.pumpAndSettle();
  });

  testWidgets('一只股票多币种派息只列一次，缺少汇率仍能查看原币', (tester) async {
    final dividends = HoldingDividends(
      items: [
        HoldingDividendItem(
          marketValue: 200,
          trailingReceived: double.nan,
          stock: stock(custom: true),
          byCurrency: const {
            'USD': (original: 12, converted: 12),
            'HKD': (original: 80, converted: 10),
            'EUR': (original: 35, converted: double.nan),
          },
        ),
      ],
    );
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
    );
    showHoldingDividendsSheet(
      tester.element(find.byType(Scaffold)),
      dividends: dividends,
      marketValue: 1000,
      currency: 'USD',
    );
    await tester.pumpAndSettle();
    expect(find.byType(StockDetailRow), findsOneWidget);
    expect(find.text(r'$12.00'), findsOneWidget);
    expect(find.text(r'HK$80.00'), findsOneWidget);
    expect(find.text(r'≈ $10.00'), findsOneWidget);
    expect(find.text('€35.00'), findsOneWidget);
    expect(find.textContaining('≈'), findsOneWidget);
    expect(find.text('—'), findsNWidgets(5));
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
  });

  testWidgets('持仓股息底部弹窗按内容定高，长列表保留关闭按钮，横屏大字可滚到底部说明', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.display.resetSize);
    Future<void> open(Size size, int count, {double scale = 1}) async {
      tester.view.display.size = size;
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showHoldingDividendsSheet(
                  context,
                  marketValue: 10000,
                  dividends: HoldingDividends(
                    items: [
                      for (var i = 0; i < count; i++)
                        HoldingDividendItem(
                          marketValue: 100,
                          trailingReceived: 1,
                          stock: stock(symbol: 'T$i', custom: true),
                          byCurrency: {
                            'CNY': (
                              original: (i + 1) * 7.0,
                              converted: i + 1.0,
                            ),
                          },
                        ),
                    ],
                  ),
                  currency: 'USD',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    Future<void> close() async {
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.byType(AppFormSheet), findsNothing);
    }

    const phone = Size(390, 844);
    await open(phone, 0);
    final empty = find.text(L10n.t('dividendOverviewEmpty'));
    expect(empty, findsOneWidget);
    expect(
      find.ancestor(of: empty, matching: find.byType(DetailPanel)),
      findsNothing,
    );
    expect(find.text(StockConfig.assetTotalDividendsHelp), findsNothing);
    expect(find.byType(DetailPanel), findsNothing);
    final sheet = find.byType(AppFormSheet);
    expect(tester.getBottomLeft(sheet).dy, closeTo(phone.height, 1));
    // 空列表不显示底部说明，弹窗只包住空状态。
    expect(find.byType(RecordList), findsNothing);
    expect(tester.getSize(sheet).height, lessThan(phone.height * .5));
    await close();

    await open(phone, 30);
    expect(find.byType(RecordList), findsOneWidget);
    expect(
      tester.getSize(sheet).height,
      lessThanOrEqualTo(phone.height * .85 + 1),
    );
    final top = tester.getTopLeft(find.byIcon(Icons.close));
    final scroll = find
        .descendant(
          of: find.byType(AppFormSheet),
          matching: find.byType(Scrollable),
        )
        .last;
    expect(scroll, findsOneWidget);
    await tester.drag(scroll, const Offset(0, -2400));
    await tester.pumpAndSettle();
    final listNote = find.text(StockConfig.assetTotalDividendsHelp);
    expect(listNote, findsOneWidget);
    expect(listNote.hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(find.byIcon(Icons.close)), top);
    await close();

    await open(const Size(680, 320), 6, scale: 1.7);
    final note = find.text(StockConfig.assetTotalDividendsHelp);
    await tester.scrollUntilVisible(
      note,
      80,
      scrollable: find
          .descendant(
            of: find.byType(AppFormSheet),
            matching: find.byType(Scrollable),
          )
          .last,
    );
    await tester.pumpAndSettle();
    expect(note.hitTestable(), findsOneWidget);
    await close();
  });

  for (final wide in [false, true]) {
    testWidgets('盈亏曲线展开和再次折叠保持同一顶部位置 wide=$wide', (tester) async {
      tester.view.physicalSize = Size(wide ? 1024 : 360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final now = DateTime.now();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: StockHeaderCard(
                wide: wide,
                selectedCurrency: 'USD',
                totalAssets: 100,
                totalMarketValue: 100,
                totalCost: 80,
                totalProfit: 20,
                totalRealizedPL: 0,
                totalProfitPercent: 25,
                todayProfit: 1,
                todayProfitPercent: 1,
                totalSellAmount: 0,
                todaySeries: (
                  day: TradingDayUtil.tradingDayKey(now),
                  baseline: 19.0,
                  latest: null,
                  points: [
                    ProfitSnapshot(time: now, totalProfit: 19),
                    ProfitSnapshot(
                      time: now.add(const Duration(seconds: 1)),
                      totalProfit: 20,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Rect rect(String key) => tester.getRect(find.byKey(ValueKey(key)));
      List<double> tops() => [
        tester.getTopLeft(find.byType(SummaryCardFrame)).dy,
        tester.getTopLeft(find.text(r'$100.00')).dy,
        tester.getTopLeft(find.byType(ProfitChartWidget)).dy,
      ];
      final initial = tops();
      final preview = rect('profit-preview');
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      final expanded = tops();
      final plot = rect('profit-plot');
      await tester.tap(find.byIcon(Icons.expand_less));
      await tester.pumpAndSettle();
      expect(expanded, initial);
      expect(tops(), initial);
      expect(rect('profit-preview'), preview);
      expect(plot.height, closeTo(wide ? 140 : 100, .01));
      expect(plot.top, preview.top);
    });
  }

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
        todaySeries: const (
          day: '',
          baseline: null,
          latest: null,
          points: <ProfitSnapshot>[],
        ),
        todayProfit: 1,
        todayProfitPercent: 1,
        totalSellAmount: 0,
      );

      await tester.pumpWidget(page(stock()));
      final metrics = find.byType(SummaryMetric);
      expect(metrics, findsNWidgets(3));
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
        closeTo(2, .01),
      );
      void expectSummarySpacing(String label, Rect last, {double bottom = 10}) {
        expect(find.byType(ExchangeRateNotice), findsNothing);
        expect(find.textContaining(L10n.t('exchangeRateStatus')), findsNothing);
        final frame = tester.getRect(find.byType(SummaryCardFrame));
        expect(find.byType(CurrencySelectorButton), findsNothing);
        final title = tester.getRect(find.text(label));
        expect(title.top - frame.top, inInclusiveRange(10.5, 12.5));
        expect(
          tester.getRect(find.text(r'$100.00')).top - frame.top,
          closeTo(30.5, .01),
        );
        expect(frame.bottom - last.bottom, closeTo(bottom + .5, .01));
      }

      expectSummarySpacing(
        "${L10n.t('cryptoAll')} · ${L10n.t('assetTotalAssets')}",
        toggleRect,
        bottom: 2,
      );
      final metricsBottom = tester.getRect(metrics.first).bottom;
      expect(
        tester.getRect(find.byKey(const ValueKey('profit-preview'))).top -
            metricsBottom,
        closeTo(2, .01),
      );
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      final ranges = tester.getRect(
        find.descendant(
          of: find.byType(ProfitChartWidget),
          matching: find.byType(Wrap),
        ),
      );
      final plot = tester.getRect(
        find.byKey(const ValueKey('profit-expanded-chart')),
      );
      expect(plot.top - metricsBottom, closeTo(2, .01));
      expect(ranges.top - plot.bottom, closeTo(8, .01));
      final collapse = tester.getRect(
        find.widgetWithIcon(TextButton, Icons.expand_less),
      );
      expect(collapse.size, Size(toggleRect.width, 44));
      final help = tester.getRect(
        find.byKey(const ValueKey('profit-chart-help')),
      );
      expect(help.height, 44);
      expect(help.center.dy, collapse.center.dy);
      expect(collapse.top - ranges.bottom, closeTo(2, .01));
      expect(
        tester.getRect(find.byType(SummaryCardFrame)).bottom - collapse.bottom,
        closeTo(2.5, .01),
      );
      await tester.tap(find.byIcon(Icons.expand_less));
      await tester.pumpAndSettle();
      expect(tester.getRect(toggle), toggleRect);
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
      expect(tester.takeException(), isNull);

      Widget asset() => AssetHeader(
        totalAssets: 100,
        stockTotalValue: 50,
        currency: 'USD',
        totalsByType: const {},
      );

      await tester.pumpWidget(page(asset()));
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expectSummarySpacing(
        StockConfig.assetTotalAssets,
        tester.getRect(find.byType(SummaryMetric).first),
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

  test('today help follows active holdings and display currency', () {
    final standard = StockConfig.todayProfitHelp([
      stock(),
      stock(custom: true, shares: 0),
    ], 'USD');
    expect(standard, contains(L10n.t('stockSessionHelp')));
    expect(standard, isNot(contains(L10n.t('customStockSessionHelp'))));
    expect(standard, isNot(contains(L10n.t('marketCalendarHint'))));
    expect(standard, isNot(contains(L10n.t('todayProfitRateHelp'))));
    final custom = StockConfig.todayProfitHelp([
      stock(),
      stock(custom: true),
    ], 'EUR');
    expect(custom, contains(L10n.t('customStockSessionHelp')));
    expect(custom, isNot(contains(L10n.t('stockSessionHelp'))));
    expect(custom, contains(L10n.t('todayProfitRateHelp')));
  });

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
              totalSellAmount: 0,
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
            of: findTooltip(StockConfig.todayProfitHelp(const [], 'USD')),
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
              totalSellAmount: 60,
            ),
          ),
        );
        await tester.tap(find.byIcon(Icons.help_outline).first);
        await tester.pumpAndSettle();
        expect(find.text(StockConfig.assetTotalAssetsHelp), findsOneWidget);
        expect(find.text(StockConfig.assetTotalSellAmount), findsNothing);
        expect(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.text(StockConfig.assetTotalDividends),
          ),
          findsNothing,
        );
        expect(
          find.text("${L10n.t('cryptoAll')} · ${L10n.t('assetTotalAssets')}"),
          findsNWidgets(2),
        );
        expect(tester.takeException(), isNull);

        Navigator.of(
          tester.element(find.text(StockConfig.assetTotalAssetsHelp)),
        ).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SummaryMetric).first);
        await tester.pumpAndSettle();
        expect(find.text(L10n.t('profitWithDividends')), findsOneWidget);
        expect(find.text(L10n.t('profitWithoutDividends')), findsOneWidget);
        expect(find.text(StockConfig.homeProfitHeader), findsOneWidget);
        expect(find.text(L10n.t('holdingProfitRate')), findsOneWidget);
        expect(find.text(StockConfig.stockTotalValue), findsNothing);
        expect(find.text(L10n.t('closedCumulative')), findsOneWidget);
        expect(find.text(L10n.t('profitCumulative')), findsOneWidget);
        expect(find.text(StockConfig.assetCostDetailLabel), findsNothing);
        expect(find.text(StockConfig.assetTotalRealizedPL), findsNothing);
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.byType(AppFormSheet))).pop();
        await tester.pumpAndSettle();
        await tester.tap(
          findTooltip(StockConfig.todayProfitHelp(const [], 'USD')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining(L10n.t('stockSessionHelp')), findsOneWidget);
        expect(
          find.textContaining(L10n.t('todayProfitRateHelp')),
          findsNothing,
        );
        Navigator.of(
          tester.element(
            find.text(StockConfig.todayProfitHelp(const [], 'USD')),
          ),
        ).pop();
        await tester.pumpAndSettle();
        await tester.pumpWidget(
          page(
            AssetHeader(
              totalAssets: 150,
              stockTotalValue: 90,
              currency: 'USD',
              totalsByType: const {},
            ),
          ),
        );
        await tester.tap(find.text(StockConfig.assetPositionRatioLabel));
        await tester.pumpAndSettle();
        expect(find.text(StockConfig.assetOverallAssetsHelp), findsOneWidget);
        expect(find.text('60.00%'), findsOneWidget);
        expect(find.text('0.00%'), findsOneWidget);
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
              totalSellAmount: 0,
            ),
          ),
        );
        final stockAmount = tester.getRect(find.text(r'$100.00'));
        final heading = tester.getRect(
          find.text("${L10n.t('cryptoAll')} · ${L10n.t('assetTotalAssets')}"),
        );
        expect(stockAmount.top - heading.bottom, inInclusiveRange(4, 6));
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
              totalsByType: const {},
            ),
          ),
        );
        final assetAmount = tester.getRect(find.text(r'$100.00'));
        final assetTitle = tester.getRect(
          find.text(StockConfig.assetTotalAssets),
        );
        final action = tester.getRect(
          find.text(StockConfig.assetPositionRatioLabel),
        );
        // 窄屏译文可能换行，只有标题多出的行高可以下推金额。
        expect(
          assetAmount.top - stockAmount.top,
          closeTo(
            action.top - assetTitle.top - (heading.height - assetTitle.height),
            2,
          ),
        );
        expect(assetAmount.top - action.bottom, inInclusiveRange(4, 6));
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
                    totalSellAmount: 300,
                  ),
                ),
              ),
            ),
          ),
        );
        expect(
          find.text("${L10n.t('cryptoAll')} · ${L10n.t('assetTotalAssets')}"),
          findsOneWidget,
        );
        expect(find.text(StockConfig.assetTotalProfit), findsOneWidget);
        expect(find.text(StockConfig.assetTodayProfit), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
