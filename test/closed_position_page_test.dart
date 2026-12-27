import 'support/material_finders.dart';

import 'package:assets/widgets/stock/stock_card_identity.dart';
import 'package:assets/services/serde/closed_position.dart';
import 'package:assets/widgets/stock/trading_account.dart';
import 'package:assets/widgets/analysis/analysis_tabs.dart';
import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/utils/market_util.dart';
import 'package:assets/widgets/analysis/analysis_page.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/dividend/dividend_header.dart';
import 'package:assets/widgets/dividend/global_dividend_page.dart';
import 'package:assets/widgets/stock/closed_positions_page.dart';
import 'package:assets/widgets/stock/trade_entry_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'closed_position_test.dart' show cycle;
import 'support/core_fixtures.dart';

Widget host(Widget body, Brightness theme) => MaterialApp(
  theme: AppTheme.data(theme),
  locale: L10n.currentLocale,
  supportedLocales: L10n.supportedLocales,
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: Scaffold(body: body),
);

Future<void> selectDividends(WidgetTester tester) async {
  expect(find.byType(AppFilterDropdown<PositionScope>), findsNothing);
  expect(find.byKey(const ValueKey('annual-source')), findsNothing);
  await tester.tap(find.byKey(const ValueKey('annual-filters')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('annual-source')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(L10n.t('incomeDividends')).last);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final directory = await initializeTestStorage();
    addTearDown(() => directory.delete(recursive: true));
  });
  testWidgets('平仓列表继承交易账户，历史机构、未指定和详情可独立查看', (t) async {
    L10n.applyLanguage('zh');
    final items = [
      for (final id in ['IBKR', 'FUTU', null])
        () {
          final p = cycle();
          return ClosedPosition(
            stock: p.stock.openIn(id),
            operations: p.operations,
            dividends: p.dividends,
          );
        }(),
    ];
    await t.pumpWidget(
      host(
        ClosedPositionsPage(
          positions: () => items,
          initialAccount: 'IBKR',
          holdings: () => [stock().openIn('IBKR')],
          held: (_) => false,
          canEdit: (_) => true,
          canOpen: (_) => true,
          onChange: (_, _) async => fail('unexpected change'),
          onOpen: (_, _, _) async => fail('unexpected reopen'),
        ),
        Brightness.light,
      ),
    );
    await t.pumpAndSettle();
    final filter = find.byType(TradingAccountFilter);
    expect(t.widget<TradingAccountFilter>(filter).value, 'IBKR');
    expect(find.text('TEST company'), findsOneWidget);
    await t.tap(filter);
    await t.pumpAndSettle();
    await t.tap(find.text(accountName('FUTU')).last);
    await t.pumpAndSettle();
    expect(t.widget<TradingAccountFilter>(filter).value, 'FUTU');
    expect(find.byType(StockCardBadges), findsOneWidget);
    expect(find.byType(StockCardIdentity), findsOneWidget);
    expect(find.text('TEST'), findsOneWidget);
    expect(find.text('USD'), findsOneWidget);
    final nameBounds = t.getRect(find.text('TEST company'));
    expect(t.getRect(find.text('TEST')).top, greaterThan(nameBounds.bottom));
    expect(
      t.widget<Text>(find.text('TEST company')).style!.fontSize,
      TextStyles.smallBold.fontSize,
    );
    expect(
      t.widget<Text>(find.text('TEST company')).style!.fontWeight,
      FontWeight.bold,
    );
    expect(
      t.widget<Text>(find.text('TEST')).style!.color,
      AppColors.textSecondary,
    );
    final netLabel = t.getRect(find.text(L10n.t('closedNet')));
    final profitLabel = t.getRect(find.text(L10n.t('closedProfit')));
    expect(netLabel.left, profitLabel.left);
    expect(netLabel.bottom, lessThan(profitLabel.top));
    final identityBounds = t.getRect(find.byType(StockCardIdentity));
    final amountBounds = t.getRect(
      find.byKey(const ValueKey('closed-card-amounts')),
    );
    expect(amountBounds.left, greaterThan(identityBounds.right));
    expect(amountBounds.top, lessThan(identityBounds.bottom));
    expect(amountBounds.bottom, greaterThan(identityBounds.top));
    expect(amountBounds.center.dy, closeTo(identityBounds.center.dy, .01));
    final cardBounds = t.getRect(
      find
          .ancestor(
            of: find.byType(StockCardIdentity),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(
      t.getCenter(find.byIcon(Icons.chevron_right)).dy,
      closeTo(cardBounds.center.dy, .01),
    );
    final amountTexts = find.descendant(
      of: find.byKey(const ValueKey('closed-card-amounts')),
      matching: find.byWidgetPredicate(
        (widget) => widget is Text && widget.textAlign == TextAlign.end,
      ),
    );
    expect(amountTexts, findsNWidgets(2));
    expect(
      t.getRect(amountTexts.last).top - t.getRect(amountTexts.first).bottom,
      closeTo(AppLayout.listItemGap, .01),
    );
    expect(
      t.getRect(amountTexts.first).right,
      t.getRect(amountTexts.last).right,
    );
    expect(
      t.widget<Text>(amountTexts.first).style!.fontSize,
      t.widget<Text>(amountTexts.last).style!.fontSize,
    );
    await t.tap(find.text('TEST company'));
    await t.pumpAndSettle();
    expect(find.text(L10n.t('tradingAccount')), findsOneWidget);
    expect(find.text(accountName('FUTU')), findsOneWidget);
    Navigator.of(t.element(find.text(L10n.t('closedDetails')))).pop();
    await t.pumpAndSettle();
    for (final id in ['', null]) {
      t.widget<TradingAccountFilter>(filter).onChanged(id);
      await t.pumpAndSettle();
      expect(find.text('TEST company'), findsNWidgets(id == null ? 3 : 1));
    }
    await t.enterText(find.byType(TextField), accountName('IBKR'));
    await t.pumpAndSettle();
    expect(find.text('TEST company'), findsOneWidget);
  });
  for (final theme in Brightness.values) {
    testWidgets('$theme 平仓历史为空仍可搜索和切换筛选', (tester) async {
      L10n.applyLanguage('zh');
      AppColors.applyBrightness(theme);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 660);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      await tester.pumpWidget(
        host(
          ClosedPositionsPage(
            positions: () => [],
            held: (_) => false,
            canEdit: (_) => true,
            canOpen: (_) => true,
            onChange: (_, _) async => fail('unexpected change'),
            onOpen: (_, _, _) async => fail('unexpected reopen'),
          ),
          theme,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('closedEmpty')), findsOneWidget);
      expect(find.byIcon(Icons.archive_outlined), findsOneWidget);
      final market = find.byType(AppFilterDropdown<String>);
      expect(
        tester
            .widget<AppFilterDropdown<String>>(market)
            .items
            .map((i) => i.value),
        [null],
      );
      await tester.tap(market);
      await tester.pumpAndSettle();
      await tester.tap(find.text(L10n.t('dividendAllMarkets')).last);
      await tester.pumpAndSettle();
      final time = find.byType(AppFilterDropdown<int>);
      final range = tester.widget<AppFilterDropdown<int>>(time);
      expect(range.items.map((item) => item.value), [0, 30]);
      expect(range.value, 0);
      await tester.tap(time);
      await tester.pumpAndSettle();
      await tester.tap(find.text(L10n.t('activityLast30')).last);
      await tester.pumpAndSettle();
      expect(tester.widget<AppFilterDropdown<int>>(time).value, 30);
      await tester.enterText(find.byType(TextField), 'test');
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('closedEmpty')), findsOneWidget);
      expect(market, findsOneWidget);
      expect(time, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    testWidgets('$theme 平仓记录窄屏大字、搜索、隐私、补录、删除仅影响本次持仓', (tester) async {
      L10n.applyLanguage(theme == Brightness.dark ? 'zh' : 'en');
      AppColors.applyBrightness(theme);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 660);
      tester.platformDispatcher.textScaleFactorTestValue = 1.65;
      final hidden = PrivacyService.instance.hideAmounts;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        hidden.value = false;
      });
      final items = [cycle(), cycle()];
      final other = items.last;
      await tester.pumpWidget(
        host(
          ClosedPositionsPage(
            positions: () => items,
            held: (_) => false,
            canEdit: (_) => true,
            canOpen: (_) => true,
            onChange: (p, rows) async {
              if (rows == null) {
                items.remove(p);
                return null;
              }
              return items[items.indexOf(p)] = p.withDividends(rows);
            },
            onOpen: (_, s, r) async => fail('unexpected reopen'),
          ),
          theme,
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'unmatched');
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('searchNotFound')), findsOneWidget);
      expect(find.byIcon(Icons.search_off_outlined), findsOneWidget);
      expect(find.byType(AppFilterDropdown<String>), findsOneWidget);
      expect(find.byType(AppFilterDropdown<int>), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'tEst');
      await tester.pumpAndSettle();
      final timestamp = theme == Brightness.dark
          ? '2026/3/3 14:05:37'
          : '3/3/2026 2:05:37\u202fPM';
      final closedAt = find.text(timestamp);
      expect(closedAt, findsNothing);
      final arrow = find.byIcon(Icons.chevron_right).first;
      await tester.ensureVisible(arrow);
      await tester.tap(arrow);
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('closedDetails')), findsOneWidget);
      expect(closedAt, findsOneWidget);
      expect(find.textContaining('76.00'), findsWidgets);
      hidden.value = true;
      await tester.pump();
      expect(find.textContaining('76.00'), findsNothing);
      hidden.value = false;
      final add = find.byKey(const ValueKey('closed-add-dividend'));
      await tester.scrollUntilVisible(
        add,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      expect(findTooltip(L10n.t('dividendAddTitle')), findsOneWidget);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('dividendAddTitle')), findsOneWidget);
      expect(find.text(L10n.t('dividendConfirm')), findsOneWidget);
      final fields = find.descendant(
        of: find.byType(TradeEntrySheet),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), '1.00');
      await tester.enterText(fields.at(1), '5');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('trade-submit')));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('dividendSuccess')), findsOneWidget);
      expect(items.first.dividends, hasLength(2));
      expect(items.last.dividends, hasLength(1));
      await tester.tap(find.byIcon(Icons.more_horiz));
      await tester.pumpAndSettle();
      expect(find.text('TEST · $timestamp'), findsOneWidget);
      await tester.tap(find.text(AppConfig.btnDelete));
      await tester.pumpAndSettle();
      for (final part in L10n.t('closedDelete').split('\n')) {
        expect(find.text(part), findsOneWidget);
      }
      await tester.ensureVisible(find.text(AppConfig.btnDelete).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppConfig.btnDelete).last);
      await tester.pumpAndSettle();
      expect(items.single, other);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
      await drainTestStorage(tester);
    });
  }
  testWidgets('平仓详情的跨币种股息按原币分别显示前缀，隐藏金额时同步隐藏', (tester) async {
    final hidden = PrivacyService.instance.hideAmounts;
    final previous = hidden.value;
    addTearDown(() => hidden.value = previous);
    hidden.value = false;
    final p = cycle().withDividends([
      dividend(amount: 200),
      dividend(amount: 150, currency: 'HKD'),
    ]);
    await tester.pumpWidget(
      host(
        ClosedPositionsPage(
          positions: () => [p],
          held: (_) => false,
          canEdit: (_) => true,
          canOpen: (_) => true,
          onChange: (_, _) async => null,
          onOpen: (_, _, _) async {},
        ),
        Brightness.light,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('TEST company').first);
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('closedNet')), findsOneWidget);
    final totals = find.textContaining(r'HK$1,350.00');
    expect(totals, findsOneWidget);
    expect(find.textContaining(r'$1,800.00'), findsOneWidget);
    hidden.value = true;
    await tester.pump();
    expect(totals, findsNothing);
    expect(find.textContaining(r'$1,800.00'), findsNothing);
  });

  testWidgets('市场筛选同步更新股息列表、到账金额和持仓股息率', (tester) async {
    final today = DateUtils.dateOnly(DateTime.now());
    await tester.pumpWidget(
      host(
        GlobalDividendPage(
          stocks: [
            stock(symbol: 'AAA'),
            stock(symbol: 'BBB').copyWith(marketType: 'NYSE'),
          ],
          closed: [cycle(receipt: dividend(date: today))],
          operationRecords: {
            'AAA': [trade()],
            'BBB': [trade()],
          },
          dividendRecords: {
            'AAA': [dividend(date: today)],
            'BBB': [dividend(date: today, amount: 2)],
          },
          selectedCurrency: 'USD',
        ),
        Brightness.light,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('dividend-filters')));
    await tester.pumpAndSettle();
    final header = find.byType(DividendHeader);
    expect(
      tester.widget<DividendHeader>(header).overview.totalAfterTaxDividends,
      36,
    );
    tester
        .widget<AppFilterDropdown<String>>(
          find.byType(AppFilterDropdown<String>),
        )
        .onChanged('NYSE');
    await tester.pumpAndSettle();
    final overview = tester.widget<DividendHeader>(header).overview;
    expect(overview.items.single.symbol, 'BBB');
    expect(overview.totalAfterTaxDividends, 18);
    expect(overview.trailingAfterTaxDividends, 18);
    expect(overview.costDividendYield, 18);
    expect(overview.marketDividendYield, 15);
    expect(find.text('BBB company'), findsWidgets);
    expect(find.text('AAA company'), findsNothing);
  });

  testWidgets('空账户可调整筛选，有股息后筛到空结果也可切回持仓', (tester) async {
    L10n.applyLanguage('zh');
    final today = DateUtils.dateOnly(DateTime.now());
    Future<void> showPortfolio({required bool held}) async {
      await tester.pumpWidget(
        host(
          AnalysisPage(
            stocks: [if (held) stock()],
            operations: const {},
            dividends: {
              if (held) 'TEST': [dividend(date: today)],
            },
            currency: 'USD',
            active: false,
            onCurrencyChanged: (_) {},
            onRegister: (_, _) {},
          ),
          Brightness.light,
        ),
      );
      await tester.pumpAndSettle();
    }

    final menu = find.byType(AppFilterDropdown<PositionScope>);
    for (final key in ['analysisAnnual', 'dividendOverviewTitle']) {
      await showPortfolio(held: false);
      final tab = find.widgetWithText(AnalysisTab, L10n.t(key));
      await tester.ensureVisible(tab);
      await tester.pumpAndSettle();
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
      final filters = find.byKey(
        ValueKey(
          key == 'analysisAnnual' ? 'annual-filters' : 'dividend-filters',
        ),
      );
      expect(filters, findsOneWidget);
      await tester.tap(filters);
      await tester.pumpAndSettle();
      expect(
        find.byKey(
          ValueKey(key == 'analysisAnnual' ? 'annual-year' : 'dividend-year'),
        ),
        findsOneWidget,
      );
      await tester.tap(filters);
      await tester.pumpAndSettle();
      await showPortfolio(held: true);
      if (key == 'analysisAnnual') {
        await selectDividends(tester);
      } else {
        await tester.tap(find.byKey(const ValueKey('dividend-filters')));
        await tester.pumpAndSettle();
      }
      expect(menu, findsOneWidget);
      final receipt = key == 'analysisAnnual'
          ? find.text(r'$9.00')
          : find.text('TEST company');
      expect(receipt, findsWidgets);
      for (final scope in [
        PositionScope.closed,
        PositionScope.held,
        PositionScope.all,
      ]) {
        await tester.tap(menu);
        await tester.pumpAndSettle();
        await tester.tap(find.text(scope.label).last);
        await tester.pumpAndSettle();
        // 父页面刷新时也不应把选择重置成「全部」。
        await showPortfolio(held: true);
        expect(
          tester.widget<AppFilterDropdown<PositionScope>>(menu).value,
          scope,
        );
        expect(
          receipt,
          scope == PositionScope.closed ? findsNothing : findsWidgets,
        );
      }
    }
    await tester.pumpWidget(const SizedBox());
    await drainTestStorage(tester);
  });
  testWidgets('全部平仓后日历、年度统计和股息记录仍显示到账，持仓分析保持空白', (tester) async {
    L10n.applyLanguage('zh');
    final today = DateUtils.dateOnly(DateTime.now());
    await tester.pumpWidget(
      host(
        AnalysisPage(
          stocks: const [],
          operations: const {},
          dividends: const {},
          currency: 'USD',
          active: false,
          closed: [cycle(receipt: dividend(date: today))],
          onCurrencyChanged: (_) {},
          onRegister: (_, r) {},
        ),
        Brightness.light,
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tab(String key) async {
      final target = find.widgetWithText(AnalysisTab, L10n.t(key));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    expect(find.text(r'$9.00'), findsWidgets);
    await tab('analysisHoldings');
    expect(find.text(L10n.t('homeEmptyTitle')), findsOneWidget);
    await tab('analysisAnnual');
    await selectDividends(tester);
    expect(find.text(r'$9.00'), findsWidgets);
    final menu = find.byType(AppFilterDropdown<PositionScope>);
    tester
        .widget<AppFilterDropdown<PositionScope>>(menu)
        .onChanged(PositionScope.held);
    await tester.pumpAndSettle();
    expect(find.text(r'$9.00'), findsNothing);
    tester
        .widget<AppFilterDropdown<PositionScope>>(menu)
        .onChanged(PositionScope.closed);
    await tester.pumpAndSettle();
    expect(find.text(r'$9.00'), findsWidgets);
    final annualSize = tester.getSize(menu);

    final source = find.byKey(const ValueKey('annual-source'));
    expect(tester.getSize(source), annualSize);
    expect(
      tester.getSize(find.byType(AppFilterDropdown<int>)).width,
      closeTo(annualSize.width, .01),
    );
    expect(
      tester.getTopLeft(menu).dx - tester.getTopRight(source).dx,
      closeTo(AppLayout.sectionGap, .01),
    );
    await tab('dividendOverviewTitle');
    expect(menu, findsNothing);
    await tester.tap(find.byKey(const ValueKey('dividend-filters')));
    await tester.pumpAndSettle();
    final market = find.byType(AppFilterDropdown<String>);
    expect(tester.getSize(menu).height, annualSize.height);

    expect(tester.getSize(market), tester.getSize(menu));
    expect(tester.getTopLeft(market).dy, tester.getTopLeft(menu).dy);
    expect(
      tester.getTopLeft(menu).dx - tester.getTopRight(market).dx,
      AppLayout.sectionGap,
    );
    Future<void> choose(Finder field, String label) async {
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(label).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    expect(find.text('TEST company'), findsWidgets);
    await choose(menu, L10n.t('heldScope'));
    expect(find.text('TEST company'), findsNothing);
    await choose(menu, L10n.t('closedScope'));
    expect(find.byType(FilterPill), findsNothing);
    expect(find.byKey(const ValueKey('dividend-holdings')), findsNothing);
    expect(find.text('100.00%'), findsNothing);
    expect(find.text('TEST company'), findsWidgets);
    await choose(market, MarketUtil.marketLabel('NYSE'));
    expect(find.text(r'$9.00'), findsNothing);
    expect(find.text('TEST company'), findsNothing);
    expect(
      tester.widget<AppFilterDropdown<PositionScope>>(menu).value,
      PositionScope.closed,
    );
    await choose(market, StockConfig.dividendAllMarkets);
    expect(find.text(r'$9.00'), findsWidgets);
    expect(find.text('TEST company'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    await drainTestStorage(tester);
  });
}
