import 'dart:io';
import 'dart:async';
import 'dart:convert';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/utils/exchange_session.dart';
import 'package:assets/services/stock_name_service.dart';
import 'package:assets/services/serde/converters.dart';

import 'package:assets/models/stock_search_models.dart';
import 'package:assets/services/stock_quote_service.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/stock_data_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/core_fixtures.dart';

class StubQuoteService implements StockQuoteService {
  final Map<String, StockQuote?> quotes;
  List<StockSearchResult> requested = [];
  StubQuoteService(this.quotes, {this.fresh = false});
  final bool fresh;
  @override
  Future<Map<String, StockQuote?>> getStockQuotesBatch(
    List<StockSearchResult> stocks, {
    bool force = false,
    bool forSampling = false,
    void Function(String secid)? onTimeout,
  }) async {
    requested = stocks;
    return quotes;
  }

  @override
  DateTime? requestedAt(String secid) => fresh ? DateTime.now() : null;

  @override
  StockQuote? getCachedQuote(String secid) => quotes[secid];
}

class _PartialQuotes extends StubQuoteService {
  _PartialQuotes(super.quotes, this.cached, this.requestedTime)
    : super(fresh: true);
  final StockQuote cached;
  final DateTime requestedTime;
  @override
  DateTime? requestedAt(String secid) =>
      secid == '105.B' ? requestedTime : super.requestedAt(secid);
  @override
  StockQuote? getCachedQuote(String secid) =>
      secid == '105.B' ? cached : super.getCachedQuote(secid);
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

  test('同一批一只失败可用已核验缓存补齐，全失败不能推进估值', () async {
    final now = DateTime.now();
    final session = StockSession.at('America/New_York', now, official: true);
    final at = now.isBefore(session.close) ? now : session.close;
    StockQuote item(String ticker) => StockQuote(
      code: ticker,
      name: ticker,
      currentPrice: 12,
      previousClose: 10,
      changePercent: 20,
      market: 'NASDAQ',
      fromProvider: true,
      marketTime: at,
    );
    final stocks = [stock(symbol: 'A'), stock(symbol: 'B')];
    final service = _PartialQuotes({'105.A': item('A')}, item('B'), now);
    final recovered = <String>[];
    Future<Map<String, StockQuote?>> fetch() => StockDataManager.fetchQuotes(
      service,
      stocks,
      force: true,
      forSampling: true,
      onRecovered: recovered.add,
    );
    final result = await fetch();
    expect(recovered, ['105.B']);
    expect(StockDataManager.canSample(stocks, result, now: now), true);
    expect(service.requestedAt('105.B'), now);
    service.quotes.clear();
    expect(await fetch(), isEmpty);
  });

  test('行情补位仅限同一证券、当前交易时段、有效期内的报价', () {
    final time = DateTime.utc(2026, 12, 28, 16, 1);
    final close = DateTime.utc(2026, 12, 28, 21);
    bool valid(
      DateTime at, {
      DateTime? now,
      double? previous = 10,
      String code = 'TEST',
    }) => StockDataManager.reusableQuote(
      stock(),
      StockQuote(
        code: code,
        name: code,
        market: 'NASDAQ',
        currentPrice: 12,
        changePercent: 1,
        marketTime: at,
        fromProvider: true,
        previousClose: previous,
      ),
      at,
      now ?? time,
    );
    expect(valid(time.subtract(const Duration(minutes: 4))), isTrue);
    expect(valid(time.subtract(const Duration(minutes: 15))), isFalse);
    expect(valid(time, previous: null), isFalse);
    expect(valid(time, code: 'OTHER'), isFalse);
    expect(valid(time.add(const Duration(seconds: 1))), isFalse);
    expect(
      valid(close.subtract(const Duration(minutes: 1)), now: close),
      isFalse,
    );
    expect(valid(close, now: close.add(const Duration(minutes: 2))), isTrue);
    final open = DateTime.utc(2026, 12, 28, 14, 30);
    expect(
      valid(open.subtract(const Duration(minutes: 1)), now: open),
      isFalse,
    );
  });
  test('持仓缺价、无效价格、交易冲突或缺汇率时跳过曲线采样', () {
    final a = stock(symbol: 'A');
    final b = stock(symbol: 'B');
    StockQuote quote(double value, {String currency = 'USD'}) => StockQuote(
      code: 'A',
      name: 'A',
      market: 'US',
      currency: currency,
      currentPrice: value,
      changePercent: 0,
    );
    final quotes = {a.secid: quote(10)};
    expect(StockDataManager.canSample([a, b], quotes), isFalse);
    expect(
      StockDataManager.canSample([a], {a.secid: quote(double.nan)}),
      isFalse,
    );
    expect(StockDataManager.canSample([a], {a.secid: quote(0)}), isFalse);
    expect(
      StockDataManager.canSample([a], {a.secid: quote(1, currency: 'ZZZ')}),
      isFalse,
    );
    expect(
      StockDataManager.canSample([a.copyWith(hasTradeConflict: true)], quotes),
      isFalse,
    );
    expect(
      StockDataManager.canSample([a, stock(custom: true)], quotes),
      isTrue,
    );
    expect(StockDataManager.canSample([a, stock(shares: 0)], quotes), isTrue);
    expect(StockDataManager.canSample([], {}), isFalse);
  });

