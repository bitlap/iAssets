import 'package:assets/widgets/dividend/dividend_receipt_card.dart';
import 'package:assets/widgets/analysis/analysis_tabs.dart';
import 'package:assets/widgets/analysis/income_filters.dart';
import 'package:assets/widgets/common/portfolio_panes.dart';
import 'package:assets/widgets/common/app_filter_dropdown.dart';

import '../test/support/material_finders.dart';

import 'package:assets/widgets/common/app_popup_menu.dart';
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
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/services/demo/demo_portfolio.dart';
import 'package:assets/widgets/common/demo_scope.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/deposit_reminders.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/stock/stock_portfolio_page.dart';
import 'package:assets/widgets/stock/stock_card.dart';
import 'package:assets/widgets/stock/edit_delete_dialogs.dart';
import 'package:assets/widgets/stock/trade_entry_sheet.dart';
import 'package:assets/widgets/asset/asset_activity_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('采集黑白主题的真实表单与操作记录', (tester) async {
    // 布局采集不测试系统授权，避免通知提示覆盖原生截图。
    // 只替换测试宿主的提醒通道，生产授权流程保持原样。
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      DepositReminders.channel,
      (call) async => switch (call.method) {
        'authorized' || 'request' => false,
        _ => null,
      },
    );
    addTearDown(() {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        DepositReminders.channel,
        null,
      );
    });
    // 仅在专用 UI Review 模拟器运行：此处会写入示例记录。
    final directory = await getApplicationDocumentsDirectory();
    binding.testTextInput.register();
    await SettingsService.setSyncSettings(false);
    await SettingsService.setPreferredLanguage('zh');
    await SettingsService.setDefaultCurrency('USD');
    await SettingsService.setDefaultFeeType(SettingsService.feeTypeFixed);
    await SettingsService.setDefaultFeeValue(1);
    await File('${directory.path}/exchange_rates.json')
        .writeAsString(jsonEncode({'USD': 1, 'CNY': 7, 'HKD': 8, 'EUR': .93}));
    L10n.applyLanguage(L10n.langZh);
    final demo = DemoPortfolio(DateTime.now());
    addTearDown(demo.crypto.dispose);
    final snapshot = await demo.loadStockSnapshot();
    final stock = snapshot.stocks.first;
    final trades = snapshot.operations[stock.symbol]!;
    final closed = snapshot.closed.first;
    final assets = await demo.loadAssets();
    final cash = assets.whereType<CashAccount>().firstWhere(
      (a) => a.currency == 'CNY',
    );
    final renewed = assets.whereType<TimeDeposit>().firstWhere(
      (a) => a.autoRenew && a.currency == 'CNY',
    );
    final wealth = assets.whereType<WealthProduct>().firstWhere(
      (a) => a.currency == 'CNY',
    );
    await tester.pumpWidget(
      DemoScope(portfolio: demo, child: const app.MyApp()),
    );
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 30),
    );
    // iPad 右栏还有搜索框，表单输入和只读断言仅检查最上层弹窗。
    Finder fields() => find.descendant(
      of: find.byType(BottomSheet).last,
      matching: find.byType(TextField),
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
      // 使用文件握手保留稳定画面；新 Flutter 不保证向 drive 转发 debugPrint。
      if (const bool.fromEnvironment('IASSETS_NATIVE_CAPTURE')) {
        const bottomBar = bool.fromEnvironment('IASSETS_BOTTOM_BAR_CAPTURE');
        final prefix = bottomBar ? 'bottom-bar-ack-' : 'ui-capture-ack-';
        final ack = File('${directory.path}/$prefix$name');
        if (await ack.exists()) await ack.delete();
        final request = File('${directory.path}/ui-capture-request.json');
        await request.writeAsString(
          jsonEncode({'name': name, 'bottomBar': bottomBar}),
          flush: true,
        );
        final deadline = DateTime.now().add(const Duration(seconds: 45));
        while (!await ack.exists() && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        expect(await ack.exists(), isTrue, reason: '截图确认超时：$name');
        await ack.delete();
        await request.delete();
      } else {
        await Future<void>.delayed(const Duration(seconds: 1));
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
          // 最右端按住状态用于核对横栏背景不能侵入添加按钮默认区域（选中胶囊不受此限）。
          final target = tester.getCenter(tab(3));
          await gesture.moveTo(target);
          await capture('$theme-bottom-sliding');
          await gesture.up();
          await capture('$theme-bottom-released');
          final add = await press(tester.getCenter(findTooltip(labels.last)));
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
          stock: closed.stock,
          operationRecords: closed.operations,
          dividendRecords: closed.dividends,
        ),
      );
      await capture('$theme-stock-records');
      for (final action in [
        StockConfig.opOpenPosition,
        StockConfig.opClosePosition,
      ]) {
        final card = find.text('$action ${closed.stock.symbol}');
        await tester.ensureVisible(card);
        await tester.tap(card);
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(fields(), findsNothing);
      }
      await tester.tap(find.byIcon(Icons.close).last);
      await tester.pumpAndSettle();
      await sheet(
        RecordsDialog(
          stock: stock,
          kind: StockRecordKind.dividends,
          operationRecords: trades,
          dividendRecords: snapshot.dividends[stock.symbol]!,
        ),
      );
      await capture('$theme-stock-dividends');
      await tester.tap(
        find
            .descendant(
              of: find.byType(DividendRecordsTab),
              matching: find.byType(InkWell),
            )
            .at(1),
      );
      await tester.pumpAndSettle();
      await type(fields().at(0), '0.30');
      await type(fields().at(1), '80');
      await capture('$theme-dividend-edit');
      final taxField = find.byType(AppFilterDropdown<double>);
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
      final firstCard = find.byType(StockCard).first;
      final card = tester.widget<StockCard>(firstCard);
      if (!card.isExpanded) card.onExpandTap();
      await tester.pumpAndSettle();
      for (final (label, name, menu) in [
        (StockConfig.stockRecord, 'stock-records-menu', StockRecordsMenu),
        (StockConfig.stockMore, 'stock-more', MoreOptionsDialog),
      ]) {
        final trigger = find.descendant(
          of: firstCard,
          matching: find.text(label),
        );
        // 平板只滚动股票所在的分栏，避免横向主导航也被滚动。
        await Scrollable.of(
          tester.element(trigger),
          axis: Axis.vertical,
        ).position.ensureVisible(tester.renderObject(trigger));
        await tester.pumpAndSettle();
        await tester.tap(trigger);
        await tester.pumpAndSettle();
        expect(find.byType(menu), findsOneWidget);
        await capture('$theme-$name');
        Navigator.of(tester.element(find.byType(menu))).pop();
        await tester.pumpAndSettle();
      }
      if (!card.isExpanded) card.onExpandTap();
      await tester.pumpAndSettle();
      showCustomStockSheet(
        context,
        initialCurrency: 'USD',
        existingSymbols: snapshot.operations.keys.toSet(),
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
      await type(fields().at(1), '10');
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
      await type(fields().at(1), '10');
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
      await type(fields().at(1), '20');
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
      await type(fields().at(0), '0.25');
      await type(fields().at(1), '80');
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
        assetCount: assets.length,
      );
      await tester.pumpAndSettle();
      await type(fields().at(1), '20000');
      await capture('$theme-cash-form');
      Navigator.of(tester.element(find.byType(AppFormSheet).last)).pop();
      await tester.pumpAndSettle();
      showTimeDepositDialog(
        context,
        td: renewed,
        defaultCurrency: 'CNY',
        assetCount: assets.length,
      );
      await tester.pumpAndSettle();
      await type(fields().at(1), '53000');
      await type(fields().at(2), '2');
      await capture('$theme-deposit-form');
      await capture('$theme-deposit-comparison', comparison: true);
      Navigator.of(tester.element(find.byType(AppFormSheet).last)).pop();
      await tester.pumpAndSettle();
      showWealthProductDialog(
        context,
        wp: wealth,
        defaultCurrency: 'CNY',
        assetCount: assets.length,
      );
      await tester.pumpAndSettle();
      await type(fields().at(1), '12000');
      await type(fields().at(2), '1.08');
      await capture('$theme-wealth-form', comparison: true);
      Navigator.of(tester.element(find.byType(AppFormSheet).last)).pop();
      await tester.pumpAndSettle();
      final pageView = tester.widget<PageView>(find.byType(PageView).first);
      pageView.controller!.jumpToPage(3);
      await tester.pumpAndSettle();
      if (find.byKey(ValueKey('asset_${cash.id}')).evaluate().isEmpty) {
        await tester.tap(find.byKey(const ValueKey('section_cash')));
        await tester.pumpAndSettle();
      }
      await capture('$theme-assets-page');
      await tester.tap(
        find.descendant(
          of: find.byKey(ValueKey('asset_${cash.id}')),
          matching: find.byType(AppPopupMenuButton<Object>),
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
      pageView.controller!.jumpToPage(1);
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
      await tester.tap(find.byType(AssetActivityCard).first);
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
      tester
          .widget<FloatingBottomBar>(find.byType(FloatingBottomBar))
          .onSelected(0);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(AnalysisTab, L10n.t('analysisAnnual')),
      );
      await tester.pumpAndSettle();
      // 上个主题采集过明细后可能保留纵向位置，先回到筛选栏再切换来源。
      for (final view in tester.stateList<ScrollableState>(
        find.byWidgetPredicate(
          (w) =>
              w is Scrollable &&
              axisDirectionToAxis(w.axisDirection) == Axis.vertical,
        ),
      )) {
        view.position.jumpTo(0);
      }
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('annual-filters')));
      await tester.pumpAndSettle();
      tester
          .widget<AppFilterDropdown<IncomeSource>>(
            find.byKey(const ValueKey('annual-source')),
          )
          .onChanged(IncomeSource.dividend);
      await tester.pumpAndSettle();
      await capture('$theme-annual-dividends');
      final pane = tester.widget<PortfolioPanes>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('annual-year')),
              matching: find.byType(PortfolioPanes),
            )
            .first,
      );
      final scroll = tester
          .stateList<ScrollableState>(
            find.descendant(
              of: find.byWidget(pane),
              matching: find.byWidgetPredicate(
                (w) =>
                    w is Scrollable &&
                    axisDirectionToAxis(w.axisDirection) == Axis.vertical,
              ),
            ),
          )
          .last;
      final receipts = find.byType(DividendReceiptCard).first;
      for (var i = 0; i < 30 && receipts.evaluate().isEmpty; i++) {
        final position = scroll.position;
        position.jumpTo(
          (position.pixels + 220).clamp(
            position.minScrollExtent,
            position.maxScrollExtent,
          ),
        );
        await tester.pumpAndSettle();
      }
      expect(receipts, findsOneWidget);
      revealVertically(tester.element(receipts));
      await tester.pumpAndSettle();
      await capture('$theme-annual-dividend-groups', preserveScroll: true);
      await tester.tap(
        find.descendant(of: receipts, matching: find.byType(InkWell)).first,
      );
      await tester.pumpAndSettle();
      revealVertically(tester.element(receipts));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('analysisAfterTaxReceived')), findsWidgets);
      await capture('$theme-annual-dividend-receipts', preserveScroll: true);
      tester
          .widget<FloatingBottomBar>(find.byType(FloatingBottomBar))
          .onSelected(1);
      await tester.pumpAndSettle();
    }
  });
}
