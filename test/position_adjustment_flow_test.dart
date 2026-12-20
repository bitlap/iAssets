import 'package:assets/widgets/asset/institution_picker.dart';
import 'package:assets/widgets/stock/trading_account.dart';

import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/stock_data_manager.dart';
import 'package:assets/utils/trading_day_util.dart';
import 'package:assets/utils/stock_calculator.dart';
import 'package:assets/widgets/common/app_action_button.dart';
import 'package:assets/widgets/stock/stock_card.dart';
import 'package:assets/widgets/stock/stock_portfolio_page.dart';
import 'package:assets/widgets/stock/position_adjustment_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  setUpAll(() async => directory = await initializeTestStorage());
  tearDownAll(() => directory.deleteSync(recursive: true));
  testWidgets('真实更多入口保存失败保留持仓，重试成功，重载与今日收益口径一致', (tester) async {
    L10n.applyLanguage('zh');
    await tester.runAsync(() async {
      await SettingsService.setSyncSettings(false);
      await IcloudStorage.saveStocks(
        [stock(price: 225, profit: 250)],
        {
          'TEST': [trade(price: 200)],
        },
        {
          'TEST': [dividend()],
        },
      );
      await IcloudStorage.saveTodayBaseline(
        TradingDayUtil.tradingDayKey(DateTime.now()),
        250,
      );
    });
    Future<void> tick() async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
      await tester.pump();
    }

    final key = GlobalKey<StockPortfolioPageState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: StockPortfolioPage(key: key)),
      ),
    );
    for (var i = 0; i < 1000 && key.currentState!.stocks.isEmpty; i++) {
      await tick();
    }
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(StockCard), matching: find.text('TEST')),
    );
    await tester.pumpAndSettle();
    final more = find.descendant(
      of: find.byType(StockCard),
      matching: find.byIcon(Icons.more_horiz),
    );
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text(L10n.t('opAdjustPosition')));
    await tester.pumpAndSettle();
    expect(find.byType(PositionAdjustmentSheet), findsOneWidget);
    final fields = find.descendant(
      of: find.byType(PositionAdjustmentSheet),
      matching: find.byType(TextField),
    );
    tester
        .widget<InstitutionField>(find.byType(InstitutionField))
        .onChanged('IBKR');
    await tester.pumpAndSettle();
    await tester.enterText(fields.at(0), '12');
    await tester.enterText(fields.at(1), '2340');
    // 模拟真实磁盘写入失败，原始记录移到临时备份，恢复后再验证重试。
    final records = File('${directory.path}/records.json');
    final backup = records.renameSync('${records.path}.test-backup');
    final blocker = Directory(records.path)..createSync();
    await tester.tap(find.byKey(const ValueKey('position-save')));
    for (
      var i = 0;
      i < 1000 && find.text(L10n.t('operationStorageError')).evaluate().isEmpty;
      i++
    ) {
      await tick();
    }
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('operationStorageError')), findsWidgets);
    expect(key.currentState!.stocks.single.shares, 10);
    expect(key.currentState!.stocks.single.institutionId, isNull);
    expect(tester.widget<TextField>(fields.at(1)).controller!.text, '2340');
    expect(
      tester.widget<AppActionButton>(find.byType(AppActionButton)).onTap,
      isNotNull,
    );
    blocker.deleteSync();
    backup.renameSync(records.path);
    await tester.tap(find.byKey(const ValueKey('position-save')));
    for (
      var i = 0;
      i < 1000 && find.byType(PositionAdjustmentSheet).evaluate().isNotEmpty;
      i++
    ) {
      await tick();
    }
    await tester.pumpAndSettle();
    expect(find.byType(PositionAdjustmentSheet), findsNothing);
    expect(key.currentState!.stocks.single.shares, 12);
    expect(key.currentState!.stocks.single.institutionId, 'IBKR');
    expect(find.byType(TradingAccountFilter), findsOneWidget);
    expect(key.currentState!.totalCost, 2340);
    expect(key.currentState!.totalProfit, 360);
    expect(key.currentState!.performanceProfit, 250);
    expect(key.currentState!.todayProfit, 0);
    await tick();
    await tester.runAsync(() async {
      final loaded = await StockDataManager.loadStocks();
      expect(loaded.$1.single.shares, 12);
      expect(loaded.$1.single.institutionId, 'IBKR');
      expect(loaded.$2['TEST']!.first.adjustment!.afterInstitution, 'IBKR');
      expect(loaded.$2['TEST'], hasLength(2));
      expect(loaded.$2['TEST']!.first.isAdjustment, isTrue);
      expect(loaded.$2['TEST']!.last.amount, 200);
      expect(
        StockCalculator.calculateRecordStats(loaded.$2['TEST']!).buyCount,
        1,
      );
      expect(loaded.$3['TEST']!.single.shares, 10);
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 4));
    await drainTestStorage(tester);
  });
}