  test('采样核对行情时间，允许休市收盘价并拒绝盘中过旧和未来报价', () {
    final open = DateTime.utc(2026, 7, 6, 13, 30);
    final close = DateTime.utc(2026, 7, 6, 20);
    StockQuote quote(DateTime? marketTime) => StockQuote(
      code: 'TEST',
      name: 'Test',
      market: 'NASDAQ',
      currentPrice: 10,
      changePercent: 0,
      fromProvider: true,
      marketTime: marketTime,
      regularSession: (start: open, end: close),
    );
    final now = open.add(const Duration(hours: 2));
    expect(quote(open).canSampleAt(now), isFalse);
    expect(
      quote(now.subtract(const Duration(minutes: 15))).canSampleAt(now),
      isTrue,
    );
    expect(
      quote(now.add(const Duration(minutes: 5))).canSampleAt(now),
      isFalse,
    );
    expect(quote(null).canSampleAt(now), isFalse);
    expect(
      quote(close).canSampleAt(close.add(const Duration(hours: 8))),
      isTrue,
    );
    expect(StockQuote.tencentTime('2026-07-06 09:30:00', 'us'), open);
    expect(
      StockQuote.tencentTime('2026/07/06 09:30:00', 'hk'),
      DateTime.utc(2026, 7, 6, 1, 30),
    );
    expect(StockQuote.tencentTime('20260231093000', 'hk'), isNull);
  });

  test('组合缺一只行情时保留整批旧价，不保存部分更新', () async {
    final a = stock(symbol: 'A'), b = stock(symbol: 'B');
    await IcloudStorage.saveStocks([a, b], {}, {});
    QuoteBatch? batch;
    final result = await StockDataManager.fetchQuotesAndSave(
      StubQuoteService({
        a.secid: StockQuote(
          code: 'A',
          name: 'A',
          market: a.marketType,
          currentPrice: 42,
          changePercent: 1,
          currency: 'USD',
        ),
      }, fresh: true),
      [a, b],
      {},
      {},
      onBatch: (value) => batch = value,
    );
    expect(batch, QuoteBatch.incomplete);
    expect(result.map((s) => s.currentPrice), [12, 12]);
    expect((await IcloudStorage.loadStocks()).$1.map((s) => s.currentPrice), [
      12,
      12,
    ]);
  });

  test('简体中文刷新行情不补名，保留已有英文名', () async {
    L10n.applyLanguage(L10n.langZh);
    var requests = 0;
    final original = stock(symbol: 'OLD');
    final result = await StockDataManager.fetchQuotesAndSave(
      StubQuoteService({
        original.secid: StockQuote(
          code: original.symbol,
          name: 'quote',
          currentPrice: 16,
          changePercent: 1,
          market: original.marketType,
        ),
      }),
      [original, stock(symbol: 'KNOWN').copyWith(englishName: 'Existing name')],
      {
        'OLD': [trade()],
      },
      {},
      nameService: StubNameService((value) async {
        requests++;
        return value;
      }),
    );
    expect(requests, 0);
    expect(result.first.currentPrice, 16);
    final saved = (await IcloudStorage.loadStocks()).$1;
    expect(saved.first.englishName, isNull);
    expect(saved.last.englishName, 'Existing name');
  });

  test('旧持仓首次刷新补齐并持久化，已有英文和自定义股票不重复请求', () async {
    L10n.applyLanguage(L10n.langEn);
    final original = stock(symbol: 'OLD').copyWith(companyName: '旧中文名');
    final existing = stock(symbol: 'KNOWN')
        .copyWith(englishName: 'Existing name');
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
    L10n.applyLanguage(L10n.langZhHant);
    await StockDataManager.fetchQuotesAndSave(
      StubQuoteService({}),
      saved.$1,
      saved.$2,
      saved.$3,
      nameService: names,
    );
    expect(requests, 1);
  });

  test('慢名称不拖住行情，已返回的名称随行情保存，迟到的名称留给下次刷新', () async {
    L10n.applyLanguage(L10n.langEn);
    final stocks = [stock(symbol: 'FAST'), stock(symbol: 'SLOW')];
    final names = StockNameService();
    final pending = Completer<void>();
    var requests = 0;
    final quotes = StubQuoteService({
      stocks.last.secid: StockQuote(
        code: 'SLOW',
        name: 'quote name',
        currentPrice: 15,
        changePercent: 2,
        market: 'NASDAQ',
      ),
    });
    await http.runWithClient(
      () async {
        final result = await StockDataManager.fetchQuotesAndSave(
          quotes,
          stocks,
          {
            'SLOW': [trade()],
          },
          {},
          nameService: names,
        ).timeout(const Duration(seconds: 2));
        expect(result.first.englishName, 'Company FAST');
        expect(result.last.englishName, isNull);
        expect(result.last.currentPrice, 15);
        pending.complete();
        await names.fillMissing(result);
        final saved = (await IcloudStorage.loadStocks()).$1;
        expect(saved.first.englishName, 'Company FAST');
        expect(saved.last.englishName, isNull);
        expect(saved.last.currentPrice, 15);
        final refreshed = await StockDataManager.fetchQuotesAndSave(
          StubQuoteService({}),
          saved,
          {
            'SLOW': [trade()],
          },
          {},
          nameService: names,
        );
        expect(refreshed.last.englishName, 'Company SLOW');
        expect(refreshed.last.currentPrice, 15);
        expect(requests, 2);
      },
      () => MockClient((request) async {
        final code = request.url.queryParameters['q']!;
        requests++;
        if (code == 'SLOW') await pending.future;
        return http.Response(
          jsonEncode({
            'quotes': [
              {
                'symbol': code,
                'exchange': 'NMS',
                'quoteType': 'EQUITY',
                'longname': 'Company $code',
              },
            ],
          }),
          200,
        );
      }),
    );
  });

  test('名称请求与行情并行，失败不能阻止行情计算及保存', () async {
    L10n.applyLanguage(L10n.langEn);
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
