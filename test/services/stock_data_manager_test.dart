import 'dart:io';
import 'dart:async';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/stock_name_service.dart';
import 'package:assets/services/serde/converters.dart';

import 'package:assets/models/stock_search_models.dart';
import 'package:assets/services/stock_quote_service.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/stock_data_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/core_fixtures.dart';

class StubQuoteService implements StockQuoteService {
  final Map<String, StockQuote?> quotes;
  List<StockSearchResult> requested = [];
  StubQuoteService(this.quotes);
  @override
  Future<Map<String, StockQuote?>> getStockQuotesBatch(
    List<StockSearchResult> stocks,
  ) async {
    requested = stocks;
    return quotes;
  }

  @override
  DateTime? requestedAt(String secid) => null;

  @override
  StockQuote? getCachedQuote(String secid) => quotes[secid];
}

class StubNameService extends StockNameService {
  final Future<StockSearchResult> Function(StockSearchResult) resolver;
  StubNameService(this.resolver);
  @override
  Future<StockSearchResult> resolve(StockSearchResult stock) => resolver(stock);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUpAll(() async => dir = await initializeTestStorage());
  tearDownAll(() => dir.deleteSync(recursive: true));

  tearDown(() => L10n.applyLanguage('zh'));

  test('旧持仓首次刷新补齐并持久化，已有英文和自定义股票不重复请求', () async {
    final original = stock(symbol: 'OLD').copyWith(companyName: '旧中文名');
    final existing = stock(
      symbol: 'KNOWN',
    ).copyWith(englishName: 'Existing name');
    final custom = stock(symbol: 'CUSTOM', custom: true);
    var requests = 0;
    final names = StubNameService((value) async {
      requests++;
      expect(value.secid, original.secid);
      return StockSearchResult(
        code: value.code,
        name: value.originalName,
        market: value.market,
        secid: value.secid,
        englishName: 'Verified old company',
      );
    });
    final records = {
      'OLD': [trade()],
    };
    final dividends = {
      'OLD': [dividend()],
    };
    final source = [original, existing, custom];
    final result = await StockDataManager.fetchQuotesAndSave(
      StubQuoteService({}),
      source,
      records,
      dividends,
      nameService: names,
    );
    expect(requests, 1);
    expect(result.first.originalCompanyName, '旧中文名');
    expect(result.first.englishName, 'Verified old company');
    for (var i = 0; i < source.length; i++) {
      final before = stocksToJson([source[i]]).single..remove('englishName');
      final after = stocksToJson([result[i]]).single..remove('englishName');
      expect(after, before);
    }
    final saved = await IcloudStorage.loadStocks();
    L10n.applyLanguage('en');
    expect(saved.$1.first.companyName, 'Verified old company');
    L10n.applyLanguage('zh');
    expect(saved.$1.first.companyName, '旧中文名');
    expect(saved.$2['OLD']!.length, 1);
    expect(saved.$3['OLD']!.length, 1);
    await StockDataManager.fetchQuotesAndSave(
      StubQuoteService({}),
      saved.$1,
      saved.$2,
      saved.$3,
      nameService: names,
    );
    expect(requests, 1);
  });

  test('名称请求与行情并行，失败不能阻止行情计算及保存', () async {
    final original = stock();
    final pending = Completer<StockSearchResult>();
    final names = StubNameService((_) => pending.future);
    final quotes = StubQuoteService({
      original.secid: StockQuote(
        code: original.symbol,
        name: 'quote name',
        currentPrice: 15,
        changePercent: 2,
        market: original.marketType,
      ),
    });
    final future = StockDataManager.fetchQuotesAndSave(
      quotes,
      [original],
      {
        original.symbol: [trade()],
      },
      {},
      nameService: names,
    );
    expect(quotes.requested.single.secid, original.secid);
    pending.completeError(StateError('name source failed'));
    final result = await future;
    expect(result.single.currentPrice, 15);
    expect(result.single.totalValue, 150);
    expect(result.single.originalCompanyName, original.originalCompanyName);
    expect(result.single.englishName, isNull);
    expect((await IcloudStorage.loadStocks()).$1.single.currentPrice, 15);
    expect(quotes.requestedAt(original.secid), isNull);
  });

