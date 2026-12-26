import 'package:assets/services/corporate_action_service.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;

import 'dart:convert';
import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/models/stock_search_models.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/sample_write_result.dart';
import 'package:assets/services/serde/closed_position.dart';
import 'package:assets/services/stock_quote_service.dart';
import 'package:assets/task/profit_task.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/core_fixtures.dart';

class QuoteStub implements StockQuoteService {
  QuoteStub({this.marketTime});
  final DateTime? marketTime;
  @override
  Future<Map<String, StockQuote?>> getStockQuotesBatch(
    List<StockSearchResult> stocks, {
    bool force = false,
    bool forSampling = false,
    void Function(String secid)? onTimeout,
  }) async => {
    '105.TEST': StockQuote(
      code: 'TEST',
      marketTime: marketTime,
      name: 'Test',
      currentPrice: 230,
      changePercent: 0,
      market: '美股',
      currency: 'USD',
    ),
  };
  @override
  DateTime? requestedAt(String secid) => null;

  @override
  StockQuote? getCachedQuote(String secid) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  setUpAll(() async => directory = await initializeTestStorage());
  tearDownAll(() => directory.deleteSync(recursive: true));
  test('后台可使用本轮已核验汇率采样非美元余额', () async {
    await IcloudStorage.saveStocks([], {}, {});
    await IcloudStorage.saveAssets([
      CashAccount(id: 'cash', currency: 'HKD', balance: 800),
    ]);
    await http.runWithClient(
      () async {
        final result = await updateBackgroundProfit(
          loadOverviewCrypto: () async =>
              (usd: 0.0, included: false, coverage: null),
        );
        expect(result.overview, SampleWriteResult.written);
        expect((await IcloudStorage.portfolioDays()).single.total('USD'), 100);
      },
      () => MockClient(
        (request) async => http.Response(
          jsonEncode({
            'result': 'success',
            'rates': {'USD': 1, 'HKD': 8},
            'time_last_update_unix':
                DateTime.now().millisecondsSinceEpoch ~/ 1000,
          }),
          200,
        ),
      ),
    );
    await IcloudStorage.restorePortfolio([]);
  });

  test('后台任务按新股数计算行情收益，但不把校正差额写入收益快照', () async {
    final correction = OperationRecord(
      date: DateTime.utc(2026, 2),
      type: 'positionAdjustment',
      description: '',
      action: TradeAction.adjust,
      amount: 0,
      shares: 0,
      adjustment: const PositionAdjustment(
        beforeShares: 10,
        beforeCost: 2000,
        shares: 12,
        cost: 2340,
        referencePrice: 225,
      ),
    );
    await IcloudStorage.saveStocks(
      [stock(price: 225)],
      {
        'TEST': [correction, trade(price: 200)],
      },
      {},
    );
    final actions = CorporateActionService(
      client: MockClient(
        (request) async => http.Response(
          jsonEncode(
            request.url.host == 'api.nasdaq.com'
                ? {
                    'data': {'rows': []},
                  }
                : {
                    'chart': {
                      'result': [
                        {
                          'meta': {
                            'symbol': 'TEST',
                            'exchangeTimezoneName': 'America/New_York',
                          },
                        },
                      ],
                      'error': null,
                    },
                  },
          ),
          200,
        ),
      ),
    );
    addTearDown(actions.dispose);
    final now = DateTime.utc(2026, 12, 28, 15);
    await IcloudStorage.importProfitHistory({
      'daily': [],
      'intraday': [
        ProfitSnapshot(
          time: DateTime(
            now.toLocal().year,
            now.toLocal().month,
            now.toLocal().day - 1,
            23,
            50,
          ),
          totalProfit: 250,
          localDaySample: true,
        ).toJson(),
      ],
      'baselines': [],
    });
    final result = await updateBackgroundProfit(
      quoteService: QuoteStub(marketTime: now),
      corporateActionService: actions,
      clock: () => now,
      writeOverview: false,
    );
    expect(result.stocks, SampleWriteResult.written);
    final snapshots = await IcloudStorage.loadIntradayProfitHistory(
      targetCurrency: AppConfig.defaultCurrency,
    );
    // 原收益250 + 校正后的12股每股上涨5 = 310，而非账面持仓盈亏420。
    expect(snapshots.last.totalProfit, 310);
  });

