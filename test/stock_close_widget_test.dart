import 'package:assets/widgets/stock/closed_positions_page.dart';

import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/widgets/stock/trade_entry_sheet.dart';

import 'package:assets/config/app_config.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/widgets/stock/edit_delete_dialogs.dart';
import 'package:assets/widgets/stock/stock_card.dart';
import 'package:assets/widgets/stock/stock_header_card.dart';
import 'package:assets/widgets/stock/stock_list_header.dart';
import 'package:assets/utils/market_util.dart';
import 'package:assets/widgets/stock/stock_portfolio_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  setUpAll(() async => directory = await initializeTestStorage());
  tearDownAll(() => directory.deleteSync(recursive: true));
  setUp(() async {
    for (final file in directory.listSync()) {
      file.deleteSync(recursive: true);
    }
    await SettingsService.reload();
  });

  for (final wide in [false, true]) {
    testWidgets('平仓后保留记录，重新开仓再删除也不影响上次持仓，双栏 $wide', (tester) async {
      if (wide) {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1024, 1500);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
      }
      await tester.runAsync(() async {
        await IcloudStorage.commitStocks(
          [stock()],
          {
            'TEST': [trade()],
          },
          {
            'TEST': [dividend()],
          },
          base: await IcloudStorage.loadStockSnapshot(),
          closed: [],
        );
      });

      final key = GlobalKey<StockPortfolioPageState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: StockPortfolioPage(key: key)),
        ),
      );
      for (var i = 0; i < 1000 && key.currentState!.stocks.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1)),
        );
        await tester.pump();
      }
      expect(key.currentState!.stocks, hasLength(1));
      expect(key.currentState!.closedPositions, isEmpty);
      await tester.pump();
      double holdingDividends() => tester
          .widget<StockHeaderCard>(find.byType(StockHeaderCard))
          .holdingDividends
          .total;
      expect(holdingDividends(), dividend().afterTaxAmount);
      final header = find.byType(StockListHeader);
      final market = key.currentState!.stocks.single.marketType;
      await tester.tap(
        find.descendant(
          of: header,
          matching: find.text(MarketUtil.marketLabel(market)),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<StockListHeader>(header).filterMarket, market);
      expect(find.byType(StockCard), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(StockCard),
          matching: find.text('TEST'),
        ),
      );
      await tester.pumpAndSettle();
      // Sliver 滚动完成并稳定布局后再点击，避免点到视口外的旧坐标。
      await tester.ensureVisible(find.byIcon(Icons.more_horiz));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.more_horiz));
      await tester.pumpAndSettle();
      await tester.tap(find.text(StockConfig.opDeleteStock));
      await tester.pumpAndSettle();
      expect(find.textContaining(L10n.t('analysisAnnual')), findsNothing);
      expect(
        find.textContaining(StockConfig.deleteConfirmContent.split('\n').first),
        findsOneWidget,
      );
      expect(find.textContaining(L10n.t('entrySellAll')), findsOneWidget);
      await tester.tap(find.text(AppConfig.btnCancel));
      await tester.pumpAndSettle();
      expect(holdingDividends(), dividend().afterTaxAmount);
      await tester.tap(find.text(StockConfig.opReducePosition));
      await tester.pumpAndSettle();
      final dialog = find.byType(EditStockDialog);
      expect(dialog, findsOneWidget);
      await tester.enterText(
        find.descendant(of: dialog, matching: find.byType(TextField)).at(1),
        '10',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('trade-submit')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(StockConfig.closeArchiveHint),
        findsNWidgets(2),
      );
      await tester.tap(find.text(AppConfig.btnCancel).last);
      await tester.pumpAndSettle();
      expect(key.currentState!.stocks, hasLength(1));

      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('trade-submit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(StockConfig.opClosePosition).last);
      for (var i = 0; i < 1000 && key.currentState!.stocks.isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();

      expect(key.currentState!.stocks, isEmpty);
      expect(tester.widget<StockListHeader>(header).filterMarket, isNull);
      expect(tester.widget<StockListHeader>(header).heldMarkets, isEmpty);
      expect(key.currentState!.totalAssets, 0);
      expect(holdingDividends(), 0);
      final archived = key.currentState!.closedPositions.single;
      expect(archived.operations, hasLength(2));
      expect(archived.sale.action, TradeAction.close);
      expect(archived.dividends, hasLength(1));
      final entry = find.byKey(const ValueKey('closed-positions'));
      if (wide) {
        expect(entry, findsNothing);
      } else {
        await tester.tap(entry);
        await tester.pumpAndSettle();
      }
      expect(find.byType(ClosedPositionsPage), findsOneWidget);
      await tester.tap(find.text('TEST company'));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('closedDetails')), findsOneWidget);
      await tester.tap(find.text(L10n.t('reopenPosition')));
      await tester.pumpAndSettle();
      final inputs = find.descendant(
        of: find.byType(TradeEntrySheet),
        matching: find.byType(TextField),
      );
      expect(tester.widget<TextField>(inputs.first).controller!.text, isEmpty);
      await tester.enterText(inputs.first, '25');
      await tester.enterText(inputs.at(1), '3');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final executedAt = DateTime(2024, 6, 4, 9, 45);
      final field = find.byKey(const ValueKey('trade-execution-time'));
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.tap(field);
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(DatePickerDialog)))
          .pop(DateUtils.dateOnly(executedAt));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(TimePickerDialog)))
          .pop(TimeOfDay.fromDateTime(executedAt));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('trade-submit')));
      for (var i = 0; i < 1000 && key.currentState!.stocks.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();
      expect(find.byType(StockCard), findsOneWidget);
      expect(
        find.byType(ClosedPositionsPage),
        wide ? findsOneWidget : findsNothing,
      );
      expect(key.currentState!.stocks.single.shares, 3);
      final reopenedTrade = key.currentState!.operationRecords['TEST']!.single;
      expect(reopenedTrade.action, TradeAction.open);
      expect(reopenedTrade.executedAt?.toLocal(), executedAt);
      expect(reopenedTrade.operationTime, reopenedTrade.date);
      expect(key.currentState!.dividendRecords, isEmpty);
      expect(holdingDividends(), 0);
      expect(key.currentState!.closedPositions.single.id, archived.id);
      // 删除新持仓不能影响上个周期的股息。
      tester
          .widget<StockCard>(find.byType(StockCard))
          .onMoreTap(tester.element(find.byType(StockCard)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(StockConfig.opDeleteStock));
      await tester.pumpAndSettle();
      expect(find.textContaining(L10n.t('analysisAnnual')), findsNothing);
      await tester.tap(find.text(AppConfig.btnDelete));
      for (var i = 0; i < 1000 && key.currentState!.stocks.isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();
      expect(key.currentState!.stocks, isEmpty);
      expect(key.currentState!.operationRecords, isEmpty);
      expect(key.currentState!.closedPositions.single.id, archived.id);
      expect(key.currentState!.closedPositions.single.dividends, hasLength(1));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 4));
      await drainTestStorage(tester);
    });
  }
}
