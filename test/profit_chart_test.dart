import 'dart:async';

import 'package:assets/services/demo/demo_portfolio.dart';
import 'package:assets/widgets/common/demo_scope.dart';
import 'package:assets/widgets/common/chart_period.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/utils/trading_day_util.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/profit_chart.dart';
import 'package:assets/services/stock_close_backfill.dart';
import 'package:assets/widgets/common/profit_backfill_sheet.dart';

import 'support/core_fixtures.dart' show waitForTestCondition, drainTestStorage;

class _ChartDemo extends DemoPortfolio {
  _ChartDemo() : super(DateTime(2026, 12, 22, 12), seed: 1);
  @override
  Future<List<ProfitSnapshot>> loadDailyProfitHistory({
    String targetCurrency = 'USD',
  }) async => [
    ProfitSnapshot(time: now.subtract(const Duration(days: 3)), totalProfit: 8),
    ProfitSnapshot(
      time: now.subtract(const Duration(days: 2)),
      totalProfit: 12,
      holdingProfit: 18,
      holdingDividends: 4,
      closingRates: const {'USD': 1},
    ),
  ];
}

class _DelayedUpdate extends StockCloseBackfill {
  final completer = Completer<BackfillResult>();
  int calls = 0;
  @override
  Future<BackfillResult> manual(
    BackfillRange range,
    BackfillProgress progress,
  ) {
    calls++;
    progress(2, 5);
    return completer.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('英文补算切换区间、关闭后继续，以及重新打开不重复请求', (t) async {
    L10n.applyLanguage('en');
    addTearDown(() => L10n.applyLanguage('zh'));
    final service = _DelayedUpdate();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showProfitBackfillSheet(context, service: service),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String value) async {
      await t.tap(find.text(value).last);
      await t.pumpAndSettle();
    }

    await tap('open');
    String window() =>
        t.widget<Text>(find.byKey(const ValueKey('backfill-window'))).data!;
    final year = window();
    await t.tap(find.byKey(const ValueKey('backfill-quarter')));
    await t.pumpAndSettle();
    final quarter = window();
    expect(quarter, isNot(year));
    await tap(L10n.t('backfillStart'));
    expect(find.text('2 / 5'), findsOneWidget);
    await tap('Close');
    await tap('open');
    expect(window(), quarter);
    expect(service.calls, 1);
    service.completer.complete((
      added: 17,
      skipped: 3,
      failed: 1,
      details: BackfillDetails()..existing = 32,
    ));
    await t.pumpAndSettle();
    expect(find.text('Days added'), findsOneWidget);
    expect(find.text('17'), findsOneWidget);
    expect(find.text('32'), findsOneWidget);
    expect(find.text(L10n.t('backfillHint')), findsNothing);
    await tap(L10n.t('btnClose'));
  });

