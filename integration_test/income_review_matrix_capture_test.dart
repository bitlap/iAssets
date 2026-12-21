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
  testWidgets('股息与定期利息的月度及年度复盘截图', (tester) async {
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
    Future<void> capture(String name, {int? month}) async {
      final ack = File('${directory.path}/ui-capture-ack-$name');
      if (await ack.exists()) await ack.delete();
      await File('${directory.path}/ui-capture-request.json').writeAsString(
        jsonEncode({
          'name': name,
          'year': now.year,
          'month': month,
          'seed': 427204892,
        }),
      );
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
    final width = MediaQuery.sizeOf(
      tester.element(find.byType(MonthlyAmountChart)),
    ).width;
    final paidTerms = (await demo.loadDepositTerms())
        .where((t) => t.paid && !t.date.isAfter(now))
        .toList();
    final previousMonths = paidTerms
        .where((t) => t.date.year == now.year - 1)
        .map((t) => t.date.month)
        .toSet();
    final months =
        paidTerms
            .where(
              (t) =>
                  t.date.year == now.year &&
                  previousMonths.contains(t.date.month),
            )
            .map((t) => t.date.month)
            .toSet()
            .toList()
          ..sort();
    expect(
      months,
      isNotEmpty,
      reason:
          'Use a real demo month with current and prior-year interest receipts',
    );
    final month = months.last;
    List<ScrollableState> views() => tester
        .stateList<ScrollableState>(
          find.descendant(
            of: find.byType(PortfolioPanes).last,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Scrollable &&
                  axisDirectionToAxis(w.axisDirection) == Axis.vertical,
            ),
          ),
        )
        .toList();
    Future<void> top() async {
      for (final view in views()) {
        view.position.jumpTo(0);
      }
      await tester.pumpAndSettle();
    }

    Future<void> focus(Finder target) async {
      final view = views().first;
      for (var i = 0; i < 60 && target.evaluate().isEmpty; i++) {
        final pos = view.position;
        pos.jumpTo(
          (pos.pixels + 180).clamp(pos.minScrollExtent, pos.maxScrollExtent),
        );
        await tester.pumpAndSettle();
      }
      expect(target, findsOneWidget);
      revealVertically(tester.element(target));
      await tester.pumpAndSettle();
    }

    for (final source in [IncomeSource.dividend, IncomeSource.interest]) {
      final kind = source == IncomeSource.dividend ? 'dividend' : 'interest';
      await top();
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
      await capture('annual-$kind-overview');
      final heading = find.text('${L10n.t('incomeYoY')} · ${now.year}年');
      await focus(heading);
      if (width >= 840) {
        expect(tester.getCenter(heading).dx, lessThan(width / 2));
      }
      await capture('annual-$kind-review');
      await top();
      tester
          .widget<MonthlyAmountChart>(find.byType(MonthlyAmountChart))
          .onSelected!(month - 1);
      await tester.pumpAndSettle();
      final review = find.byType(MonthlyIncomeReviewCard);
      if (width < 840) await focus(review);
      expect(review, findsOneWidget);
      expect(
        tester.widget<MonthlyIncomeReviewCard>(review).review.month,
        month,
      );
      if (width >= 840) {
        expect(tester.getCenter(review).dx, lessThan(width / 2));
      }
      expect(find.text('${L10n.t('incomeYoY')} · $month月'), findsNothing);
      await capture('monthly-$kind-review', month: month);
      tester.widget<MonthlyIncomeReviewCard>(review).onClose!();
      await tester.pumpAndSettle();
    }
  });
}
