import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/analysis/income_filters.dart';
import 'package:assets/widgets/common/portfolio_panes.dart';
import 'package:assets/widgets/analysis/monthly_income_review_card.dart';
import 'package:assets/widgets/common/monthly_amount_chart.dart';

import 'dart:convert';
import 'dart:io';

import 'package:assets/main.dart' as app;
import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/demo/demo_portfolio.dart';
import 'package:assets/services/deposit_reminders.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/widgets/common/demo_scope.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:assets/widgets/analysis/analysis_tabs.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('年度统计月度复盘的手机和平板预览', (tester) async {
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
              .take(4),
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
    final chartFinder = find.byType(MonthlyAmountChart);
    final width = MediaQuery.sizeOf(tester.element(chartFinder)).width;
    final chartTop = tester.getTopLeft(chartFinder).dy;
    await capture('annual-before-review');
    final selectMonth = tester
        .widget<MonthlyAmountChart>(find.byType(MonthlyAmountChart))
        .onSelected!;
    await tester.tap(find.byKey(const ValueKey('monthly-review-toggle')));
    await tester.pumpAndSettle();
    final reviewFinder = find.byType(MonthlyIncomeReviewCard);
    expect(reviewFinder, findsOneWidget);
    if (width >= 840) {
      expect(tester.getTopLeft(chartFinder).dy, chartTop);
      expect(tester.getCenter(reviewFinder).dx, lessThan(width / 2));
      expect(
        tester.widget<PortfolioPanes>(find.byType(PortfolioPanes).last).details,
        isNotNull,
      );
    }
    await capture('monthly-review');
    selectMonth(DateTime.now().month - 1);
    await tester.pumpAndSettle();
    await capture('monthly-current-review');
    tester
        .widget<MonthlyIncomeReviewCard>(find.byType(MonthlyIncomeReviewCard))
        .onClose!();
    await tester.pumpAndSettle();
    expect(find.byType(MonthlyIncomeReviewCard), findsNothing);
    await capture('annual-after-review');
    for (final source in [IncomeSource.dividend, IncomeSource.interest]) {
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
      await tester.tap(find.byKey(const ValueKey('annual-filters')));
      await tester.pumpAndSettle();
      final menu = find.byKey(const ValueKey('annual-source'));
      if (menu.evaluate().isNotEmpty) {
        tester.widget<AppFilterDropdown<IncomeSource>>(menu).onChanged(source);
      } else {
        await tester.tap(find.byKey(ValueKey('annual-kind-$source')));
      }
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('annual-filters')));
      await tester.pumpAndSettle();
      if (width < 840) {
        final heading = find.text(L10n.t('incomeDetails'));
        final view = tester
            .stateList<ScrollableState>(
              find.byWidgetPredicate(
                (w) =>
                    w is Scrollable &&
                    axisDirectionToAxis(w.axisDirection) == Axis.vertical,
              ),
            )
            .last;
        for (var i = 0; i < 60 && heading.evaluate().isEmpty; i++) {
          final position = view.position;
          position.jumpTo(
            (position.pixels + 180).clamp(
              position.minScrollExtent,
              position.maxScrollExtent,
            ),
          );
          await tester.pumpAndSettle();
        }
        expect(heading, findsOneWidget);
        revealVertically(tester.element(heading));
        await tester.pumpAndSettle();
      }
      expect(find.text(L10n.t('incomeDetails')), findsOneWidget);
      if (width >= 840 && source == IncomeSource.interest) {
        final changes = find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key as ValueKey<String>).value.startsWith(
                'income-interest-change-',
              ),
        );
        expect(changes, findsWidgets);
        expect(tester.getCenter(changes.first).dx, lessThan(width / 2));
      }
      await capture(
        source == IncomeSource.dividend
            ? 'annual-dividend-receipts'
            : 'annual-interest-receipts',
      );
    }
  });
}
