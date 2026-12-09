import 'package:assets/widgets/asset/asset_dialogs.dart';
import 'dart:convert';
import 'dart:io';
import 'package:assets/main.dart' as app;
import 'package:assets/config/app_config.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/stock/stock_portfolio_page.dart';
import 'package:assets/widgets/stock/edit_delete_dialogs.dart';
import 'package:assets/widgets/stock/trade_entry_sheet.dart';
import 'package:assets/widgets/asset/asset_activity_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('capture production forms and activity in both appearances', (
    tester,
  ) async {
    // 仅在专用 UI Review 模拟器运行：此处会写入示例记录。
    final directory = await getApplicationDocumentsDirectory();
    binding.testTextInput.register();
    await SettingsService.setSyncSettings(false);
    await SettingsService.setPreferredLanguage('zh');
    await SettingsService.setDefaultCurrency('USD');
    await SettingsService.setDefaultFeeType(SettingsService.feeTypeFixed);
    await SettingsService.setDefaultFeeValue(1);
    await File(
      '${directory.path}/exchange_rates.json',
    ).writeAsString(jsonEncode({'USD': 1, 'CNY': 7, 'HKD': 8}));
    final stock = StockModel(
      symbol: 'AAPL',
      companyName: 'Apple',
      currentPrice: 225,
      shares: 100,
      totalValue: 22500,
      profitLossPercent: 12.5,
      profitLossAmount: 2500,
      isPositive: true,
      marketType: 'NASDAQ',
      currency: 'USD',
      secid: '105.AAPL',
    );
    final trades = [
      OperationRecord(
        date: DateTime(2026, 10, 20),
        type: StockConfig.opBuyType,
        description: 'Open AAPL',
        action: TradeAction.open,
        amount: 200,
        shares: 100,
      ),
    ];
    await IcloudStorage.saveStocks([stock], {'AAPL': trades}, {});
    await IcloudStorage.saveAssets([], restoredActivity: []);
    final cash = CashAccount(
      id: 'reserve',
      name: '日常备用金',
      currency: 'CNY',
      balance: 20000,
    );
    final deposit = TimeDeposit(
      id: 'deposit',
      name: '招商银行 · 定期',
      currency: 'CNY',
      principal: 50000,
      annualRate: 2.5,
      startDate: DateTime(2025, 12, 9),
      durationMonths: 12,
    );
    await IcloudStorage.saveAssets([cash, deposit]);
    cash.balance = 18500;
    await IcloudStorage.saveAssets([cash, deposit]);
    final renewed = TimeDeposit(
      id: 'deposit',
      name: deposit.name,
      currency: 'CNY',
      principal: 51250,
      annualRate: 1.8,
      startDate: DateTime(2026, 12, 9),
      durationMonths: 12,
    );
    await IcloudStorage.saveAssets([cash, renewed]);
    app.main();
    for (var i = 0; i < 100 && find.byType(app.MyApp).evaluate().isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await tester.pump();
    }
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 30),
    );
    Future<void> type(Finder finder, String text) async {
      tester.widget<TextField>(finder).controller!.text = text;
      await tester.pump();
    }

    Future<void> capture(String name) async {
      final forms = find.byType(TradeEntrySheet);
      if (forms.evaluate().isNotEmpty) {
        final scroll = find.descendant(
          of: forms,
          matching: find.byType(Scrollable),
        );
        if (scroll.evaluate().isNotEmpty) {
          tester.state<ScrollableState>(scroll.first).position.jumpTo(0);
        }
      }
      FocusManager.instance.primaryFocus?.unfocus();
      // 页面或主题切换后完整重绘，再进行原生截图。
      await binding.reassembleApplication();
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 30),
      );
      // 等待原生合成器显示已稳定的按钮图层。
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await tester.pump();
      debugPrint("CAPTURE: $name");
      // 为原生截图工具保留稳定页面，截图后再继续导航。
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!const bool.fromEnvironment('IASSETS_NATIVE_CAPTURE')) {
        await binding.takeScreenshot(name);
      }
      expect(tester.takeException(), isNull);
    }

    for (final theme in ['light', 'dark']) {
      AppTheme.apply(theme);
      await SettingsService.setThemeMode(theme);
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 30),
      );
      final context = tester.element(find.byType(StockPortfolioPage));
      Future<void> sheet(Widget child) async {
        showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          backgroundColor: Colors.transparent,
          builder: (_) => child,
        );
        await tester.pumpAndSettle(
          const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 30),
        );
      }

      await sheet(
        TradeEntrySheet(
          stock: stock.copyWith(shares: 0),
          mode: TradeEntryMode.open,
        ),
      );
      await type(find.byType(TextField).at(1), '10');
      await capture('$theme-open');
      Navigator.of(tester.element(find.byType(TradeEntrySheet))).pop();
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 30),
      );
      await sheet(
        EditStockDialog(
          stock: stock,
          operationRecords: trades,
          isAdd: true,
          onSave: (_, _, _) {},
        ),
      );
      await type(find.byType(TextField).at(1), '10');
      await capture('$theme-add');
      Navigator.of(tester.element(find.byType(EditStockDialog))).pop();
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 30),
      );
      await sheet(
        EditStockDialog(
          stock: stock,
          operationRecords: trades,
          isAdd: false,
          onSave: (_, _, _) {},
        ),
      );
      await type(find.byType(TextField).at(1), '20');
      await capture('$theme-reduce');
      await tester.ensureVisible(find.byKey(const ValueKey('trade-sell-all')));
      await tester.tap(find.byKey(const ValueKey('trade-sell-all')));
      await capture('$theme-close');
      await tester.tap(find.byKey(const ValueKey('trade-submit')));
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 30),
      );
      await capture('$theme-close-confirm');
      await tester.tap(find.text(AppConfig.btnCancel).last);
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 30),
      );
      Navigator.of(tester.element(find.byType(EditStockDialog))).pop();
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 30),
      );
      await sheet(DividendDialog(stock: stock, onConfirm: (_, _, _, _) {}));
      await type(find.byType(TextField).at(0), '0.25');
      await type(find.byType(TextField).at(1), '80');
      await capture('$theme-dividend');
      Navigator.of(tester.element(find.byType(DividendDialog))).pop();
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 30),
      );
      showCashAssetDialog(
        context,
        cash: cash,
        defaultCurrency: 'CNY',
        assetCount: 2,
      );
      await tester.pumpAndSettle();
      await capture('$theme-cash-form');
      Navigator.of(tester.element(find.byType(Dialog).last)).pop();
      await tester.pumpAndSettle();
      showTimeDepositDialog(
        context,
        td: renewed,
        defaultCurrency: 'CNY',
        assetCount: 2,
      );
      await tester.pumpAndSettle();
      await capture('$theme-deposit-form');
      Navigator.of(tester.element(find.byType(Dialog).last)).pop();
      await tester.pumpAndSettle();
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const AssetActivityPage()),
      );
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 30),
      );
      await capture('$theme-activity');
      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 30),
      );
      await capture('$theme-activity-detail');
      Navigator.of(tester.element(find.byType(ListView).last)).pop();
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 30),
      );
      Navigator.of(tester.element(find.byType(AssetActivityPage))).pop();
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 30),
      );
    }
  });
}