  testWidgets('31 种语言在窄屏大字下显示结果，全部已有时不重复显示三个零', (t) async {
    addTearDown(() => L10n.applyLanguage('zh'));
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 960);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BackfillSummary((
                added: 101,
                skipped: 11,
                failed: 2,
                details: BackfillDetails()
                  ..existing = 3
                  ..noPosition = 7,
              )),
            ),
          ),
        ),
      );
      expect(find.text(L10n.t('backfillFailedDays')), findsOneWidget);
      expect(t.takeException(), isNull, reason: lang);
    }
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BackfillSummary((
            added: 0,
            skipped: 0,
            failed: 0,
            details: BackfillDetails()..existing = 36,
          )),
        ),
      ),
    );
    expect(find.text(L10n.t('backfillAddedDays')), findsNothing);
    expect(find.text(L10n.t('backfillExisting')), findsOneWidget);
  });

  testWidgets('补算结果按需展开缺价日期与股票代码', (tester) async {
    final day = DateTime.utc(2026, 12, 24, 22);
    final report = BackfillDetails()
      ..existing = 23
      ..noPosition = 5;
    report.issues[BackfillIssue.missingPrice] = {
      day: {'ABC', 'XYZ'},
    };
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: BackfillBreakdown(report))),
    );
    expect(find.text('23'), findsOneWidget);
    expect(find.textContaining('XYZ'), findsNothing);
    await tester.tap(find.text(L10n.t('backfillMissingPrice')));
    await tester.pumpAndSettle();
    expect(find.text('${AppDateTime.date(day)} · ABC · XYZ'), findsOneWidget);
  });

  test('按日历月倒推并处理月末、跨年和闰日', () {
    expect(
      ChartPeriod.month.start(DateTime(2024, 3, 31)),
      DateTime(2024, 2, 29),
    );
    expect(
      ChartPeriod.year.start(DateTime(2024, 2, 29)),
      DateTime(2023, 2, 28),
    );
    expect(
      ChartPeriod.quarter.start(DateTime(2026, 2, 1)),
      DateTime(2025, 11, 1),
    );
    expect(ChartPeriod.all.start(DateTime(2026)), isNull);
  });
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => '/tmp/iassets-tests',
        );
  });

  for (final width in [360.0, 1024.0]) {
    testWidgets('补算入口覆盖日线，保留今天专用操作，默认一年 width=$width', (tester) async {
      L10n.applyLanguage('zh');
      tester.view.physicalSize = Size(width, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProfitChartWidget(
              wide: width > 600,
              totalProfit: 1,
              targetCurrency: 'USD',
              onResetToday: () => fail('unexpected reset'),
            ),
          ),
        ),
      );
      await drainTestStorage(tester);
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      await drainTestStorage(tester);
      await tester.tap(find.text(L10n.t('marketAll')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profit-chart-help')));
      await tester.pumpAndSettle();
      expect(find.textContaining('自动检查近 30 天'), findsOneWidget);
      expect(find.textContaining(L10n.t('stockSessionHelp')), findsNothing);
      expect(find.textContaining(L10n.t('backfillTitle')), findsOneWidget);
      expect(find.textContaining(L10n.t('assetTodayProfitHelp')), findsNothing);
      expect(
        find.textContaining(L10n.t('dailyComparisonTimeHelp')),
        findsNothing,
      );
      expect(find.textContaining('{action}'), findsNothing);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profit-corrections')));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('profitResetToday')), findsNothing);
      expect(find.text(L10n.t('profitRemovePoint')), findsNothing);
      await tester.tap(find.text(L10n.t('backfillTitle')));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('backfillStart')), findsOneWidget);
      Color? label(String text) =>
          tester.widget<Text>(find.text(text).last).style?.color;
      expect(label('1年'), AppColors.onAccent);
      await tester.tap(find.byKey(const ValueKey('backfill-halfYear')));
      await tester.pumpAndSettle();
      expect(label(AssetConfig.monthDuration(6)), AppColors.onAccent);
      expect(label('1年'), isNot(AppColors.onAccent));
      expect(tester.takeException(), isNull);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
    });
  }
  for (final wide in [false, true]) {
    testWidgets('含息切换只更新收盘日线，实时采样不进入长周期 wide=$wide', (tester) async {
      final demo = _ChartDemo();
      final series = (
        day: TradingDayUtil.tradingDayKey(demo.now),
        baseline: 2.0,
        latest: null,
        points: [
          ProfitSnapshot(
            time: demo.now,
            totalProfit: 5,
            holdingProfit: 23,
            holdingDividends: 6,
          ),
        ],
      );
      Future<void> render(bool include, {bool fresh = true}) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DemoScope(
                portfolio: demo,
                child: ProfitChartWidget(
                  wide: wide,
                  totalProfit: 23,
                  includeDividends: include,
                  targetCurrency: 'USD',
                  todaySeries: fresh
                      ? series
                      : (
                          day: series.day,
                          baseline: null,
                          latest: null,
                          points: <ProfitSnapshot>[],
                        ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      List<double> values() {
        final dynamic painter = tester
            .widget<CustomPaint>(find.byKey(const ValueKey('profit-plot')))
            .painter;
        return [
          for (final point in painter.snapshots as List<ProfitSnapshot>)
            point.totalProfit,
        ];
      }

      await render(true);
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      expect(values(), [3]);
      await tester.tap(find.byKey(const ValueKey('profit-chart-help')));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.show_chart_rounded), findsOneWidget);
      expect(
        find.textContaining(L10n.t('dailyComparisonTimeHelp')),
        findsNothing,
      );
      expect(
        find.textContaining(L10n.t('profitChartSourceHelp')),
        findsNothing,
      );
      expect(find.textContaining(L10n.t('stockSessionHelp')), findsOneWidget);
      expect(find.textContaining(L10n.t('backfillTitle')), findsNothing);
      expect(find.textContaining(L10n.t('marketCalendarHint')), findsNothing);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      for (final range in ChartPeriod.values.skip(1)) {
        await tester.tap(find.byKey(ValueKey('chart-period-${range.name}')));
        await tester.pumpAndSettle();
        expect(values(), [8, 22]);
        expect(find.text(L10n.t('profitCloseBackfilled')), findsNothing);
        await render(false);
        expect(values(), [8, 18]);
        await render(true);
        expect(values(), [8, 22]);
      }
      final plot = tester.getRect(find.byKey(const ValueKey('profit-plot')));
      await tester.tapAt(plot.centerRight - const Offset(5, 0));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('profitCloseBackfilled')), findsNothing);
      expect(
        find.bySemanticsLabel(
          RegExp(RegExp.escape(L10n.t('profitCloseBackfilled'))),
        ),
        findsOneWidget,
      );
      await tester.tapAt(plot.centerLeft + const Offset(5, 0));
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel(
          RegExp(RegExp.escape(L10n.t('profitHistorySample'))),
        ),
        findsOneWidget,
      );
      expect(find.text(L10n.t('profitCloseBackfilled')), findsNothing);
      await render(true, fresh: false);
      expect(values(), [8, 22]); // No new point from the cached header.
      await render(false, fresh: false);
      expect(values(), [8, 18]);
      await render(true);
      expect(values(), [8, 22]);
      await tester.tap(find.byKey(const ValueKey('chart-period-today')));
      await tester.pumpAndSettle();
      await render(false);
      expect(values(), [3]);
    });
    testWidgets('盈亏预览紧凑，空状态与总览共用提示布局 wide=$wide', (tester) async {
      L10n.applyLanguage('zh');
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(wide ? 1024 : 360, 820);
      addTearDown(tester.view.reset);
      final now = DateTime.now();
      Future<void> render(List<double> values) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ProfitChartWidget(
                wide: wide,
                totalProfit: 0,
                targetCurrency: 'USD',
                todaySeries: (
                  day: TradingDayUtil.tradingDayKey(now),
                  baseline: 0.0,
                  latest: null,
                  points: [
                    for (final (i, value) in values.indexed)
                      ProfitSnapshot(
                        time: now.add(Duration(seconds: i)),
                        totalProfit: value,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      final preview = find.byKey(const ValueKey('profit-preview'));
      await render([1, 2]);
      expect(tester.getSize(preview).height, 32);
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      final plot = tester.getRect(find.byKey(const ValueKey('profit-plot')));
      final start = tester.getRect(find.text(AppDateTime.timestamp(now)).first);
      final end = tester.getRect(
        find
            .text(AppDateTime.timestamp(now.add(const Duration(seconds: 1))))
            .last,
      );
      expect(start.left, closeTo(plot.left, .01));
      expect(end.right, closeTo(plot.right, .01));
      expect(start.top, greaterThanOrEqualTo(plot.bottom));
      expect(end.top, closeTo(start.top, .01));
      await tester.tap(find.byIcon(Icons.expand_less));
      await tester.pumpAndSettle();
      await render([1, 1]);
      expect(tester.getSize(preview).height, 20);
      await render([1]);
      expect(find.byType(TrendEmpty), findsOneWidget);
      await render([]);
      expect(find.text(L10n.t('profitTrendHint')), findsOneWidget);
      final compact = tester.getSize(preview).height;
      expect(compact, lessThan(44));
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(TrendEmpty)).height, compact);
      expect(find.byIcon(Icons.show_chart_outlined), findsNothing);
      await tester.tap(find.text(AssetConfig.monthDuration(1)));
      await tester.pumpAndSettle();
      final emptyHistory = find.text(L10n.t('dashboardHistory'));
      await waitForTestCondition(
        tester,
        () => emptyHistory.evaluate().isNotEmpty,
        description: '等待历史读取结束后显示空状态',
      );
      expect(emptyHistory, findsOneWidget);
    });
  }

  testWidgets('今日曲线菜单在各语言窄屏大字体下不挤占图表或增加高度', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => L10n.applyLanguage('zh'));
    final now = DateTime.now();
    final series = (
      day: TradingDayUtil.tradingDayKey(now),
      baseline: 3.0,
      latest: null,
      points: [ProfitSnapshot(time: now, totalProfit: 4)],
    );
    final chart = find.byType(ProfitChartWidget);
    final menu = find.byKey(const ValueKey('profit-corrections'));
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(lang),
          // Scale the Navigator overlay as well as the chart underneath it.
          builder: (context, child) => Directionality(
            textDirection: L10n.isRtl ? TextDirection.rtl : TextDirection.ltr,
            child: MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(1.5)),
              child: child!,
            ),
          ),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(28),
              child: ProfitChartWidget(
                todaySeries: series,
                totalProfit: 4,
                targetCurrency: 'USD',
                onResetToday: () => fail('Unexpected reset: $lang'),
                onRemovePoint: (_) => fail('Unexpected removal: $lang'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      final height = tester.getSize(chart).height;
      final ranges = find.descendant(of: chart, matching: find.byType(Wrap));
      List<Rect> boundsOfButtons() => [
        for (final child in tester.widget<Wrap>(ranges).children)
          tester.getRect(find.byWidget(child)),
      ];
      final before = boundsOfButtons();
      expect(before, hasLength(6));
      for (final button in before) {
        expect(button.height, closeTo(before.first.height, .01), reason: lang);
      }
      await tester.tap(find.text(L10n.t('marketAll')));
      await tester.pumpAndSettle();
      expect(boundsOfButtons(), before, reason: lang);
      await tester.tap(find.text(StockConfig.profitRangeToday));
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      final rows = find.byType(PopupMenuItem<VoidCallback>);
      final idleSize = tester.getSize(rows.first);
      final hint = find.text(L10n.t('profitSelectPointHint'));
      final delete = find.text(L10n.t('profitRemovePoint'));
      expect(hint, findsNothing);
      expect(
        tester.widget<Text>(delete).style!.color,
        AppColors.menuActionMuted,
      );
      expect(find.text(L10n.t('profitResetToday')), findsOneWidget);
      await tester.tap(delete);
      await tester.pumpAndSettle();
      expect(rows, findsNothing);
      expect(hint, findsOneWidget);
      expect(tester.getSize(chart).height, height, reason: lang);
      final plot = tester.getRect(
        find.byKey(const ValueKey('profit-expanded-chart')),
      );
      expect(plot.height, 120, reason: lang);
      expect(plot.contains(tester.getCenter(hint)), isTrue, reason: lang);
      // The hint must allow a gesture to reach the chart beneath it.
      await tester.dragFrom(tester.getCenter(hint), const Offset(36, 0));
      await tester.pumpAndSettle();
      expect(hint, findsNothing, reason: lang);
      expect(tester.getSize(chart).height, height, reason: lang);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(
        find.text(L10n.t('profitRemovePoint')),
        findsOneWidget,
        reason: lang,
      );
      expect(tester.widget<Text>(delete).style!.color, AppColors.danger);
      final reset = find.text(L10n.t('profitResetToday'));
      final bounds = tester.getRect(rows.first);
      expect(bounds.size, idleSize, reason: lang);
      expect(bounds.width, lessThanOrEqualTo(320 - 32), reason: lang);
      for (final label in [delete, reset]) {
        expect(
          tester.widget<Text>(label).textAlign,
          TextAlign.center,
          reason: lang,
        );
        expect(
          tester.getCenter(label).dx,
          closeTo(bounds.center.dx, .5),
          reason: lang,
        );
      }
      if (lang == L10n.langZh) {
        expect(
          bounds.width,
          closeTo(tester.getSize(reset).width + 24, 1),
          reason: lang,
        );
      }
      expect(tester.takeException(), isNull, reason: lang);
      await tester.tapAt(const Offset(1, 1));
      await tester.pumpAndSettle();
    }
  });

  for (final brightness in Brightness.values) {
    for (final language in [L10n.langZh, L10n.langEn, L10n.langZhHant]) {
      testWidgets(
        'chart arrow stays centered below the chart in $language / $brightness',
        (tester) async {
          tester.view.physicalSize = const Size(320, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          L10n.applyLanguage(language);
          AppColors.applyBrightness(brightness);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.data(brightness),
              home: const Scaffold(
                body: Padding(
                  padding: EdgeInsets.all(28),
                  child: ProfitChartWidget(
                    totalProfit: 10,
                    targetCurrency: 'USD',
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final button = find.byType(TextButton);
          final rect = tester.getRect(button);
          expect(rect.width, 264);
          expect(rect.height, closeTo(28, .01));
          final style = tester.widget<TextButton>(button).style!;
          expect(
            (style.overlayColor ??
                    Theme.of(tester.element(button))
                        .textButtonTheme
                        .style!
                        .overlayColor)!
                .resolve({WidgetState.pressed})!
                .a,
            greaterThan(0),
          );
          expect(style.splashFactory, NoSplash.splashFactory);
          expect(style.enableFeedback, isFalse);
          expect(
            tester.getCenter(find.byIcon(Icons.expand_more)).dy,
            rect.center.dy,
          );
          expect(find.text(StockConfig.profitChartTitle), findsNothing);
          expect(find.text(StockConfig.profitExpand), findsNothing);
          expect(
            tester.getCenter(find.byIcon(Icons.expand_more)).dx,
            rect.center.dx,
          );
          expect(
            rect.bottom,
            tester.getRect(find.byType(ProfitChartWidget)).bottom,
          );
          // 不可见触控区域的两端和中心均应可用。
          await tester.tapAt(Offset(rect.right - 4, rect.center.dy));
          await tester.pumpAndSettle();
          expect(find.byIcon(Icons.expand_less), findsOneWidget);
          expect(find.text(AssetConfig.monthDuration(1)), findsOneWidget);
          final inactive = tester
              .widget<Text>(find.text(AssetConfig.monthDuration(1)))
              .style!
              .color!;
          final active = tester
              .widget<Text>(find.text(StockConfig.profitRangeToday))
              .style!
              .color!;
          if (brightness == Brightness.dark) {
            expect(
              inactive.computeLuminance(),
              greaterThan(AppColors.textSecondary.computeLuminance()),
            );
            expect(
              active.computeLuminance(),
              greaterThan(AppColors.accent.computeLuminance()),
            );
            expect(AppColors.chartAxisLabel.a, greaterThan(.4));
          } else {
            expect(inactive, AppColors.textSecondary);
            expect(active, AppColors.accent);
            expect(AppColors.chartAxisLabel.a, closeTo(.4, .001));
          }
          final expandedRect = tester.getRect(button);
          expect(
            expandedRect.top -
                tester
                    .getRect(
                      find.descendant(
                        of: find.byType(ProfitChartWidget),
                        matching: find.byType(Wrap),
                      ),
                    )
                    .bottom,
            closeTo(2, .01),
          );
          expect(expandedRect.size, Size(rect.width, 44));
          expect(expandedRect.top, greaterThan(rect.top));
          expect(
            expandedRect.bottom,
            tester.getRect(find.byType(ProfitChartWidget)).bottom,
          );
          expect(
            tester.getCenter(find.byIcon(Icons.expand_less)).dx,
            expandedRect.center.dx,
          );
          await tester.tapAt(expandedRect.center);
          await tester.pumpAndSettle();
          expect(find.byIcon(Icons.expand_more), findsOneWidget);
          expect(find.text(AssetConfig.monthDuration(1)), findsNothing);
          await tester.tapAt(Offset(rect.left + 4, rect.center.dy));
          await tester.pumpAndSettle();
          expect(find.byIcon(Icons.expand_less), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
