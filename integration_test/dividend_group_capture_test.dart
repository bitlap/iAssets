import 'package:assets/widgets/analysis/annual_dividend_card.dart';

import 'dart:convert';
import 'dart:io';

import 'package:assets/main.dart' as app;
import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/demo/demo_portfolio.dart';
import 'package:assets/services/deposit_reminders.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/utils/market_util.dart';
import 'package:assets/widgets/common/demo_scope.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/common/portfolio_panes.dart';
import 'package:assets/widgets/analysis/analysis_tabs.dart';
import 'package:assets/widgets/analysis/income_filters.dart';
import 'package:assets/widgets/dividend/dividend_header.dart';
import 'package:assets/widgets/dividend/dividend_filter_row.dart';
import 'package:assets/widgets/dividend/dividend_receipt_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('年度统计与股息记录的分组卡片预览', (tester) async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      DepositReminders.channel,
      (call) async => call.method == 'authorized' || call.method == 'request'
          ? false
          : null,
    );
    await SettingsService.setSyncSettings(false);
    await SettingsService.setPreferredLanguage('zh');
    await SettingsService.setDefaultCurrency('USD');
    await SettingsService.setThemeMode('light');
    L10n.applyLanguage('zh');
    AppTheme.apply('light');
    final now = DateTime.now();
    final demo = DemoPortfolio(now, seed: 427204892);
    addTearDown(demo.crypto.dispose);
    final snapshot = await demo.loadStockSnapshot();
    final receipts = {
      for (final entry in snapshot.dividends.entries)
        entry.key: [
          ...(entry.value
                  .where(
                    (row) =>
                        row.date.year == now.year && !row.date.isAfter(now),
                  )
                  .toList()
                ..sort((a, b) => b.date.compareTo(a.date)))
              .take(1),
          ...entry.value.where(
            (row) => row.date.year != now.year && !row.date.isAfter(now),
          ),
        ],
    };
    await demo.commitStocks(
      snapshot.stocks,
      snapshot.operations,
      receipts,
      base: snapshot,
      closed: [],
    );
    final target = snapshot.stocks.firstWhere(
      (stock) => stock.marketType == MarketUtil.exchangeHK,
    );
    final directory = await getApplicationDocumentsDirectory();
    await File(
      '${directory.path}/exchange_rates.json',
    ).writeAsString(jsonEncode({'USD': 1, 'HKD': 7.8, 'CNY': 7, 'EUR': .93}));
    Future<void> capture(String name) async {
      final ack = File('${directory.path}/ui-capture-ack-$name');
      if (await ack.exists()) await ack.delete();
      await File('${directory.path}/ui-capture-request.json')
          .writeAsString(jsonEncode({'name': name}));
      for (var i = 0; i < 400 && !await ack.exists(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(await ack.exists(), isTrue);
    }

    await tester.pumpWidget(
      DemoScope(portfolio: demo, child: const app.MyApp()),
    );
    await tester.pumpAndSettle();
    tester
        .widget<FloatingBottomBar>(find.byType(FloatingBottomBar))
        .onSelected(0);
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(AnalysisTab, L10n.t('analysisAnnual')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('annual-year')), findsNothing);
    await capture('annual-filters-collapsed');
    await tester.tap(find.byKey(const ValueKey('annual-filters')));
    await tester.pumpAndSettle();
    final sourceMenu = find.byKey(const ValueKey('annual-source'));
    if (sourceMenu.evaluate().isNotEmpty) {
      tester
          .widget<AppFilterDropdown<IncomeSource>>(sourceMenu)
          .onChanged(IncomeSource.dividend);
    } else {
      await tester.tap(
        find.byKey(const ValueKey('annual-kind-IncomeSource.dividend')),
      );
    }
    await tester.pumpAndSettle();
    Future<void> card(String prefix) async {
      final finder = find.byWidgetPredicate(
        (widget) =>
            (widget is DividendReceiptCard &&
                widget.stock.securityKey == target.securityKey) ||
            (widget is AnnualDividendCard &&
                widget.stock.securityKey == target.securityKey),
      );
      final scrolls = tester
          .stateList<ScrollableState>(
            find.byWidgetPredicate(
              (w) =>
                  w is Scrollable &&
                  axisDirectionToAxis(w.axisDirection) == Axis.vertical,
            ),
          )
          .toList();
      final scroll = scrolls.last;
      scroll.position.jumpTo(0);
      await tester.pumpAndSettle();
      for (var i = 0; i < 40 && finder.evaluate().isEmpty; i++) {
        final p = scroll.position;
        p.jumpTo((p.pixels + 200).clamp(p.minScrollExtent, p.maxScrollExtent));
        await tester.pumpAndSettle();
      }
      expect(finder, findsOneWidget);
      final candidate = tester.widget(finder);
      if (candidate is AnnualDividendCard) {
        expect(
          candidate.contribution.entries
              .map((e) => e.$1.institutionId)
              .toSet()
              .length,
          2,
        );
      } else {
        expect((candidate as DividendReceiptCard).accounts.length, 2);
      }
      revealVertically(tester.element(finder.first));
      await tester.pumpAndSettle();
      await capture('$prefix-collapsed');
      await tester.tap(
        find.descendant(of: finder, matching: find.byType(InkWell)).first,
      );
      await tester.pumpAndSettle();
      revealVertically(tester.element(finder.first));
      await tester.pumpAndSettle();
      await capture('$prefix-expanded');
    }

    await capture('annual-overview');
    final contribution = find.text(L10n.t('incomeDrivers'));
    final annualScroll = tester
        .stateList<ScrollableState>(
          find.byWidgetPredicate(
            (w) =>
                w is Scrollable &&
                axisDirectionToAxis(w.axisDirection) == Axis.vertical,
          ),
        )
        .last;
    for (var i = 0; i < 40 && contribution.evaluate().isEmpty; i++) {
      final p = annualScroll.position;
      p.jumpTo((p.pixels + 200).clamp(p.minScrollExtent, p.maxScrollExtent));
      await tester.pumpAndSettle();
    }
    expect(contribution, findsOneWidget);
    revealVertically(tester.element(contribution));
    await tester.pumpAndSettle();
    await capture('annual-statistics');
    await card('annual-group');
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
    final allSource = find.byKey(const ValueKey('annual-source'));
    if (allSource.evaluate().isNotEmpty) {
      tester
          .widget<AppFilterDropdown<IncomeSource>>(allSource)
          .onChanged(IncomeSource.all);
    } else {
      await tester.tap(
        find.byKey(const ValueKey('annual-kind-IncomeSource.all')),
      );
    }
    await tester.pumpAndSettle();
    await card('annual-all');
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
    await tester.tap(
      find.widgetWithText(AnalysisTab, L10n.t('dividendOverviewTitle')),
    );
    await tester.pumpAndSettle();
    tester
        .widget<DividendHeader>(find.byType(DividendHeader))
        .onFilter(now.year, MarketUtil.exchangeHK, PositionScope.all);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dividend-filters')));
    await tester.pumpAndSettle();
    await capture('records-filters');
    await tester.tap(find.byKey(const ValueKey('dividend-filters')));
    await tester.pumpAndSettle();
    await card('records-group');
  });
}
