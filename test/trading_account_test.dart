import 'dart:convert';
import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/config/institution.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/dividend_announcement.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/models/stock_search_models.dart';
import 'package:assets/services/backup_service.dart';
import 'package:assets/services/corporate_action_service.dart';
import 'package:assets/services/dividend_announcement_service.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/serde/closed_position.dart';
import 'package:assets/services/serde/converters.dart';
import 'package:assets/services/serde/replicated_document.dart';
import 'package:assets/services/serde/stock_ledger.dart';
import 'package:assets/services/serde/stock_snapshot.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/stock_data_manager.dart';
import 'package:assets/utils/dividend_analysis.dart';
import 'package:assets/utils/stock_calculator.dart';
import 'package:assets/widgets/asset/institution_picker.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/profit_chart.dart';
import 'package:assets/widgets/stock/position_adjustment_sheet.dart';
import 'package:assets/widgets/stock/edit_delete_dialogs.dart';
import 'package:assets/widgets/stock/search_stock_dialog.dart';
import 'package:assets/widgets/stock/stock_card.dart';
import 'package:assets/widgets/stock/stock_header_card.dart';
import 'package:assets/widgets/stock/stock_list_header.dart';
import 'package:assets/widgets/stock/stock_portfolio_page.dart';
import 'package:assets/widgets/stock/trading_account.dart';
import 'package:assets/widgets/stock/trade_entry_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';
import 'support/pro_fixtures.dart';

class _Splits extends CorporateActionService {
  int requests = 0;
  @override
  Future<CorporateActionResult> fetch(
    StockModel stock, {
    bool force = false,
  }) async {
    requests++;
    return const CorporateActionResult([]);
  }
}

