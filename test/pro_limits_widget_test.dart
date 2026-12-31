import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/widgets/asset/assets_page.dart';
import 'package:assets/widgets/pro/pro_page.dart';
import 'package:assets/widgets/stock/stock_portfolio_page.dart';
import 'package:assets/widgets/stock/search_stock_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';
import 'support/pro_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  setUpAll(() async => directory = await initializeTestStorage());
  tearDownAll(() => directory.deleteSync(recursive: true));
  setUp(() async {
    await setTestPro(enabled: false);
    for (final file in directory.listSync()) {
      file.deleteSync(recursive: true);
    }
    await SettingsService.reload();
  });

  Future<void> cleanUpPage(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 4));
    await drainTestStorage(tester);
  }

  testWidgets('sixth stock opens Pro instead of search and keeps all data', (
    tester,
  ) async {
    try {
      await tester.runAsync(() async {
        await IcloudStorage.saveStocks(
          [
            stock(symbol: 'A'),
            stock(symbol: 'B'),
            stock(symbol: 'C'),
            stock(symbol: 'D'),
            stock(symbol: 'E'),
          ],
          {},
          {},
        );
      });
      final key = GlobalKey<StockPortfolioPageState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: StockPortfolioPage(key: key)),
        ),
      );
      await waitForTestCondition(
        tester,
        () => key.currentState!.isLoaded,
        description: '免费版持仓加载完成',
      );
      expect(key.currentState!.stocks.length, 5);
      key.currentState!.showSearchStockDialog();
      await tester.pumpAndSettle();
      expect(find.byType(ProPage), findsOneWidget);
      expect(find.byType(SearchStockDialog), findsNothing);
      expect(find.text(L10n.t('proReasonStocks')), findsOneWidget);
      expect(key.currentState!.stocks.length, 5);
    } finally {
      await cleanUpPage(tester);
    }
  });

  testWidgets('sixth asset type is blocked before opening an editor', (
    tester,
  ) async {
    try {
      await tester.runAsync(() async {
        await IcloudStorage.saveAssets([
          CashAccount(id: 'cash'),
          CurrentAccount(id: 'current'),
          TimeDeposit(id: 'deposit'),
          ProvidentFundAccount(id: 'fund'),
          CashAccount(id: 'custom', categoryId: 'custom'),
        ]);
      });
      final key = GlobalKey<AssetsPageState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AssetsPage(key: key, currency: 'USD'),
          ),
        ),
      );
      await drainTestStorage(tester, waitForSpinner: true);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      key.currentState!.onAddAsset(AssetType.wealthProduct);
      await tester.pumpAndSettle();
      expect(find.byType(ProPage), findsOneWidget);
      expect(find.text(L10n.t('proReasonAssetTypes')), findsOneWidget);
      // 先排空在测试区域发起的读取/设置任务，不能在 runAsync 中阻塞它们。
      await drainTestStorage(tester);
      await tester.runAsync(() async {
        expect((await IcloudStorage.loadAssets()).length, 5);
      });
    } finally {
      await cleanUpPage(tester);
    }
  });
}