  test(
    'quote application matches secid and recalculates holdings from trades',
    () {
      final original = stock();
      final result = StockDataManager.applyQuotes(
        [original],
        {
          original.secid: StockQuote(
            code: original.symbol,
            name: 'renamed',
            currentPrice: 15,
            changePercent: -2,
            market: '美股',
          ),
        },
        {
          original.symbol: [trade(fee: 1)],
        },
      );
      expect(result.single.currentPrice, 15);
      expect(result.single.changePercent, -2);
      expect(result.single.totalValue, 150);
      expect(result.single.profitLossAmount, 49);
      expect(result.single.companyName, original.companyName);
      expect(original.currentPrice, 12);
      expect(original.profitLossAmount, 20);
    },
  );
  test('missing or failed quotes retain last known values', () {
    final first = stock(symbol: 'A');
    final second = stock(symbol: 'B');
    final source = [first, second];
    final result = StockDataManager.applyQuotes(source, {
      first.secid: null,
    }, {});
    expect(result, [first, second]);
    expect(identical(result, source), isFalse);
    expect(result.first.currentPrice, 12);
  });
  test('no trade history clears stale holdings while preserving quote', () {
    final original = stock();
    for (final records in <List<OperationRecord>?>[null, []]) {
      final result = StockDataManager.recalculateStock(original, records);
      expect(result.shares, 0);
      expect(result.totalValue, 0);
      expect(result.profitLossAmount, 0);
      expect(result.profitLossPercent, 0);
      expect(result.currentPrice, original.currentPrice);
      expect(result.isPositive, isTrue);
    }
  });
  test('custom stocks are excluded from remote quote queries', () {
    final result = StockDataManager.buildSearchResults([
      stock(symbol: 'REMOTE'),
      stock(symbol: 'CUSTOM', custom: true),
    ]);
    expect(result.length, 1);
    expect(result.single.code, 'REMOTE');
    expect(result.single.secid, '105.REMOTE');
    expect(result.single.name, 'REMOTE company');
    expect(result.single.market, 'NASDAQ');
    expect(StockDataManager.buildSearchResults([]), isEmpty);
  });
  test(
    'quote refresh recalculates and persists portfolio with its histories',
    () async {
      final original = stock();
      final service = StubQuoteService({
        original.secid: StockQuote(
          code: original.symbol,
          name: original.companyName,
          currentPrice: 15,
          changePercent: 2,
          market: original.marketType,
        ),
      });
      final records = {
        original.symbol: [trade(fee: 1)],
      };
      final dividends = {
        original.symbol: [dividend()],
      };
      final result = await StockDataManager.fetchQuotesAndSave(
        service,
        [original, stock(symbol: 'LOCAL', custom: true)],
        records,
        dividends,
      );
      expect(result.first.totalValue, 150);
      expect(result.first.profitLossAmount, 49);
      expect(service.requested.map((s) => s.code), ['TEST']);
      final saved = await IcloudStorage.loadStocks();
      expect(saved.$1.first.currentPrice, 15);
      expect(saved.$1.first.profitLossAmount, 49);
      expect(saved.$2[original.symbol]!.single.fee, 1);
      expect(saved.$3[original.symbol]!.single.afterTaxAmount, 9);
      expect(original.currentPrice, 12);
    },
  );
  test(
    'empty quote response retains portfolio and previously saved data',
    () async {
      final original = stock();
      await IcloudStorage.saveStocks([original], {}, {});
      final source = [original];
      final service = StubQuoteService({});
      final result = await StockDataManager.fetchQuotesAndSave(
        service,
        source,
        {},
        {},
      );
      expect(result, source);
      expect((await IcloudStorage.loadStocks()).$1.single.currentPrice, 12);
      expect(
        await StockDataManager.fetchQuotesAndSave(service, [], {}, {}),
        isEmpty,
      );
    },
  );
}
