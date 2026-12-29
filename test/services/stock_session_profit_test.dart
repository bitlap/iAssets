import 'dart:io';

import 'package:assets/utils/market_hours.dart';
import 'package:assets/config/stock_config.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/models/stock_search_models.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/serde/closed_position.dart';
import 'package:assets/services/serde/reliable_profit_store.dart';
import 'package:assets/services/serde/stock_snapshot.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/stock_session_profit.dart';
import 'package:assets/services/stock_quote_service.dart';
import 'package:assets/utils/exchange_session.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final dir = await initializeTestStorage();
    addTearDown(() => dir.deleteSync(recursive: true));
  });
  final now = DateTime.utc(2026, 12, 28, 16, 13);
  final before = DateTime.utc(2026, 12, 28, 15, 59);
  StockQuote quote(DateTime t, {double? previous = 10, double price = 12}) =>
      StockQuote(
        code: 'TEST',
        name: 'TEST',
        currentPrice: price,
        changePercent: 0,
        market: 'NYSE',
        fromProvider: true,
        marketTime: t,
        previousClose: previous,
        currency: 'USD',
      );
  Future<SessionProfit?> calc(StockSnapshot data, {StockQuote? q}) =>
      StockSessionProfit.calculate(
        ledger: data,
        stocks: data.stocks,
        quotes: {'105.TEST': q ?? quote(now)},
        service: StockQuoteService(),
        now: now,
      );
  test('交易日基准跨圣诞、周末、美东夏令时和上海午夜', () {
    StockSession at(DateTime time) => StockSession.at('America/New_York', time);
    expect(at(now).open, at(before).open);
    expect(at(now).previousClose, DateTime.utc(2026, 12, 24, 18));
    expect(at(now).nextOpen, DateTime.utc(2026, 12, 29, 14, 30));
    expect(
      at(DateTime.utc(2026, 12, 27)).open,
      DateTime.utc(2026, 12, 24, 14, 30),
    );
    expect(
      at(DateTime.utc(2026, 3, 9, 14)).previousClose,
      DateTime.utc(2026, 3, 6, 21),
    );
    expect(
      at(DateTime.utc(2026, 3, 9, 14)).open,
      DateTime.utc(2026, 3, 9, 13, 30),
    );
    expect(
      StockSession.at('Asia/Hong_Kong', now).open,
      DateTime.utc(2026, 12, 28, 1, 30),
    );
  });
  test('美股 ETF 的交易所别名不应让组合在北京时间午夜退回本地日', () async {
    final etf = stock(symbol: 'VUG')
        .copyWith(marketType: 'NYSE Arca', secid: '107.VUG');
    final data = StockSnapshot(
      [stock(), etf],
      {
        'TEST': [trade()],
        'VUG': [trade()],
      },
      {},
    );
    for (final time in [before, now]) {
      final result = await StockSessionProfit.calculate(
        ledger: data,
        stocks: data.stocks,
        quotes: {for (final s in data.stocks) s.secid: quote(time)},
        service: StockQuoteService(),
        now: time,
      );
      expect(result?.amount, 40);
      expect(result?.start, DateTime.utc(2026, 12, 28, 14, 30));
    }
    expect(ExchangeSession.exchangeZone(stock(custom: true)), isNull);
    expect(
      ExchangeSession.exchangeZone(
        stock().copyWith(marketType: 'Unknown', secid: '999.TEST'),
      ),
      isNull,
    );
  });
  test('跨午夜同步无交易时段的采样后保留美股曲线，下一次开盘不沿用', () async {
    final dir = await Directory.systemTemp.createTemp('us-midnight-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = ReliableProfitStore(
      (await Directory('${dir.path}/a').create()).path,
    );
    final other = ReliableProfitStore(
      (await Directory('${dir.path}/b').create()).path,
    );
    final ledger = StockSnapshot(
      [stock()],
      {
        'TEST': [trade()],
      },
      {},
    );
    final window = StockSession.at('America/New_York', before);
    Future<void> sample(DateTime time, double amount) async {
      await store.record(
        460 + amount,
        localDay: true,
        clock: () => time,
        session: SessionProfit(
          window.open,
          window.nextOpen,
          amount,
          1000,
          schedule: MarketHours.signature(['America/New_York']),
        ),
      );
    }

    await sample(before.subtract(const Duration(minutes: 15)), 40);
    await sample(before, 50);
    await other.record(510, localDay: true, clock: () => now);
    store.cloudDirectory = other.cloudDirectory = (await Directory(
      '${dir.path}/cloud',
    ).create()).path;
    await other.synchronize();
    await store.synchronize();
    final series = await ReliableProfitStore('${dir.path}/a')
        .localToday(now: now, stocks: ledger);
    expect(series.points.map((p) => p.totalProfit), [40, 50]);
    expect(series.latest?.totalProfit, 50);
    expect(series.baseline, 0);
    expect(
      (await store.localToday(now: window.nextOpen, stocks: ledger)).latest,
      isNull,
    );
    final later = now.add(const Duration(minutes: 15));
    await sample(later, 53);
    final updated = await store.localToday(now: later, stocks: ledger);
    expect(updated.points.map((p) => p.totalProfit), [40, 50, 53]);
  });
  test('同一证券多个账户、碎股、当日买卖和手续费独立核算', () async {
    final a = stock(shares: 8).openIn('a'), b = stock(shares: .5).openIn('b');
    final result = await calc(
      StockSnapshot(
        [a, b],
        {
          a.positionKey: [
            trade(
              type: StockConfig.opSellType,
              price: 11,
              shares: 2,
              fee: 1,
            ).copyWith(date: before),
            trade(),
          ],
          b.positionKey: [
            trade(shares: .5, price: 9, fee: .25).copyWith(date: before),
          ],
        },
        {},
      ),
    );
    expect(result!.amount, 18.25);
    expect(result.capital, 104.75);
  });
  test('平仓只计算前收后变化，扣卖出费，重新买入另计', () async {
    final close = ClosedPosition(
      stock: stock(shares: 0),
      operations: [
        OperationRecord(
          date: before,
          type: StockConfig.opSellType,
          description: '',
          amount: 11,
          shares: 10,
          fee: 1,
          action: TradeAction.close,
        ),
        trade(price: 5),
      ],
      dividends: [],
    );
    final data = StockSnapshot(
      [stock()],
      {
        'TEST': [trade(price: 11).copyWith(date: now)],
      },
      {},
      closed: [close],
    );
    expect((await calc(data))!.amount, 19);
    final flat = StockSnapshot([], {}, {}, closed: [close]);
    expect((await calc(flat))!.amount, 9);
    expect(flat.hasConfirmedFinalClose(now), isTrue);
    expect(flat.hasConfirmedFinalClose(DateTime.utc(2026, 12, 29, 12)), isTrue);
    expect(
      flat.hasConfirmedFinalClose(DateTime.utc(2026, 12, 29, 14, 30)),
      isFalse,
    );
  });
  test('拒绝缺失的前收或过期行情，不据百分比估算', () async {
    final data = StockSnapshot(
      [stock()],
      {
        'TEST': [trade()],
      },
      {},
    );
    for (final q in [
      quote(now, previous: null),
      quote(now, previous: 0),
      quote(now.subtract(const Duration(days: 4))),
    ]) {
      await expectLater(calc(data, q: q), throwsFormatException);
    }
  });
  test('未打开过 App 也能以交易日前收计盈亏，跨午夜、重读和重置保持口径', () async {
    await SettingsService.setSyncSettings(false);
    await IcloudStorage.saveStocks(
      [stock()],
      {
        'TEST': [trade()],
      },
      {},
    );
    final ledger = await IcloudStorage.loadStockSnapshot();
    for (final (time, price) in [(before, 11.0), (now, 12.0)]) {
      final result = await IcloudStorage.recordProfitIfNeeded(
        (price - 10) * 10,
        'USD',
        localDay: true,
        clock: () => time,
        startedAt: time,
        stockSource: ledger,
        valuationStocks: [stock(price: price)],
        sessionQuotes: {'105.TEST': quote(time, price: price)},
      );
      expect(result.accepted, isTrue);
    }
    final series = await IcloudStorage.loadLocalTodayProfit(now: now);
    expect(series.points.map((p) => p.totalProfit), [10, 20]);
    expect(series.baseline, 0);
    expect(series.latest!.session!.capital, 100);
    const hk = 'Asia/Hong_Kong';
    await SettingsService.setMarketHours(hk, (open: 600, close: 900));
    expect(
      (await IcloudStorage.loadLocalTodayProfit(now: now)).latest!.totalProfit,
      20,
    );
    await SettingsService.setMarketHours(hk, MarketHours.presets[hk]!.hours);
    await SettingsService.setMarketHours('America/New_York', (
      open: 570,
      close: 955,
    ));
    expect((await IcloudStorage.loadLocalTodayProfit(now: now)).latest, isNull);
    await SettingsService.setMarketHours('America/New_York', (
      open: 570,
      close: 960,
    ));
    expect(
      (await IcloudStorage.loadLocalTodayProfit(now: now)).latest!.totalProfit,
      20,
    );
    final hidden = await IcloudStorage.clearLocalTodayProfit(
      series.day,
      0,
      at: now,
    );
    expect(hidden.points, isEmpty);
    expect(hidden.latest!.totalProfit, 20);
    expect(
      (await IcloudStorage.loadLocalTodayProfit(
        now: now.add(const Duration(days: 1)),
      )).latest,
      isNull,
    );
  });

  test('六个市场按当地时间配置，特别收盘和历史收盘不变', () {
    addTearDown(() => MarketHours.apply({}));
    const zone = 'America/New_York';
    final officialClose = ExchangeSession.closeOn(zone, now);
    MarketHours.apply({
      for (final z in MarketHours.presets.keys) MarketHours.key(z): [600, 840],
    });
    for (final z in MarketHours.presets.keys) {
      final w = StockSession.at(z, DateTime.utc(2026, 12, 29, 16));
      expect(w.close.difference(w.open), const Duration(hours: 4), reason: z);
      expect(
        StockSession.at(
          z,
          w.open.subtract(const Duration(seconds: 1)),
        ).nextOpen,
        w.open,
      );
      expect(StockSession.at(z, w.open).open, w.open);
    }
    expect(
      StockSession.at('Europe/London', now).close,
      DateTime.utc(2026, 12, 24, 12, 30),
    );
    final us = StockSession.at(zone, now);
    expect(us.open, DateTime.utc(2026, 12, 28, 15));
    expect(us.previousClose, DateTime.utc(2026, 12, 24, 18));
    expect(us.close, DateTime.utc(2026, 12, 28, 19));
    expect(ExchangeSession.closeOn(zone, now), officialClose);
    expect(
      StockSession.at(
        zone,
        now,
        official: true,
      ).close.isAtSameMomentAs(officialClose!),
      isTrue,
    );
    MarketHours.apply({
      MarketHours.key(zone): [600, 600],
    });
    expect(MarketHours.get(zone), MarketHours.presets[zone]!.hours);
  });
  test('持久化时间，按前收时间分配成交，拒绝越界报价，恢复默认后按原时段计算', () async {
    const zone = 'America/New_York';
    await SettingsService.setSyncSettings(false);
    final defaults = MarketHours.presets[zone]!.hours;
    addTearDown(() => SettingsService.setMarketHours(zone, defaults));
    await expectLater(
      SettingsService.setMarketHours(zone, (open: 700, close: 600)),
      throwsArgumentError,
    );
    final data = StockSnapshot(
      [stock(price: 12)],
      {
        'TEST': [
          trade(price: 9).copyWith(date: DateTime.utc(2026, 12, 28, 20, 30)),
        ],
      },
      {},
    );
    final t = DateTime.utc(2026, 12, 29, 16);
    Future<SessionProfit?> result() => StockSessionProfit.calculate(
      ledger: data,
      stocks: data.stocks,
      quotes: {'105.TEST': quote(t)},
      service: StockQuoteService(),
      now: t,
    );
    expect((await result())!.amount, 20);
    await SettingsService.setMarketHours(zone, (open: 600, close: 900));
    MarketHours.apply({});
    await SettingsService.reload();
    expect(MarketHours.get(zone), (open: 600, close: 900));
    final updated = (await result())!;
    expect(updated.amount, 30);
    expect(
      SessionProfit.fromJson(updated.toJson()).schedule,
      MarketHours.signature([zone]),
    );
    await SettingsService.setMarketHours(zone, (open: 600, close: 660));
    expect((await result())!.amount, 30);
    await SettingsService.setMarketHours(zone, (open: 600, close: 659));
    await expectLater(result(), throwsFormatException);
    await SettingsService.setMarketHours(zone, (open: 680, close: 960));
    await expectLater(result(), throwsFormatException);
    await SettingsService.setMarketHours(zone, defaults);
    expect((await result())!.amount, 20);
  });
}
