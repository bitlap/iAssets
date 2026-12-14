import 'dart:io';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/widgets/stock/trade_entry_sheet.dart';

import 'package:assets/config/app_config.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/widgets/stock/edit_delete_dialogs.dart';
import 'package:assets/widgets/stock/stock_card.dart';
import 'package:assets/widgets/stock/stock_portfolio_page.dart';
import 'package:flutter/material.dart';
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

  testWidgets('closing a position removes it from holdings and totals', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await IcloudStorage.saveStocks(
        [stock()],
        {
          'TEST': [trade()],
        },
        {
          'TEST': [dividend()],
        },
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
    await tester.pump();
    expect(find.byType(StockCard), findsOneWidget);

    await tester.tap(
      find.descendant(of: find.byType(StockCard), matching: find.text('TEST')),
    );
    await tester.pumpAndSettle();
    // Sliver 滚动完成并稳定布局后再点击，避免点到视口外的旧坐标。
    await tester.ensureVisible(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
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
    expect(find.textContaining(StockConfig.closeArchiveHint), findsNWidgets(2));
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
    expect(key.currentState!.totalAssets, 0);
    final archived = key.currentState!.closedPositions.single;
    expect(archived.operations, hasLength(2));
    expect(archived.sale.action, TradeAction.close);
    expect(archived.dividends, hasLength(1));
    await tester.tap(find.byKey(const ValueKey('closed-positions')));
    await tester.pumpAndSettle();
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
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('trade-submit')));
    for (var i = 0; i < 1000 && key.currentState!.stocks.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    expect(find.byType(StockCard), findsOneWidget);
    expect(key.currentState!.stocks.single.shares, 3);
    expect(
      key.currentState!.operationRecords['TEST']!.single.action,
      TradeAction.open,
    );
    expect(key.currentState!.dividendRecords, isEmpty);
    expect(key.currentState!.closedPositions.single.id, archived.id);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 4));
    await drainTestStorage(tester);
  });
}