  test('后台总览支持无股票账户，并保留加密货币刷新失败前的快照', () async {
    await IcloudStorage.saveStocks([], {}, {});
    Future<void> saveBalance(double balance) => IcloudStorage.saveAssets([
      CashAccount(id: 'cash', currency: 'USD', balance: balance),
    ]);

    await saveBalance(100);
    await updateBackgroundProfit(
      loadOverviewCrypto: () async =>
          (usd: 30.0, included: true, coverage: null),
    );
    final initial = (await IcloudStorage.portfolioDays()).single;
    expect(initial.total('USD'), 130);
    expect(initial.total('USD', includeCrypto: false), 100);

    await saveBalance(150);
    await updateBackgroundProfit(loadOverviewCrypto: () async => null);
    final afterFailure = (await IcloudStorage.portfolioDays()).single;
    expect(afterFailure.toJson(), initial.toJson());

    await updateBackgroundProfit(
      loadOverviewCrypto: () async =>
          (usd: 0.0, included: false, coverage: null),
    );
    final free = (await IcloudStorage.portfolioDaysForDisplay(false)).single;
    expect(free.total('USD'), 150);
    expect(free.cryptoIncluded, isFalse);

    // An imported holding without its operations cannot be treated as zero.
    await IcloudStorage.saveStocks([stock(symbol: 'MISSING')], {}, {});
    await saveBalance(175);
    await updateBackgroundProfit(
      loadOverviewCrypto: () async =>
          (usd: 0.0, included: false, coverage: null),
    );
    expect(
      (await IcloudStorage.portfolioDaysForDisplay(false)).single.toJson(),
      free.toJson(),
    );
  });

  test('后台仅对临时缺数重试一次，并跳过已写成功的曲线', () async {
    var calls = 0;
    final result = await runBackgroundSampling((prior) async {
      calls++;
      if (prior == null) {
        return (
          stocks: SampleWriteResult.written,
          overview: SampleWriteResult.skippedIncomplete,
          stockSkip: null,
          overviewSkip: SamplingSkip.cryptoUnavailable,
        );
      }
      expect(prior.stocks.accepted, isTrue);
      return (
        stocks: SampleWriteResult.deduplicated,
        overview: SampleWriteResult.written,
        stockSkip: null,
        overviewSkip: null,
      );
    }, retryDelay: Duration.zero);
    expect(calls, 2);
    expect(result.stocks, SampleWriteResult.written);
    expect(result.overview, SampleWriteResult.written);

    for (final reason in [
      SamplingSkip.cloudOrRevision,
      SamplingSkip.missingPositions,
      SamplingSkip.companyActionReview,
      SamplingSkip.cryptoAccess,
    ]) {
      calls = 0;
      await runBackgroundSampling((prior) async {
        calls++;
        return (
          stocks: SampleWriteResult.skippedIncomplete,
          overview: SampleWriteResult.skippedIncomplete,
          stockSkip: reason,
          overviewSkip: reason,
        );
      }, retryDelay: Duration.zero);
      expect(calls, 1);
    }
  });

  test('后台不会跨本地午夜重试', () async {
    var now = DateTime(2026, 12, 26, 23, 59, 59);
    var calls = 0;
    await runBackgroundSampling(
      (prior) async {
        calls++;
        now = now.add(const Duration(seconds: 2));
        return (
          stocks: SampleWriteResult.skippedIncomplete,
          overview: SampleWriteResult.skippedIncomplete,
          stockSkip: SamplingSkip.quotesUnavailable,
          overviewSkip: SamplingSkip.quotesUnavailable,
        );
      },
      clock: () => now,
      retryDelay: Duration.zero,
    );
    expect(calls, 1);
  });

  test('后台清仓采样不使用旧版日内基准', () async {
    await IcloudStorage.importProfitHistory({
      'daily': [],
      'intraday': [],
      'baselines': [],
    });
    await IcloudStorage.saveStocks([], {}, {});
    expect((await updateBackgroundProfit()).stockSkip, SamplingSkip.noHoldings);
    expect((await IcloudStorage.loadTodayProfit()).points, isEmpty);
    await IcloudStorage.recordProfitIfNeeded(
      30,
      'USD',
      holdingProfit: 30,
      holdingDividends: 2,
    );
    final purchase = trade(price: 200);
    final now = DateTime.utc(2026, 12, 26, 19);
    final closed = ClosedPosition(
      stock: stock(shares: 0, value: 0),
      operations: [
        OperationRecord(
          date: now.subtract(const Duration(minutes: 1)),
          type: StockConfig.opSellType,
          description: '',
          action: TradeAction.close,
          amount: 230,
          shares: purchase.shares,
        ),
        purchase,
      ],
      dividends: [],
    );
    await IcloudStorage.commitStocks([], {}, {}, closed: [closed]);
    final result = await http.runWithClient(
      () => updateBackgroundProfit(clock: () => now, writeOverview: false),
      () => MockClient((_) async => http.Response('', 503)),
    );
    expect(result.stocks, SampleWriteResult.written);
    final series = await IcloudStorage.loadLocalTodayProfit(now: now);
    expect(series.baseline, isNull);
    expect(series.points.single.finalClose, isTrue);
    expect(series.points.single.totalProfit, 0);
  });
}