class _Dividends extends DividendAnnouncementService {
  int requests = 0;
  @override
  Future<DividendAnnouncementResult> fetch(
    StockModel stock, {
    bool force = false,
  }) async {
    requests++;
    final now = DateTime.now();
    return DividendAnnouncementResult([
      DividendAnnouncement(
        symbol: stock.symbol,
        source: 'Nasdaq',
        sourceUrl: '',
        fetchedAt: now,
        declaredDate: now,
        exDate: now.add(const Duration(days: 30)),
        paymentDate: now.add(const Duration(days: 40)),
        amount: .25,
        currency: 'USD',
      ),
    ], DividendSourceStatus.available);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  setUpAll(() async {
    directory = await initializeTestStorage();
    await SettingsService.setSyncSettings(false);
    await setTestPro();
  });
  tearDownAll(() => directory.deleteSync(recursive: true));
  test('旧账本、同代码跨账户、行情、平仓和备份往返互不串账', () async {
    final legacy = stocksFromJson(stocksToJson([stock()])).single;
    expect(legacy.positionKey, legacy.symbol);
    expect(stocksToJson([legacy]).single, isNot(contains('institutionId')));
    final a = legacy.openIn('FUTU'), b = legacy.openIn('IBKR');
    final holdings = [legacy, a, b];
    final ops = {
      for (final (i, s) in holdings.indexed)
        s.positionKey: [trade(shares: (i + 1) * 10.0)],
    };
    final paid = {
      for (final (i, s) in holdings.indexed)
        s.positionKey: [dividend(shares: (i + 1) * 10.0)],
    };
    expect(StockDataManager.buildSearchResults(holdings), hasLength(1));
    final updated = StockDataManager.applyQuotes(holdings, {
      legacy.secid: StockQuote(
        code: 'TEST',
        name: 'Test',
        currentPrice: 20,
        market: legacy.marketType,
        changePercent: 1,
        currency: 'USD',
      ),
    }, ops);
    expect(updated.map((s) => s.totalValue), [200, 400, 600]);
    final totals = StockCalculator.calculateGlobalDividendOverview(
      updated,
      ops,
      paid,
      'USD',
    );
    expect(totals.totalAfterTaxDividends, 54);
    expect(totals.items.map((s) => s.currentCost), [100, 200, 300]);
    final snapshot = await IcloudStorage.commitStocks(updated, ops, paid);
    final change = OperationRecord(
      date: DateTime(2026, 4, 4),
      type: 'positionAdjustment',
      description: '',
      action: TradeAction.adjust,
      amount: 0,
      shares: 0,
      adjustment: const PositionAdjustment(
        beforeShares: 20,
        beforeCost: 200,
        shares: 20,
        cost: 200,
        referencePrice: 20,
        beforeInstitution: 'FUTU',
        afterInstitution: 'USMART',
      ),
    );
    final edited = await IcloudStorage.commitStocks(
      [
        updated.first,
        updated[1].copyWith(institutionId: 'USMART'),
        updated.last,
      ],
      {
        ...ops,
        a.positionKey: [change, ...ops[a.positionKey]!],
      },
      null,
      base: snapshot,
    );
    expect(edited.stocks[1].positionKey, a.positionKey);
    expect(edited.stocks[1].shares, 20);
    final event = DividendAnnouncement(
      symbol: 'TEST',
      source: 'test',
      sourceUrl: '',
      fetchedAt: DateTime(2026, 5, 1),
      exDate: DateTime(2026, 3, 1),
    );
    expect(
      dividendReferenceShares(
        edited.stocks[1],
        edited.operations[a.positionKey]!,
        event,
        null,
      ),
      20,
    );
    final estimates = {
      event.id: const DividendEstimateOverride(shares: 10),
      event.estimateKey(a.positionId): const DividendEstimateOverride(
        shares: 22,
      ),
    };
    expect(event.estimateIn(estimates, positionId: a.positionId)?.shares, 22);
    expect(event.estimateIn(estimates, positionId: b.positionId), isNull);
    expect(event.estimateIn(estimates)?.shares, 10);
    final sale = OperationRecord(
      date: DateTime(2026, 6, 2),
      action: TradeAction.close,
      type: StockConfig.opSellType,
      description: '',
      amount: 20,
      shares: 30,
    );
    final closed = ClosedPosition(
      stock: updated.last.copyWith(shares: 0, totalValue: 0),
      operations: [sale, ...ops[b.positionKey]!],
      dividends: paid[b.positionKey]!,
    );
    await IcloudStorage.commitStocks(
      edited.stocks.take(2).toList(),
      Map.of(edited.operations)..remove(b.positionKey),
      Map.of(paid)..remove(b.positionKey),
      closed: [closed],
      base: edited,
    );
    final backup = await BackupService.exportAll();
    await IcloudStorage.commitStocks([], {}, {}, closed: []);
    expect(await BackupService.importAll(backup, throwOnError: true), true);
    final restored = await IcloudStorage.loadStockSnapshot();
    expect(restored.stocks.map((s) => s.institutionId), [null, 'USMART']);
    expect(
      restored.operations[a.positionKey]!.first.adjustment!.beforeInstitution,
      'FUTU',
    );
    expect(
      restored.dividends[a.positionKey]!.single.id,
      paid[a.positionKey]!.single.id,
    );
    expect(restored.dividends[legacy.positionKey]!.single.shares, 10);
    expect(restored.closed.single.stock.institutionId, 'IBKR');
    expect(restored.closed.single.dividends.single.shares, 30);
  });
  testWidgets('切换交易账户只筛选列表，顶部保留全部账户总额、盈亏、股息和曲线', (t) async {
    L10n.applyLanguage('zh');
    final legacy = stock(), named = stock().openIn('IBKR');
    await t.runAsync(() async {
      await IcloudStorage.commitStocks(
        [legacy, named],
        {
          for (final s in [legacy, named]) s.positionKey: [trade()],
        },
        {
          legacy.positionKey: [dividend()],
        },
        base: await IcloudStorage.loadStockSnapshot(),
        closed: [],
      );
    });
    final page = GlobalKey<StockPortfolioPageState>();
    final splits = _Splits(), payouts = _Dividends();
    addTearDown(payouts.dispose);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(430, 1450);
    addTearDown(t.view.reset);

    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StockPortfolioPage(
            key: page,
            corporateActionService: splits,
            dividendService: payouts,
          ),
        ),
      ),
    );
    for (var i = 0; i < 1000 && !page.currentState!.isLoaded; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
      await t.pump();
    }
    await t.pumpAndSettle();
    StockHeaderCard summary() =>
        t.widget<StockHeaderCard>(find.byType(StockHeaderCard));
    final all = summary();
    expect(all.totalAssets, 240);
    expect(all.holdingDividends.total, dividend().afterTaxAmount);
    for (final id in ['IBKR', '', null]) {
      t
          .widget<TradingAccountFilter>(find.byType(TradingAccountFilter))
          .onChanged(id);
      await t.pumpAndSettle();
      expect(
        t.widget<StockListHeader>(find.byType(StockListHeader)).stockCount,
        id == null ? 2 : 1,
      );
      final cards = t.widgetList<StockCard>(find.byType(StockCard));
      expect(cards.length, id == null ? 2 : 1);
      for (final card in cards) {
        expect(card.companyActions, hasLength(1));
      }
      expect(splits.requests, 1);
      expect(payouts.requests, 1);
      expect(find.text('全部账户 · 总资产'), findsOneWidget);
      expect(summary().totalAssets, all.totalAssets);
      expect(summary().totalProfit, all.totalProfit);
      expect(summary().todayProfit, all.todayProfit);
      expect(summary().holdingDividends.total, all.holdingDividends.total);
      expect(find.byType(ProfitChartWidget), findsOneWidget);
    }
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 10));
    await drainTestStorage(t);
  });
  testWidgets('更多菜单直接补录或清除证券账户，重复账户可重选，保留原交易和股息', (t) async {
    L10n.applyLanguage('zh');
    // 使用本地报价，避免第二次保存等待无关的网络行情重试。
    final legacy = stock(custom: true), other = legacy.openIn('IBKR');
    final firstTrade = trade(price: 9.123456789), paid = dividend();
    await t.runAsync(() async {
      await IcloudStorage.commitStocks(
        [legacy, other],
        {
          legacy.positionKey: [firstTrade],
          other.positionKey: [trade()],
        },
        {
          legacy.positionKey: [paid],
        },
        base: await IcloudStorage.loadStockSnapshot(),
        closed: [],
      );
    });
    final page = GlobalKey<StockPortfolioPageState>();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: StockPortfolioPage(key: page)),
      ),
    );
    await waitForTestCondition(
      t,
      () => page.currentState!.isLoaded,
      description: '加载原持仓',
    );
    await t.pumpAndSettle();
    final picker = find.byType(InstitutionPicker);
    Future<void> open() async {
      t
          .widgetList<StockCard>(find.byType(StockCard))
          .singleWhere((c) => c.stock.positionKey == legacy.positionKey)
          .onMoreTap(
            t.element(
              find.byWidgetPredicate(
                (w) =>
                    w is StockCard && w.stock.positionKey == legacy.positionKey,
              ),
            ),
          );
      await t.pumpAndSettle();
      await t.tap(find.text('更换账户'));
      await t.pumpAndSettle();
      expect(picker, findsOneWidget);
      expect(find.byType(PositionAdjustmentSheet), findsNothing);
    }

    Finder icon(String id) => find
        .descendant(
          of: picker,
          matching: find.byWidgetPredicate(
            (w) => w is InstitutionIcon && w.item.id == id,
          ),
        )
        .hitTestable()
        .first;
    Future<void> saved() async {
      await waitForTestCondition(
        t,
        () => picker.evaluate().isEmpty,
        description: '保存归属后关闭',
        // 真实文件存储在全量并行回归时可能超过 10 秒；仍按关闭条件等待。
        timeout: const Duration(seconds: 30),
        pumpStep: const Duration(milliseconds: 100),
      );
      await t.pumpAndSettle();
    }

    await open();
    await t.tap(icon('IBKR'));
    await t.pumpAndSettle();
    expect(find.text(duplicatePositionMessage('TEST', 'IBKR')), findsOneWidget);
    expect(
      page.currentState!.operationRecords[legacy.positionKey],
      hasLength(1),
    );
    await t.enterText(
      find.descendant(of: picker, matching: find.byType(TextField)),
      'FUTU',
    );
    await t.pumpAndSettle();
    await t.tap(icon('FUTU'));
    await saved();
    expect(
      page.currentState!.stocks
          .firstWhere((s) => s.positionKey == legacy.positionKey)
          .institutionId,
      'FUTU',
    );
    await open();
    await t.tap(
      find.descendant(
        of: picker,
        matching: find.text(L10n.t('unassignedAccount')),
      ),
    );
    await saved();
    await drainTestStorage(t);
    final snapshot = (await t.runAsync(IcloudStorage.loadStockSnapshot))!;
    final records = snapshot.operations[legacy.positionKey]!;
    expect(records, hasLength(3));
    expect(records.last.id, firstTrade.id);
    expect(records.first.adjustment!.beforeInstitution, 'FUTU');
    expect(records.first.adjustment!.afterInstitution, isNull);
    expect(records.take(2).every((r) => r.adjustment!.accountOnly), isTrue);
    expect(
      StockCalculator.calculateRecordStats(records).netCost,
      firstTrade.amount * firstTrade.shares,
    );
    expect(snapshot.dividends[legacy.positionKey]!.single.id, paid.id);
    expect(snapshot.operations[other.positionKey], hasLength(1));
    expect(
      snapshot.stocks
          .singleWhere((s) => s.positionKey == other.positionKey)
          .institutionId,
      'IBKR',
    );
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 10));
    await drainTestStorage(t);
    await t.runAsync(() async {
      final file = File('${directory.path}/accounts.json');
      expect(
        await BackupService.exportToFile(file.path, throwOnError: true),
        isTrue,
      );
      final data =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      expect(data['version'], 4);
      await IcloudStorage.commitStocks([], {}, {}, closed: []);
      expect(await BackupService.importAll(data, throwOnError: true), isTrue);
      final restored = await IcloudStorage.loadStockSnapshot();
      expect(stocksToJson(restored.stocks), stocksToJson(snapshot.stocks));
      expect(
        recordsToJson(restored.operations),
        recordsToJson(snapshot.operations),
      );
      expect(
        dividendRecordsToJson(restored.dividends),
        dividendRecordsToJson(snapshot.dividends),
      );
    });
  });
  testWidgets('重新添加同代码股票时不覆盖无持仓的旧交易，也不继承其派息', (t) async {
    final oldTrade = trade(), oldDividend = dividend(), buy = trade(shares: 4);
    await t.runAsync(() async {
      await IcloudStorage.commitStocks(
        [],
        {
          'TEST': [oldTrade],
        },
        {
          'TEST': [oldDividend],
        },
        closed: [],
      );
    });
    final page = GlobalKey<StockPortfolioPageState>();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: StockPortfolioPage(key: page)),
      ),
    );
    await waitForTestCondition(
      t,
      () => page.currentState!.isLoaded,
      description: '读取历史分组',
    );
    page.currentState!.showSearchStockDialog();
    await t.pumpAndSettle();
    final search = t.widget<SearchStockDialog>(find.byType(SearchStockDialog));
    final completed = Future<void>.sync(
      () => search.onStockAdded(stock(custom: true), buy),
    );
    await waitForTestCondition(
      t,
      () => page.currentState!.stocks.isNotEmpty,
      description: '重新开仓',
      ioStep: const Duration(milliseconds: 1),
    );
    await completed;
    final restored = (await t.runAsync(IcloudStorage.loadStockSnapshot))!;
    final opened = restored.stocks.single;
    expect(opened.positionKey, isNot('TEST'));
    expect(opened.institutionId, isNull);
    expect(opened.shares, 4);
    expect(restored.operations[opened.positionKey]!.single.id, buy.id);
    expect(restored.dividends[opened.positionKey], isNull);
    expect(restored.operations['TEST']!.single.id, oldTrade.id);
    expect(restored.dividends['TEST']!.single.id, oldDividend.id);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 10));
    await drainTestStorage(t);
  });
  test('同一账户和未指定账户各限一份持仓', () {
    for (final id in ['FUTU', null]) {
      final a = stock().openIn(id), b = stock().openIn(id, separate: true);
      expect(positionExists([a], a.symbol, id), isTrue);
      expect(positionExists([a], a.symbol, 'USMART'), isFalse);
      expect(
        () => StockLedger.validate(StockSnapshot([a, b], {}, {}).entities),
        throwsA(isA<StockTradeConflictException>()),
      );
    }
  });
  testWidgets('校正只改账户也可保存，已有同股则禁止，清除不改股数成本', (t) async {
    L10n.applyLanguage('zh');
    final first = stock().openIn('IBKR'), second = stock().openIn('FUTU');
    String? selected = 'IBKR';
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PositionAdjustmentSheet(
            stock: first,
            holdings: [first, second],
            initialCost: 123.123456789,
            onSave: (q, c, id) async {
              expect(q, 10);
              expect(c, 123.123456789);
              selected = id;
            },
          ),
        ),
      ),
    );
    final field = find.byType(InstitutionField);
    final save = find.byKey(const ValueKey('position-save'));
    void choose(String? id) => t.widget<InstitutionField>(field).onChanged(id);
    choose('FUTU');
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(save).onPressed, isNull);
    choose('USMART');
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(save).onPressed, isNotNull);
    expect(find.text(Institution.label('IBKR')), findsOneWidget);
    choose(null);
    await t.pumpAndSettle();
    await t.tap(save);
    await t.pumpAndSettle();
    expect(selected, isNull);
  });
  testWidgets('开仓可按机构区分相同代码', (t) async {
    final holdings = [stock(), stock().openIn('FUTU')];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TradeEntrySheet(
            stock: stock(shares: 0),
            mode: TradeEntryMode.open,
            holdings: holdings,
          ),
        ),
      ),
    );
    final field = find.byType(InstitutionField);
    for (final id in [null, 'FUTU', 'IBKR']) {
      t.widget<InstitutionField>(field).onChanged(id);
      await t.pumpAndSettle();
      expect(
        t
            .widget<TradingAccountField>(find.byType(TradingAccountField))
            .duplicate,
        id != 'IBKR',
      );
    }
  });
  testWidgets('31 种语言窄屏账户、长名称、市场筛选和持仓卡片布局', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 960);
    addTearDown(() {
      t.view.resetDevicePixelRatio();
      t.view.resetPhysicalSize();
      L10n.applyLanguage('zh');
    });
    final s = stock(custom: true).openIn('IBKR');
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      await t.pumpWidget(
        MaterialApp(
          locale: L10n.currentLocale,
          supportedLocales: L10n.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: AppTheme.data(Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  StockListHeader(
                    accountFilter: TradingAccountFilter(
                      value: 'IBKR',
                      holdings: [s, stock()],
                      onChanged: (_) {},
                    ),
                    onHistory: () {},
                    sortColumn: '',
                    sortAscending: false,
                    onColumnTap: (_) {},
                    filterMarket: null,
                    onMarketChanged: (_) {},
                    heldMarkets: {s.marketType},
                  ),
                  StockCard(
                    stock: s,
                    isExpanded: false,
                    onExpandTap: () {},
                    onRecordTap: (_) {},
                    onAdd: () {},
                    onReduce: () {},
                    onDividend: () {},
                    onMoreTap: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: lang);
      expect(find.text(L10n.t('tradingAccount')), findsNothing, reason: lang);
      expect(
        find.byType(TradingAccountFilter).hitTestable(),
        findsOneWidget,
        reason: lang,
      );
      expect(
        find.byKey(const ValueKey('closed-positions')).hitTestable(),
        findsOneWidget,
        reason: lang,
      );
      await t.pumpWidget(
        MaterialApp(
          locale: L10n.currentLocale,
          supportedLocales: L10n.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: AppTheme.data(Brightness.light),
          home: Scaffold(
            body: MoreOptionsDialog(
              stock: s,
              onAdjust: () {},
              onChangeAccount: () {},
              onDelete: () {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text(L10n.t('opChangeAssignedAccount')), findsOneWidget);
      expect(t.takeException(), isNull, reason: lang);
    }
  });
}
