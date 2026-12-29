import 'package:assets/widgets/common/data_load_status.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/widgets/common/portfolio_panes.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/utils/exchange_session.dart';

import 'dart:async';
import 'dart:io';

import 'package:assets/models/corporate_action.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/models/stock_search_models.dart';
import 'package:assets/services/corporate_action_service.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/overview_refresh.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/stock_quote_service.dart';
import 'package:assets/widgets/stock/stock_portfolio_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/core_fixtures.dart';

class _PendingNews extends ResearchDesk {
  final pending = Completer<void>();
  int checks = 0;
  @override
  Future<void> checkStockNews() {
    checks++;
    return pending.future;
  }
}

class _Quotes implements StockQuoteService {
  double price = 13;
  double? previousClose;
  bool returnsCached = false;
  bool fails = false;
  final forced = <bool>[];
  DateTime? time;
  Map<String, StockQuote> cached = {};
  @override
  Future<Map<String, StockQuote?>> getStockQuotesBatch(
    List<StockSearchResult> stocks, {
    bool force = false,
    bool forSampling = false,
    void Function(String secid)? onTimeout,
  }) async {
    forced.add(force);
    if (fails) {
      onTimeout?.call(stocks.first.secid);
      return {};
    }
    if (!returnsCached) time = DateTime.now();
    // A fresh request outside market hours still returns the last regular trade.
    final close = StockSession.at('America/New_York', time!).close;
    final tradeTime = time!.isAfter(close) ? close : time;
    final result = {
      for (final s in stocks)
        s.secid: StockQuote(
          code: s.code,
          name: s.name,
          currentPrice: price,
          previousClose: previousClose,
          marketTime: previousClose == null ? null : tradeTime,
          fromProvider: previousClose != null,
          changePercent: 1,
          market: s.market,
          currency: 'USD',
        ),
    };
    if (!returnsCached) cached = result;
    return result;
  }

  @override
  DateTime? requestedAt(String secid) => time;
  @override
  StockQuote? getCachedQuote(String secid) => cached[secid];
}

class _Actions extends CorporateActionService {
  final pending = Completer<CorporateActionResult>();
  @override
  Future<CorporateActionResult> fetch(StockModel stock, {bool force = false}) =>
      pending.future;
}

