import 'dart:async';

import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_filter_tabs.dart';
import 'package:assets/widgets/common/app_sliding_tab_track.dart';

import 'package:assets/widgets/common/data_load_status.dart';

import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:assets/widgets/common/sliver_empty_state.dart';

import 'package:assets/services/asset_history.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/analysis/analysis_page.dart';
import 'package:assets/widgets/pro/pro_page.dart';
import 'package:assets/widgets/common/empty_state_widget.dart';
import 'package:assets/widgets/common/portfolio_panes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';
import 'support/pro_fixtures.dart';

PortfolioDay emptySnapshot() => PortfolioDay.capture(
  assets: const [],
  categories: const [],
  stocks: const [],
  cryptoUsd: 0,
  now: DateTime.now(),
  rates: const {'USD': 1},
)!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('预测二级筛选和期限使用可读蓝字及递减的背景强调', () {
    final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
    addTearDown(() => AppColors.applyBrightness(previous));
    for (final brightness in Brightness.values) {
      AppColors.applyBrightness(brightness);
      expect(
        AppColors.periodSelectedTint.a,
        lessThan(AppColors.filterSelectedTint.a),
      );
      final label = AppColors.filterSelectedText.computeLuminance();
      for (final background in [
        AppSlidingTabTrack.secondarySelectionDecoration.color!,
        Color.alphaBlend(AppColors.periodSelectedTint, AppColors.surface),
      ]) {
        final luminance = background.computeLuminance();
        final contrast = (label + .05) / (luminance + .05);
        expect(
          contrast < 1 ? 1 / contrast : contrast,
          greaterThanOrEqualTo(4.5),
        );
      }
    }
  });

  for (final width in [390.0, 1024.0]) {
    testWidgets(
      'Overview points and compare survive a pending refresh at $width',
      (tester) async {
        final dir = (await tester.runAsync(initializeTestStorage))!;
        addTearDown(() => dir.deleteSync(recursive: true));
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 870);
        addTearDown(tester.view.reset);
        await setTestPro();
        addTearDown(() => setTestPro(enabled: false));
        L10n.applyLanguage('zh');
        final today = DateTime.now();
        PortfolioDay sample(int offset, [String currency = 'USD']) =>
            PortfolioDay.fromJson({
              'day': DateTime(
                today.year,
                today.month,
                today.day - offset,
              ).toIso8601String().substring(0, 10),
              'totals': {currency: 1000 - offset},
            });
        final sixMonths = [for (int i = 0; i <= 180; i++) sample(i)];
        final pending = Completer<List<PortfolioDay>>();
        Future<List<PortfolioDay>> Function() load = () async => [
          if (width > 800) emptySnapshot() else sample(0),
          if (width > 800) emptySnapshot() else sample(0),
          sample(180),
          sample(2, 'CNY'),
        ];
        final manual = Completer<bool>();
        var refreshes = 0;
        Widget host(int revision, {bool sampling = false}) => MaterialApp(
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
              stockRecordsReady: true,
              dashboard: (
                load: () async => const (<Never>[], <Never>[]),
                stockValue: 0,
                cryptoUsd: 0,
                includeCrypto: false,
                status: ValuationStatus.ready,
                loading: false,
                sampling: sampling,
                demo: false,
                historyRevision: revision,
                loadHistory: load,
                refresh: () {
                  refreshes++;
                  return manual.future;
                },
              ),
            ),
          ),
        );
        await tester.pumpWidget(host(0));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('assetForecast')));
        await tester.pumpAndSettle();
        expect(find.textContaining('2 个点，首尾相隔 180 天'), findsOneWidget);
        expect(find.textContaining('另有 1 天'), findsOneWidget);
        // Background sampling and local recomputation must not animate the
        // refresh button or start a second network refresh.
        final button = find.byKey(const ValueKey('forecastRefresh'));
        final icon = find.descendant(
          of: button,
          matching: find.byIcon(Icons.refresh),
        );
        final previous = load;
        final background = Completer<List<PortfolioDay>>();
        load = () => background.future;
        await tester.pumpWidget(host(0, sampling: true));
        expect(icon, findsOneWidget);
        await tester.pumpWidget(host(0));
        await tester.pump(const Duration(milliseconds: 200));
        expect(icon, findsOneWidget);
        expect(refreshes, 0);
        background.complete(await previous());
        load = previous;
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pump();
        expect(icon, findsOneWidget);
        final spinner = find.byType(CircularProgressIndicator);
        expect(spinner, findsOneWidget);
        expect(
          tester.getCenter(spinner),
          tester.getCenter(
            find.ancestor(of: button, matching: find.byType(PageLoadOverlay)),
          ),
        );
        await tester.tap(button);
        expect(refreshes, 1);
        manual.complete(true);
        await tester.pumpAndSettle();
        expect(icon, findsOneWidget);
        expect(refreshes, 1);
        load = () async => sixMonths;
        await tester.pumpWidget(host(1));
        final compare = find.text(L10n.t('forecastCompare'));
        await drainTestStorage(tester, waitForSpinner: true);
        await tester.pumpAndSettle();
        expect(find.text(L10n.t('forecastUnavailable')), findsNothing);
        expect(find.text(L10n.t('forecastCashMissing')), findsOneWidget);
        final modes = find.byWidgetPredicate(
          (w) => w is AppFilterTabs<int> && w.prefix == 'forecast-mode',
        );
        final dividers = find.descendant(
          of: modes,
          matching: find.byType(AppSlidingTabDividers),
        );
        expect(tester.widget<AppSlidingTabDividers>(dividers).count, 3);
        expect(
          find.descendant(
            of: modes,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is DecoratedBox &&
                  w.decoration ==
                      AppSlidingTabTrack.secondarySelectionDecoration,
            ),
          ),
          findsOneWidget,
        );
        final selected = find.descendant(
          of: modes,
          matching: find.text(L10n.t('forecastMode')),
        );
        expect(
          tester.widget<Text>(selected).style?.color,
          AppColors.filterSelectedText,
        );
        await tester.tap(compare);
        await tester.pumpAndSettle();
        expect(find.text('3 / 5'), findsOneWidget);
        for (final model in [
          'Smart',
          'Stable',
          'Recent',
          'Cash',
          'Simulation',
          'Linear',
          'Damped',
          'Reversion',
          'Compound',
          'Seasonal',
        ]) {
          expect(find.text(L10n.t('forecast${model}Use')), findsOneWidget);
        }
        final help = find.byKey(const ValueKey('forecastModelHelp'));
        Future<void> revealInPane(Finder target) async {
          final element = tester.element(target);
          final pager = tester
              .widget<PageView>(find.byKey(const ValueKey('analysis-pages')))
              .controller!;
          expect(pager.page, 1);
          await Scrollable.of(
            element,
            axis: Axis.vertical,
          ).position.ensureVisible(element.findRenderObject()!, alignment: .5);
          expect(pager.page, 1);
        }

        await revealInPane(help);
        await tester.pumpAndSettle();
        await tester.tap(help);
        await tester.pumpAndSettle();
        expect(find.text(L10n.t('forecastUnmet')), findsNWidgets(5));
        expect(find.text(L10n.t('forecastMet')), findsNWidgets(9));
        expect(find.text(L10n.t('forecastCashMin')), findsOneWidget);
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
        Future<void> choose(String key) async {
          final row = find.text(L10n.t('forecast${key}Use'));
          await revealInPane(row);
          await tester.pumpAndSettle();
          await tester.tap(row);
          await tester.pumpAndSettle();
        }

        await choose('Compound');
        expect(find.text('3 / 5'), findsOneWidget);
        await choose('Linear');
        await choose('Damped');
        expect(find.text('5 / 5'), findsOneWidget);
        await choose('Reversion');
        expect(find.text('5 / 5'), findsOneWidget);
        await choose('Damped');
        await choose('Linear');
        load = () => pending.future;
        await tester.pumpWidget(host(2, sampling: true));
        expect(find.text('3 / 5'), findsOneWidget);
        await tester.pumpWidget(host(2));
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('3 / 5'), findsOneWidget);
        pending.completeError(Exception('read failed'));
        await tester.pumpAndSettle();
        expect(find.text('3 / 5'), findsOneWidget);
        expect(find.text(L10n.t('analysisUnavailable')), findsOneWidget);
        final stale = Completer<List<PortfolioDay>>();
        load = () => stale.future;
        await tester.pumpWidget(host(3));
        load = () async => sixMonths;
        await tester.pumpWidget(host(4));
        await drainTestStorage(tester, waitForSpinner: true);
        stale.complete([]);
        await tester.pumpAndSettle();
        expect(find.text(L10n.t('analysisUnavailable')), findsNothing);
        expect(find.text('3 / 5'), findsOneWidget);
        expect(find.text(L10n.t('forecastUnavailable')), findsNothing);
        await tester.pumpWidget(const SizedBox());
      },
    );
    testWidgets('Pro 权益变更与六个分析页空状态居中 $width', (tester) async {
      final dir = (await tester.runAsync(initializeTestStorage))!;
      addTearDown(() => dir.deleteSync(recursive: true));
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 870);
      addTearDown(tester.view.reset);
      int additions = 0;
      await setTestPro(enabled: false);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnalysisPage(
              active: true,
              onAddStock: () => additions++,
              currency: 'USD',
              currencyInHeader: true,
              onCurrencyChanged: (_) {},
              onRegister: (_, _) {},
              stocks: const [],
              operations: const {},
              dividends: const {},
              loadTerms: () async => [],
              stockRecordsReady: true,
              dashboard: (
                load: () async => const (<Never>[], <Never>[]),
                stockValue: 0,
                cryptoUsd: 0,
                includeCrypto: false,
                status: ValuationStatus.ready,
                loading: false,
                sampling: false,
                demo: false,
                historyRevision: 0,
                loadHistory: () async => [if (width > 800) emptySnapshot()],
                refresh: () async => true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('assetForecast')));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('forecastMin')), findsNothing);
      final gate = find.text(L10n.t('proView'));
      expect(gate, findsOneWidget);
      expect(
        find.widgetWithIcon(ProBenefitsButton, Icons.auto_awesome),
        findsOneWidget,
      );
      expect(find.byType(EmptyAddAction).hitTestable(), findsNothing);
      await tester.tap(gate);
      await tester.pumpAndSettle();
      expect(find.byType(ProPage), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(gate, findsOneWidget);
      await setTestPro();
      await tester.pumpAndSettle();
      expect(gate, findsNothing);
      expect(find.text(L10n.t('forecastMin')), findsNothing);
      for (final key in [
        'assetForecast',
        'analysisCalendar',
        'analysisHoldings',
        'analysisAnnual',
        'dividendOverviewTitle',
        'cryptoOverview',
      ]) {
        final tab = find.byKey(ValueKey(key));
        await tester.ensureVisible(tab);
        await tester.pumpAndSettle();
        await tester.tap(tab);
        await tester.pumpAndSettle();
        final empty = find.byType(EmptyStateWidget).hitTestable();
        expect(empty, findsOneWidget, reason: key);
        final row = find.descendant(of: empty, matching: find.byType(Row));
        final viewport = tester.getRect(
          find
              .ancestor(of: empty, matching: find.byType(CustomScrollView))
              .first,
        );
        final sliver = find.ancestor(
          of: empty,
          matching: find.byType(SliverEmptyState),
        );
        final top =
            viewport.top +
            tester
                .renderObject<RenderSliver>(sliver)
                .constraints
                .precedingScrollExtent;
        final bottom =
            viewport.bottom -
            tester.widget<SliverEmptyState>(sliver).bottomInset;
        expect(tester.getCenter(row).dx, closeTo(width / 2, .1), reason: key);
        expect(
          tester.getCenter(find.byType(EmptyAddAction).hitTestable()).dy,
          closeTo((top + bottom) / 2, .1),
          reason: key,
        );
        final add = find.text(L10n.t('addStockMethodTitle')).hitTestable();
        expect(add, findsOneWidget, reason: key);
        await tester.tap(add);
        final pane = tester.widget<PortfolioPanes>(
          find.ancestor(of: empty, matching: find.byType(PortfolioPanes)),
        );
        expect(
          pane.slivers,
          hasLength(key == 'analysisHoldings' ? 1 : 2),
          reason: key,
        );
        if (key == 'analysisCalendar') {
          expect(find.byKey(const ValueKey('income-filter')), findsOneWidget);
          expect(find.byKey(const ValueKey('calendar-summary')), findsNothing);
        }
        expect(pane.details, isNull);
        expect(find.byKey(const ValueKey('stock-explore')), findsNothing);
      }
      expect(additions, 6);
      await tester.tap(find.byKey(const ValueKey('assetForecast')));
      await tester.pumpAndSettle();
      await setTestPro(enabled: false);
      await tester.pumpAndSettle();
      expect(gate, findsOneWidget);
      List<Rect> layout() => [
        tester.getRect(find.byIcon(Icons.workspace_premium_outlined)),
        tester.getRect(find.byType(ProBenefitsButton)),
        tester.getRect(find.text(L10n.t('proLegacyHint'))),
      ];
      final forecastLayout = layout();
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ProGate.crypto())),
      );
      await tester.pumpAndSettle();
      expect(layout(), forecastLayout);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
