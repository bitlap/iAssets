import 'package:assets/services/corporate_action_service.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;

import 'dart:convert';
import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/models/stock_search_models.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/stock_quote_service.dart';
import 'package:assets/task/profit_task.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/core_fixtures.dart';

class QuoteStub implements StockQuoteService {
  @override
  Future<Map<String, StockQuote?>> getStockQuotesBatch(
    List<StockSearchResult> stocks, {
    bool force = false,
    void Function(String secid)? onTimeout,
  }) async => {
    '105.TEST': StockQuote(
      code: 'TEST',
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
    await updateBackgroundProfit(
      quoteService: QuoteStub(),
      corporateActionService: actions,
    );
    final snapshots = await IcloudStorage.loadIntradayProfitHistory(
      targetCurrency: AppConfig.defaultCurrency,
    );
    // 原收益250 + 校正后的12股每股上涨5 = 310，而非账面持仓盈亏420。
    expect(snapshots.last.totalProfit, 310);
  });
}