Future<void> _wait(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 1000 && !ready(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump();
  }
  expect(ready(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  setUpAll(() async => directory = await initializeTestStorage());
  tearDownAll(() => directory.delete(recursive: true));
  setUp(() async {
    await SettingsService.setSyncSettings(false);
    await IcloudStorage.importProfitHistory({
      'daily': [],
      'intraday': [],
      'baselines': [],
    });
    await IcloudStorage.saveStocks(
      [stock()],
      {
        'TEST': [trade()],
      },
      {},
    );
  });

  testWidgets(
    '股票下拉刷新不等待资讯，普通行情刷新不触发资讯',
    (tester) async {
      final desk = _PendingNews();
      final actions = _Actions()..pending.complete(CorporateActionResult([]));
      final key = GlobalKey<StockPortfolioPageState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StockPortfolioPage(
              key: key,
              quoteService: _Quotes(),
              corporateActionService: actions,
              researchDesk: desk,
            ),
          ),
        ),
      );
      await _wait(tester, () => key.currentState?.isLoaded == true);
      final pull = tester
          .widget<PortfolioPanes>(find.byType(PortfolioPanes).first)
          .onRefresh;
      for (final refresh in [key.currentState!.refreshData, pull]) {
        var done = false;
        await tester.runAsync(() async {
          unawaited(refresh().whenComplete(() => done = true));
        });
        await _wait(tester, () => done);
        expect(desk.checks, refresh == pull ? 1 : 0);
      }
      expect(desk.pending.isCompleted, isFalse);
      desk.pending.complete();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets('行情超时立即结束刷新，不等公司行动，不采样', (tester) async {
    final actions = _Actions();
    final quotes = _Quotes()..fails = true;
    final key = GlobalKey<StockPortfolioPageState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StockPortfolioPage(
            key: key,
            quoteService: quotes,
            researchDesk: _PendingNews()..pending.complete(),
            corporateActionService: actions,
          ),
        ),
      ),
    );
    await _wait(tester, () => key.currentState?.isLoaded == true);

    final pull = tester
        .widget<PortfolioPanes>(find.byType(PortfolioPanes).first)
        .onRefresh;
    var done = false;
    await tester.runAsync(() async {
      unawaited(pull().whenComplete(() => done = true));
    });
    await _wait(tester, () => done);
    expect(find.byType(DataLoadStatus), findsNothing);
    expect(actions.pending.isCompleted, isFalse);
    await tester.runAsync(() async {
      expect((await IcloudStorage.loadLocalTodayProfit()).points, isEmpty);
    });
    actions.pending.complete(CorporateActionResult([]));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('权益未返回时股票独立采样，切回股票复用总览请求，加密货币失败不回滚', (tester) async {
    final actions = _Actions();
    final quotes = _Quotes()..previousClose = 12;
    final key = GlobalKey<StockPortfolioPageState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StockPortfolioPage(
            key: key,
            quoteService: quotes,
            researchDesk: _PendingNews()..pending.complete(),
            corporateActionService: actions,
          ),
        ),
      ),
    );
    await _wait(tester, () => key.currentState?.isLoaded == true);

    final pull = tester
        .widget<PortfolioPanes>(find.byType(PortfolioPanes).first)
        .onRefresh;

    final access = Completer<bool>();
    final crypto = Completer<bool>();
    var requestedCrypto = false;
    var pulled = false;
    late Future<OverviewInputFailure?> overview;
    await tester.runAsync(() async {
      overview = refreshOverviewInputs(
        refreshStocks: () => key.currentState!.refreshForOverview(
          force: true,
          reuseFresh: false,
        ),
        resolveAccess: () => access.future,
        includeCrypto: () => true,
        refreshCrypto: () {
          requestedCrypto = true;
          return crypto.future;
        },
      );
      unawaited(pull().whenComplete(() => pulled = true));
    });
    await _wait(
      tester,
      () => pulled && key.currentState!.stocks.single.currentPrice == 13,
    );
    expect(quotes.forced, hasLength(1));
    actions.pending.complete(CorporateActionResult([]));
    await _wait(tester, () => key.currentState!.todayProfit == 10);
    expect(requestedCrypto, isFalse);
    await tester.runAsync(() async {
      expect((await IcloudStorage.loadLocalTodayProfit()).points.length, 1);
    });
    access.complete(true);
    await _wait(tester, () => requestedCrypto);
    crypto.complete(false);
    await tester.runAsync(() async {
      expect(await overview, OverviewInputFailure.cryptoUnavailable);
      expect((await IcloudStorage.loadLocalTodayProfit()).points.length, 1);
    });
    expect(key.currentState!.todayProfit, 10);
    expect(quotes.forced, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('下拉刷新先显示行情，通过公司行动核验后只采样一次', (tester) async {
    final actions = _Actions();
    final quotes = _Quotes()..previousClose = 12;
    final key = GlobalKey<StockPortfolioPageState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StockPortfolioPage(
            key: key,
            quoteService: quotes,
            researchDesk: _PendingNews()..pending.complete(),
            corporateActionService: actions,
          ),
        ),
      ),
    );
    await _wait(tester, () => key.currentState?.isLoaded == true);

    final pull = tester
        .widget<PortfolioPanes>(find.byType(PortfolioPanes).first)
        .onRefresh;
    var done = false;
    await tester.runAsync(() async {
      unawaited(pull().whenComplete(() => done = true));
    });
    await _wait(
      tester,
      () => done && key.currentState!.stocks.single.currentPrice == 13,
    );
    await tester.pump();
    expect(find.byType(DataLoadStatus), findsNothing);
    await tester.runAsync(() async {
      expect((await IcloudStorage.loadLocalTodayProfit()).points, isEmpty);
    });
    late Future<bool> overview;
    await tester.runAsync(() async {
      overview = key.currentState!.refreshForOverview(
        force: true,
        reuseFresh: false,
      );
    });
    await pull();
    expect(quotes.forced, hasLength(1));
    actions.pending.complete(CorporateActionResult([]));
    await _wait(tester, () => key.currentState!.todayProfit == 10);
    await tester.runAsync(() async {
      expect(await overview, isTrue);
      expect(quotes.forced, hasLength(1));
      expect((await IcloudStorage.loadLocalTodayProfit()).points.length, 1);
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('缓存和失败刷新都不会推进今日盈亏或曲线', (tester) async {
    final actions = _Actions()..pending.complete(CorporateActionResult([]));
    final quotes = _Quotes()..previousClose = 12;
    final key = GlobalKey<StockPortfolioPageState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StockPortfolioPage(
            key: key,
            quoteService: quotes,
            corporateActionService: actions,
          ),
        ),
      ),
    );
    await _wait(tester, () => key.currentState?.isLoaded == true);

    Future<bool> refresh() async {
      var done = false;
      late Future<bool> result;
      await tester.runAsync(() async {
        result = key.currentState!.refreshQuotes().whenComplete(
          () => done = true,
        );
      });
      await _wait(tester, () => done);
      return (await tester.runAsync(() => result))!;
    }

    expect(await refresh(), isTrue);
    expect(key.currentState!.todayProfit, 10);
    expect(key.currentState!.todayProfitPercent, closeTo(100 / 12, .00001));
    quotes.returnsCached = true;
    quotes.price = 16;
    expect(await refresh(), isFalse);
    expect(key.currentState!.stocks.single.currentPrice, 16);
    expect(key.currentState!.todayProfit, 10);

    expect(key.currentState!.quoteRefreshFailed, isFalse);
    quotes.fails = true;
    expect(await refresh(), isFalse);
    expect(key.currentState!.stocks.single.currentPrice, 16);
    expect(key.currentState!.todayProfit, 10);
    expect(
      key.currentState!.valuationIssue,
      contains(L10n.t('quoteUnavailable')),
    );
    expect(key.currentState!.valuationIssue, contains('TEST'));
    expect(key.currentState!.quoteTimedOut, isTrue);
    expect(find.textContaining(L10n.t('operationTimeout')), findsOneWidget);
    await tester.runAsync(() async {
      final series = await IcloudStorage.loadLocalTodayProfit();
      expect(series.baseline, 0);
      expect(series.points.map((point) => point.totalProfit), [10]);
    });

    quotes.returnsCached = false;
    quotes.fails = false;
    quotes.price = 14;
    expect(await refresh(), isTrue);
    expect(key.currentState!.todayProfit, 20);
    expect(find.textContaining(L10n.t('operationTimeout')), findsNothing);
    await tester.runAsync(() async {
      final series = await IcloudStorage.loadLocalTodayProfit();
      expect(series.points.map((point) => point.totalProfit), [10, 20]);
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  for (final actionState in ['complete', 'split', 'partial']) {
    final dueSplit = actionState == 'split';
    final partial = actionState == 'partial';
    final blocksSample = dueSplit || partial;
    final title = switch (actionState) {
      'split' => 'unconfirmed split still prevents a new baseline',
      'partial' =>
        'partial company action response cannot establish a baseline',
      _ => 'manual quote refresh records local samples without a yesterday reference',
    };
    testWidgets(title, (tester) async {
      final actions = _Actions();
      final quotes = _Quotes();
      final key = GlobalKey<StockPortfolioPageState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StockPortfolioPage(
              key: key,
              quoteService: quotes,
              corporateActionService: actions,
            ),
          ),
        ),
      );
      await _wait(tester, () => key.currentState?.isLoaded == true);
      var done = false;
      late Future<void> refresh;
      await tester.runAsync(() async {
        refresh = key.currentState!.refreshData().whenComplete(
          () => done = true,
        );
      });
      await _wait(
        tester,
        () =>
            quotes.forced.isNotEmpty &&
            key.currentState!.stocks.single.currentPrice == 13,
      );
      expect(done, isFalse);
      expect(find.byType(DataLoadStatus), findsOneWidget);
      await tester.runAsync(() async {
        expect((await IcloudStorage.loadLocalTodayProfit()).baseline, isNull);
      });
      Future<void>? queued;
      var queuedDone = false;
      if (!blocksSample) {
        quotes.price = 14;
        await tester.runAsync(() async {
          queued = key.currentState!.refreshData().whenComplete(
            () => queuedDone = true,
          );
        });
        expect(quotes.forced.length, 1);
        expect(queuedDone, isFalse);
      }
      actions.pending.complete(
        CorporateActionResult(
          dueSplit
              ? [
                  CorporateAction(
                    security: stock().securityKey,
                    day: '2026-06-01',
                    zone: 'America/New_York',
                    numerator: 2,
                    denominator: 1,
                    source: 'fixture',
                    sourceUrl: 'https://example.com/split',
                  ),
                ]
              : [],
          partial: partial,
        ),
      );
      await _wait(tester, () => done && (blocksSample || queuedDone));
      await tester.runAsync(() => refresh);
      await tester.pump();
      expect(find.byType(DataLoadStatus), findsNothing);
      expect(quotes.forced, everyElement(isTrue));
      if (blocksSample) {
        await tester.runAsync(() async {
          expect((await IcloudStorage.loadLocalTodayProfit()).baseline, isNull);
        });
      } else {
        await tester.runAsync(() async {
          expect((await IcloudStorage.loadLocalTodayProfit()).baseline, isNull);
        });
        await tester.runAsync(() => queued!);
        expect(key.currentState!.todayProfit, 0);
        await tester.runAsync(() async {
          final series = await IcloudStorage.loadLocalTodayProfit();
          expect(series.baseline, isNull);
          expect(series.points.map((point) => point.totalProfit), [30, 40]);
        });
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }
}
