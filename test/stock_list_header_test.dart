import 'package:assets/widgets/common/app_tap_surface.dart';

import 'support/material_finders.dart';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:assets/widgets/common/portfolio_section_heading.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:assets/l10n/l10n.dart';
import 'package:assets/config/stock_config.dart';
import 'package:assets/utils/market_util.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/stock/stock_list_header.dart';
import 'package:assets/widgets/stock/stock_style.dart';
import 'package:assets/widgets/stock/stock_card.dart';
import 'package:assets/models/stock_model.dart';

void main() {
  testWidgets('平仓记录在所有语言下保持单行，空间不足时图标仍可点击', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() => L10n.applyLanguage('zh'));
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      for (final (width, scale) in [(402.0, 1.0), (320.0, 1.0), (320.0, 2.0)]) {
        tester.view.physicalSize = Size(width, 1100);
        var opened = false;
        final reason = '$language / $width / $scale';
        await tester.pumpWidget(
          MaterialApp(
            locale: L10n.currentLocale,
            supportedLocales: L10n.supportedLocales,
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: StockListHeader(
                  sortColumn: 'name',
                  sortAscending: true,
                  onColumnTap: (_) {},
                  filterMarket: null,
                  onMarketChanged: (_) {},
                  onHistory: () => opened = true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final button = find.byKey(const ValueKey('closed-positions'));
        final label = find.descendant(
          of: button,
          matching: find.text(L10n.t('closedPositions')),
        );
        final icon = find.descendant(
          of: button,
          matching: find.byIcon(Icons.history),
        );
        expect(icon.hitTestable(), findsOneWidget, reason: reason);
        if (label.evaluate().isEmpty) {
          expect(
            tester.widget<Icon>(icon).semanticLabel,
            L10n.t('closedPositions'),
            reason: reason,
          );
          expect(findTooltip(L10n.t('closedPositions')), findsOneWidget);
        } else {
          expect(label.hitTestable(), findsOneWidget, reason: reason);
          expect(tester.widget<Text>(label).maxLines, 1);
          expect(tester.widget<Text>(label).softWrap, isFalse);
        }
        final title = tester.getRect(find.text(StockConfig.stockMarketTitle));
        final action = tester.getRect(button);
        expect(action.overlaps(title), isFalse, reason: reason);
        expect(action.left, greaterThanOrEqualTo(15.99), reason: reason);
        expect(action.right, lessThanOrEqualTo(width - 15.99), reason: reason);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(opened, isTrue, reason: reason);
        expect(tester.takeException(), isNull, reason: reason);
      }
    }
  });

  testWidgets('只显示全部和已持仓市场，无额外下拉菜单，保留市场颜色', (tester) async {
    L10n.applyLanguage('zh');
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => StockListHeader(
              sortColumn: 'name',
              sortAscending: true,
              onColumnTap: (_) {},
              filterMarket: selected,
              onMarketChanged: (v) => setState(() => selected = v),
              heldMarkets: const {MarketUtil.exchangeNASDAQ},
            ),
          ),
        ),
      ),
    );
    final outside = find.text(MarketUtil.marketLabel(MarketUtil.exchangeNYSE));
    expect(
      find.text(MarketUtil.marketLabel(MarketUtil.exchangeNASDAQ)),
      findsOneWidget,
    );
    expect(outside, findsNothing);
    expect(find.byType(FilterPill), findsNWidgets(2));
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    expect(find.text(L10n.t('filterMarketTitle')), findsNothing);
    final market = find.text(MarketUtil.marketLabel(MarketUtil.exchangeNASDAQ));
    expect(
      tester.widget<Text>(market).style!.color,
      StockStyle.marketColor(MarketUtil.exchangeNASDAQ),
    );
    await tester.tap(market);
    await tester.pumpAndSettle();
    expect(selected, MarketUtil.exchangeNASDAQ);
    expect(
      tester
          .widget<FilterPill>(
            find.ancestor(of: market, matching: find.byType(FilterPill)),
          )
          .selected,
      isTrue,
    );
    await tester.tap(find.text(MarketUtil.marketLabel(MarketUtil.searchAll)));
    await tester.pumpAndSettle();
    expect(selected, isNull);
    expect(outside, findsNothing);
  });
  for (final language in [L10n.langZh, L10n.langEn, L10n.langZhHant]) {
    testWidgets(
      'horizontal market pills select and reset on a narrow screen in $language',
      (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        L10n.applyLanguage(language);
        String? market;
        String? sort;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => StockListHeader(
                  sortColumn: 'holdings',
                  sortAscending: false,
                  onColumnTap: (column) => sort = column,
                  filterMarket: market,
                  onMarketChanged: (value) => setState(() => market = value),
                  stockCount: 5,
                  heldMarkets: MarketUtil.holdingMarkets.toSet(),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        final filters = find.descendant(
          of: find.byType(StockListHeader),
          matching: find.byType(SingleChildScrollView),
        );
        final heading = tester.getRect(find.byType(PortfolioSectionHeading));
        final headingText = tester.getRect(
          find.text(StockConfig.stockMarketTitle),
        );
        expect(heading.height, closeTo(headingText.height, .01));
        expect(heading.top, 0);
        expect(heading.left, 16);
        expect(headingText.center.dy, closeTo(heading.center.dy, .01));
        expect(
          tester.widget<Text>(find.text(StockConfig.stockMarketTitle)).style,
          TextStyles.sectionTitle,
        );
        final filtersRect = tester.getRect(filters);
        expect(
          filtersRect.top - headingText.bottom,
          AppLayout.portfolioTitleGap,
        );
        for (final label in [
          StockConfig.homeStockHeader,
          StockConfig.homeHoldingHeader,
        ]) {
          final target = find
              .ancestor(
                of: find.text(label),
                matching: find.byType(AppTapSurface),
              )
              .first;
          final bounds = tester.getRect(target);
          expect(bounds.height, greaterThanOrEqualTo(44));
          expect(bounds.top, greaterThanOrEqualTo(filtersRect.bottom));
        }
        expect(filtersRect.width, 288);
        expect(filtersRect.height, greaterThanOrEqualTo(44));
        expect(
          tester.widget<SingleChildScrollView>(filters).scrollDirection,
          Axis.horizontal,
        );
        expect(
          tester.getRect(find.text(StockConfig.stockMarketTitle)).bottom,
          lessThan(filtersRect.top),
        );
        expect(
          tester.getRect(find.text(StockConfig.homeHoldingHeader)).top,
          greaterThan(filtersRect.bottom),
        );
        for (final target in [
          MarketUtil.exchangeNASDAQ,
          MarketUtil.exchangeNYSE,
          MarketUtil.exchangeAMEX,
          MarketUtil.exchangeHK,
          MarketUtil.exchangeSH,
          MarketUtil.exchangeSZ,
          MarketUtil.exchangeBJ,
          MarketUtil.exchangeOTC,
          MarketUtil.exchangeBond,
          MarketUtil.exchangeIndex,
          MarketUtil.exchangeNEEQ,
          MarketUtil.exchangeJPX,
          MarketUtil.exchangeKRX,
          MarketUtil.exchangeLSE,
          MarketUtil.exchangeOTCBB,
          MarketUtil.customMarket,
        ]) {
          final option = find.text(MarketUtil.marketLabel(target));
          await tester.scrollUntilVisible(
            option,
            100,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.pumpAndSettle();
          final pill = tester.widget<FilterPill>(
            find.widgetWithText(FilterPill, MarketUtil.marketLabel(target)),
          );
          expect(pill.color, StockStyle.marketColor(target));
          await tester.tap(option.last);
          await tester.pumpAndSettle();
          expect(market, target);
          expect(
            tester
                .widget<FilterPill>(
                  find.widgetWithText(
                    FilterPill,
                    MarketUtil.marketLabel(target),
                  ),
                )
                .selected,
            isTrue,
          );
        }
        final allOption = find.text(
          MarketUtil.marketLabel(MarketUtil.searchAll),
        );
        await tester.scrollUntilVisible(
          allOption,
          -100,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        await tester.tap(allOption.last);
        await tester.pumpAndSettle();
        expect(market, isNull);
        await tester.tap(find.text(StockConfig.homeHoldingHeader));
        expect(sort, 'holdings');
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final width in [320.0, 393.0, 430.0]) {
    testWidgets('holdings header aligns with card contents at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      L10n.applyLanguage(L10n.langZh);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                StockListHeader(
                  sortColumn: 'holdings',
                  sortAscending: false,
                  onColumnTap: (_) {},
                  filterMarket: null,
                  onMarketChanged: (_) {},
                  stockCount: 1,
                ),
                StockCard(
                  stock: StockModel(
                    symbol: 'GOOG',
                    companyName: '谷歌',
                    currentPrice: 336.91,
                    shares: 2,
                    totalValue: 673.82,
                    profitLossPercent: -3.32,
                    profitLossAmount: -23.17,
                    isPositive: false,
                    secid: '105.GOOG',
                  ),
                  isExpanded: false,
                  onExpandTap: () {},
                  onRecordTap: (_) {},
                  onAdd: () {},
                  onReduce: () {},
                  onDividend: () {},
                  onMoreTap: (_) {},
                ),
              ],
            ),
          ),
        ),
      );
      final headerRight = tester
          .getTopRight(find.text(StockConfig.homeHoldingHeader))
          .dx;
      expect(tester.getTopRight(find.text('2股')).dx, closeTo(headerRight, .1));
      expect(
        tester.getTopRight(find.text('0.00%')).dx,
        closeTo(headerRight, .1),
      );
      expect(find.text(StockConfig.homeProfitHeader), findsNothing);
      expect(find.text('-23.17'), findsNothing);
      expect(find.text('-3.32%'), findsNothing);
      expect(find.text('336.91'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
