import 'package:assets/services/crypto/crypto_store.dart';
import 'package:assets/widgets/crypto/add_exchange_sheet.dart';
import 'package:assets/widgets/settings_page.dart';
import 'package:assets/widgets/records/records_div_tab.dart';
import 'package:assets/widgets/common/change_preview.dart';
import 'package:assets/widgets/stock/add_stock_sheet.dart';
import 'package:assets/widgets/records/records_dialog.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:assets/widgets/common/backup_dialog.dart';
import 'package:assets/widgets/common/file_browser_dialog.dart';
import 'package:assets/widgets/asset/assets_page.dart';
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
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('采集黑白主题的真实表单与操作记录', (tester) async {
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
    trades.add(
      OperationRecord(
        date: DateTime(2026, 11, 20),
        type: StockConfig.opSellType,
        description: 'Close AAPL',
        action: TradeAction.close,
        amount: 230,
        shares: 20,
        fee: 1.5,
      ),
    );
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
    await IcloudStorage.saveAssets([
      cash,
      renewed,
      CashAccount(id: 'travel', name: '旅行备用金', currency: 'CNY', balance: 8500),
    ]);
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

    Future<void> capture(
      String name, {
      bool comparison = false,
      bool preserveScroll = false,
    }) async {
      final forms = find.byType(TradeEntrySheet);
      if (!preserveScroll && forms.evaluate().isNotEmpty) {
        final scroll = find.descendant(
          of: forms,
          matching: find.byType(Scrollable),
        );
        if (scroll.evaluate().isNotEmpty) {
          tester.state<ScrollableState>(scroll.first).position.jumpTo(0);
        }
      }
      if (comparison) {
        final preview = tester.element(find.byType(ChangePreview).last);
        final scroll = preview.findAncestorStateOfType<ScrollableState>();
        if (scroll != null) {
          scroll.position.jumpTo(scroll.position.maxScrollExtent);
        }
      }
      FocusManager.instance.primaryFocus?.unfocus();
      // 刷新所有绘制层，避免模拟器复用主题切换前的文字图层。
      for (final renderObject in tester.allRenderObjects) {
        renderObject.markNeedsPaint();
      }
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
      if (const bool.fromEnvironment('IASSETS_BOTTOM_BAR_CAPTURE')) {
        final ack = File('${directory.path}/bottom-bar-ack-$name');
        final deadline = DateTime.now().add(const Duration(seconds: 45));
        while (!await ack.exists() && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        expect(await ack.exists(), isTrue, reason: '截图确认超时：$name');
        await ack.delete();
      } else {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (!const bool.fromEnvironment('IASSETS_NATIVE_CAPTURE')) {
        await binding.takeScreenshot(name);
      }
      expect(tester.takeException(), isNull);
    }

    if (const bool.fromEnvironment('IASSETS_BOTTOM_BAR_CAPTURE')) {
      final previous = binding.shouldPropagateDevicePointerEvents;
      binding.shouldPropagateDevicePointerEvents = true;
      var pointer = 100;
      Future<TestGesture> press(Offset location) async {
        // 使用真实设备事件通道，避免测试十字光标遮挡按压截图。
        final gesture = TestGesture(
          pointer: pointer++,
          dispatcher: (event) async => binding.handlePointerEventForSource(
            event,
            source: TestBindingEventSource.device,
          ),
        );
        await gesture.down(location);
        return gesture;
      }

      try {
        for (final theme in ['light', 'dark']) {
          AppTheme.apply(theme);
          await SettingsService.setThemeMode(theme);
          final bar = find.byType(FloatingBottomBar);
          final labels = tester.widget<FloatingBottomBar>(bar).labels;
          Finder tab(int i) => find.descendant(
            of: bar,
            matching: find.widgetWithText(InkWell, labels[i]),
          );
          await tester.tap(tab(1));
          await tester.pumpAndSettle();
          await capture('$theme-bottom-idle');
          final gesture = await press(tester.getCenter(tab(1)));
          await capture('$theme-bottom-pressed');
          final target = Offset.lerp(
            tester.getCenter(tab(1)),
            tester.getCenter(tab(3)),
            .75,
          )!;
          await gesture.moveTo(target);
          await capture('$theme-bottom-sliding');
          await gesture.up();
          await capture('$theme-bottom-released');
          final add = await press(
            tester.getCenter(find.byTooltip(labels.last)),
          );
          await capture('$theme-bottom-add-pressed');
          await add.cancel();
          await tester.pumpAndSettle();
        }
      } finally {
        binding.shouldPropagateDevicePointerEvents = previous;
      }
      return;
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

      if (const bool.fromEnvironment('IASSETS_CRYPTO_ONLY')) {
        final cryptoStore = CryptoStore();
        await sheet(AddExchangeSheet(store: cryptoStore));
        await capture('$theme-crypto-account-regular');
        await tester.tap(find.byKey(const ValueKey('crypto-role-lead')));
        await tester.pumpAndSettle();
        await capture('$theme-crypto-lead-futures');
        await tester.tap(find.byKey(const ValueKey('crypto-market-spot')));
        await tester.pumpAndSettle();
        await capture('$theme-crypto-lead-spot');
        Navigator.of(tester.element(find.byType(AddExchangeSheet))).pop();
        await tester.pumpAndSettle();
        cryptoStore.dispose();
        continue;
      }

      await sheet(
        RecordsDialog(
          stock: stock,
          operationRecords: trades,
          dividendRecords: [
            DividendRecord(
              date: DateTime(2026, 12, 1),
              amount: .25,
              shares: 100,
              taxRate: .1,
              currency: 'USD',
            ),
          ],
        ),
      );
      await capture('$theme-stock-records');
      await tester.tap(find.text('${StockConfig.opOpenPosition} AAPL'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await capture('$theme-stock-record-detail');
      await tester.tap(find.byIcon(Icons.close).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('${StockConfig.opClosePosition} AAPL'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await capture('$theme-stock-close-detail');
      await tester.tap(find.byIcon(Icons.close).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.close).last);
      await tester.pumpAndSettle();
      await sheet(
        RecordsDialog(
          stock: stock,
          kind: StockRecordKind.dividends,
          operationRecords: trades,
          dividendRecords: [
            DividendRecord(
              date: DateTime(2026, 12, 1),
              amount: .25,
              shares: 100,
              taxRate: .1,
              currency: 'USD',
            ),
          ],
        ),
      );
      await capture('$theme-stock-dividends');
      await tester.tap(
        find
            .descendant(
              of: find.byType(DividendRecordsTab),
              matching: find.byType(InkWell),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await type(find.byType(TextField).at(0), '0.30');
      await type(find.byType(TextField).at(1), '80');
      await capture('$theme-dividend-edit');
      final taxField = find.byType(DropdownButtonFormField<double>);
      await tester.ensureVisible(taxField);
      await tester.pumpAndSettle();
      await tester.tap(taxField);
      await tester.pumpAndSettle();
      await capture('$theme-dividend-tax-menu', preserveScroll: true);
      await tester.tap(find.text('20.00%').last);
      await tester.pumpAndSettle();

      await capture('$theme-dividend-comparison', comparison: true);
      Navigator.of(tester.element(find.byType(TradeEntrySheet))).pop();
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(RecordsDialog))).pop();
      await tester.pumpAndSettle();
      if (const bool.fromEnvironment('IASSETS_RECORDS_ONLY')) continue;
      await sheet(
        MoreOptionsDialog(
          stock: stock,
          onAdd: () {},
          onReduce: () {},
          onDividend: () {},
          onDelete: () {},
        ),
      );
      await capture('$theme-stock-more');
      Navigator.of(tester.element(find.byType(MoreOptionsDialog))).pop();
      await tester.pumpAndSettle();
      showCustomStockSheet(
        context,
        initialCurrency: 'USD',
        existingSymbols: {'AAPL'},
      );
      await tester.pumpAndSettle();
      await capture('$theme-add-stock');
      Navigator.of(tester.element(find.byType(AppFormSheet).last)).pop();
      await tester.pumpAndSettle();
      await sheet(BackupDialog(rootContext: context));
      await capture('$theme-backup');
      Navigator.of(tester.element(find.byType(BackupDialog))).pop();
      await tester.pumpAndSettle();
      FileBrowserDialog.show(
        context,
        isSaveMode: true,
        defaultFileName: 'iassets_backup_20261209.json',
      );
      await tester.pumpAndSettle();
      await capture('$theme-export-file');
      Navigator.of(tester.element(find.byType(FileBrowserDialog))).pop();
      await tester.pumpAndSettle();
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
      await sheet(DividendDialog(stock: stock, onConfirm: (_) {}));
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
      await type(find.byType(TextField).at(1), '20000');
      await capture('$theme-cash-form');
      Navigator.of(tester.element(find.byType(AppFormSheet).last)).pop();
      await tester.pumpAndSettle();
      showTimeDepositDialog(
        context,
        td: renewed,
        defaultCurrency: 'CNY',
        assetCount: 2,
      );
      await tester.pumpAndSettle();
      await type(find.byType(TextField).at(1), '53000');
      await type(find.byType(TextField).at(2), '2');
      await capture('$theme-deposit-form');
      await capture('$theme-deposit-comparison', comparison: true);
      Navigator.of(tester.element(find.byType(AppFormSheet).last)).pop();
      await tester.pumpAndSettle();
      showWealthProductDialog(
        context,
        wp: WealthProduct(
          id: 'preview-wealth',
          name: '稳健理财',
          currency: 'CNY',
          shares: 10000,
          nav: 1.05,
        ),
        defaultCurrency: 'CNY',
        assetCount: 2,
      );
      await tester.pumpAndSettle();
      await type(find.byType(TextField).at(1), '12000');
      await type(find.byType(TextField).at(2), '1.08');
      await capture('$theme-wealth-form', comparison: true);
      Navigator.of(tester.element(find.byType(AppFormSheet).last)).pop();
      await tester.pumpAndSettle();
      final pageView = tester.widget<PageView>(find.byType(PageView).first);
      pageView.controller!.jumpToPage(2);
      await tester.pumpAndSettle();
      if (find.byKey(const ValueKey('asset_reserve')).evaluate().isEmpty) {
        await tester.tap(find.byKey(const ValueKey('section_cash')));
        await tester.pumpAndSettle();
      }
      await capture('$theme-assets-page');
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('asset_reserve')),
          matching: find.byType(PopupMenuButton<Object>),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(AssetConfig.categoryMove));
      await tester.pumpAndSettle();
      await capture('$theme-move-category');
      Navigator.of(tester.element(find.byType(BottomSheet).last)).pop();
      await tester.pumpAndSettle();
      final assetPage = tester.state<AssetsPageState>(find.byType(AssetsPage));
      assetPage.showAddAssetPicker();
      await tester.pumpAndSettle();
      await capture('$theme-asset-picker');
      Navigator.of(tester.element(find.byType(BottomSheet).last)).pop();
      await tester.pumpAndSettle();
      pageView.controller!.jumpToPage(0);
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
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SettingsPage(
            currentCurrency: 'USD',
            onCurrencyChanged: (_) {},
            onSortChanged: (_) {},
            onSortDirectionChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final entry in [(SettingsConfig.openSourceLabel, 'open-source')]) {
        final scroll = find
            .descendant(
              of: find.byType(SettingsPage),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.text(entry.$1),
          250,
          scrollable: scroll,
        );
        await tester.ensureVisible(find.text(entry.$1));
        await tester.pumpAndSettle();
        await tester.tap(find.text(entry.$1));
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget);
        await capture('$theme-${entry.$2}');
        await tester.tap(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.text(AppConfig.btnClose),
          ),
        );
        await tester.pumpAndSettle();
      }
      Navigator.of(tester.element(find.byType(SettingsPage))).pop();
      await tester.pumpAndSettle();
    }
  });
}
