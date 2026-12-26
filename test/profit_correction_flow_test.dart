import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/serde/storage_transaction.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/utils/trading_day_util.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/widgets/common/profit_chart.dart';
import 'package:assets/widgets/stock/stock_header_card.dart';
import 'package:assets/widgets/stock/stock_portfolio_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  setUpAll(() async => directory = await initializeTestStorage());
  tearDownAll(() => directory.deleteSync(recursive: true));

  testWidgets('缺历史汇率使用当前汇率后，删除操作仍定位原始美元记录', (tester) async {
    L10n.applyLanguage('zh');
    final now = DateTime.now();
    final source = ProfitSnapshot(time: now, totalProfit: 11);
    ProfitSnapshot? removed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfitChartWidget(
            targetCurrency: 'CNY',
            totalProfit: 11,
            todaySeries: (
              day: TradingDayUtil.tradingDayKey(now),
              baseline: 10.0,
              latest: null,
              points: [
                ProfitSnapshot(time: DateTime(2020), totalProfit: 9),
                source,
              ],
            ),
            onRemovePoint: (point) => removed = point,
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.expand_more));
    final plot = find.byKey(const ValueKey('profit-plot'));
    for (var i = 0; i < 200 && plot.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('汇率 · 未获取'), findsNothing);
    await tester.tapAt(tester.getRect(plot).centerRight - const Offset(2, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profit-corrections')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除选中数据'));
    await tester.pumpAndSettle();
    expect(removed, same(source));
    // Expanding also loads daily history. Drain its file transaction before
    // the widget test clock is disposed and the next test writes this store.
    await tester.pumpWidget(const SizedBox.shrink());
    for (var i = 0; i < 200 && StorageTransaction.hasPendingWork; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(StorageTransaction.hasPendingWork, isFalse);
  });

  testWidgets('今日曲线菜单不增加卡片高度，删除和重置保留昨日基准', (tester) async {
    final now = DateTime(2026, 12, 28, 16);
    L10n.applyLanguage('zh');
    await tester.runAsync(() async {
      await SettingsService.setSyncSettings(false);
      await IcloudStorage.saveStocks(
        [stock(custom: true)],
        {
          'TEST': [trade()],
        },
        {},
      );
      await IcloudStorage.importProfitHistory({
        'daily': [],
        'baselines': [],
        'intraday': [
          ProfitSnapshot(
            time: DateTime(2026, 12, 27, 23, 59),
            totalProfit: 16,
            localDaySample: true,
          ).toJson(),
          for (final (i, amount) in [16.0, 500.0, 20.0].indexed)
            ProfitSnapshot(
              time: now.subtract(Duration(minutes: 3 - i)),
              totalProfit: amount,
              localDaySample: true,
            ).toJson(),
        ],
      });
    });
    final key = GlobalKey<StockPortfolioPageState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StockPortfolioPage(key: key, profitClock: () => now),
        ),
      ),
    );
    int? pointCount() => tester
        .widget<StockHeaderCard>(find.byType(StockHeaderCard))
        .todaySeries
        ?.points
        .length;
    Future<void> waitUntil(bool Function() ready) async {
      for (var i = 0; i < 1000 && !ready(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(ready(), isTrue);
    }

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await waitUntil(() => key.currentState!.stocks.isNotEmpty);
    expect(pointCount(), 3);
    expect(key.currentState!.todayProfit, 4);
    final menu = find.byKey(const ValueKey('profit-corrections'));
    final chart = find.byType(ProfitChartWidget);
    expect(menu, findsNothing);
    await tap(
      find.descendant(
        of: find.byType(ProfitChartWidget),
        matching: find.byIcon(Icons.expand_more),
      ),
    );
    final height = tester.getSize(chart).height;
    final arrow = find.descendant(
      of: chart,
      matching: find.byIcon(Icons.expand_less),
    );
    expect(tester.getCenter(arrow).dx, tester.getCenter(chart).dx);
    expect(tester.getCenter(arrow).dy, tester.getCenter(menu).dy);
    await tap(find.text(AssetConfig.monthDuration(1)));
    expect(menu, findsOneWidget);
    await tap(menu);
    expect(find.text('补算历史盈亏'), findsOneWidget);
    expect(find.text('删除选中数据'), findsNothing);
    expect(find.text('重置今日曲线'), findsNothing);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    await tap(find.text('今天'));
    final hint = find.text(L10n.t('profitSelectPointHint'));
    expect(hint, findsNothing);
    await tap(menu);
    expect(hint, findsNothing);
    expect(find.text('删除选中数据'), findsOneWidget);
    expect(find.text('重置今日曲线'), findsOneWidget);
    await tap(find.text('删除选中数据'));
    expect(hint, findsOneWidget);
    expect(find.text(AppConfig.btnDelete), findsNothing);
    expect(pointCount(), 3);
    expect(tester.getSize(chart).height, height);
    await tester.pump(const Duration(seconds: 1));
    expect(hint, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1400));
    expect(hint, findsNothing);
    await tap(menu);
    await tap(find.text('删除选中数据'));
    await tap(find.text(AssetConfig.monthDuration(1)));
    await tap(find.text('今天'));
    expect(hint, findsNothing);
    await tap(menu);
    await tap(find.text('删除选中数据'));
    expect(hint, findsOneWidget);
    await tap(
      find.descendant(
        of: find.byType(ProfitChartWidget),
        matching: find.byWidgetPredicate(
          (w) => w is GestureDetector && w.onHorizontalDragUpdate != null,
        ),
      ),
    );
    expect(hint, findsNothing);
    expect(tester.getSize(chart).height, height);
    expect(find.text('删除选中数据'), findsNothing);
    await tap(menu);
    await tap(find.text('删除选中数据'));
    expect(find.text('删除选中数据'), findsOneWidget);
    await tap(find.text(AppConfig.btnCancel));
    expect(pointCount(), 3);
    expect(tester.getSize(chart).height, height);
    expect(find.text('删除选中数据'), findsNothing);
    await tap(menu);
    await tap(find.text('删除选中数据'));
    await tap(find.text(AppConfig.btnDelete));
    await waitUntil(() => pointCount() == 2);
    expect(key.currentState!.todayProfit, 4);
    expect(
      tester
          .widget<StockHeaderCard>(find.byType(StockHeaderCard))
          .todaySeries!
          .points
          .map((p) => p.totalProfit),
      [16, 20],
    );
    expect(tester.getSize(chart).height, height);
    await tap(menu);
    await tap(find.text('重置今日曲线'));
    await tap(find.text('重置今日曲线').last);
    await waitUntil(() => pointCount() == 0);
    expect(key.currentState!.todayProfit, 4);
    expect(key.currentState!.performanceProfit, 20);
    expect(
      tester
          .widget<StockHeaderCard>(find.byType(StockHeaderCard))
          .todaySeries!
          .baseline,
      16,
    );
    expect(key.currentState!.stocks.single.shares, 10);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
