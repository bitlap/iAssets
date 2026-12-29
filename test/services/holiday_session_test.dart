import 'dart:io';

import 'package:assets/models/stock_model.dart';
import 'package:assets/models/stock_search_models.dart';
import 'package:assets/services/serde/reliable_profit_store.dart';
import 'package:assets/utils/exchange_session.dart';
import 'package:assets/utils/market_hours.dart';
import 'package:assets/utils/market_util.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final close = DateTime.utc(2026, 2, 13, 7);
  final reopen = DateTime.utc(2026, 2, 24, 1, 30);
  final lastMinute = reopen.subtract(const Duration(minutes: 1));
  const china = 'Asia/Shanghai';

  StockQuote quote(DateTime time, [String market = MarketUtil.exchangeSH]) =>
      StockQuote(
        code: 'TEST',
        name: 'Test',
        market: market,
        currentPrice: 12,
        previousClose: 10,
        changePercent: 20,
        marketTime: time,
        fromProvider: true,
      );

  test('A 股长假不按工作日补班，节前报价仅在复市前可用', () {
    expect(lastMinute.difference(close), greaterThan(const Duration(days: 10)));
    for (final time in [
      DateTime.utc(2026, 2, 14, 3),
      DateTime.utc(2026, 2, 20, 3),
      lastMinute,
    ]) {
      final w = StockSession.at(china, time);
      expect(w.close, close);
      expect(w.nextOpen, reopen);
      expect(quote(close).canSampleAt(time), isTrue);
      expect(
        quote(close.subtract(const Duration(days: 1))).canSampleAt(time),
        isFalse,
      );
      expect(
        quote(close.add(const Duration(minutes: 1))).canSampleAt(time),
        isFalse,
      );
    }
    expect(quote(close).canSampleAt(reopen), isFalse);
    expect(quote(reopen).canSampleAt(reopen), isTrue);
    expect(quote(close, 'unknown').canSampleAt(lastMinute), isFalse);
    expect(
      StockSession.at(china, DateTime.utc(2027, 2, 14, 3)).nextOpen,
      DateTime.utc(2027, 2, 15, 1, 30),
    );
  });

  test('跨长假写入与重启保留整条有效曲线，复市不再读旧值', () async {
    final dir = await Directory.systemTemp.createTemp('holiday-session-');
    addTearDown(() => dir.delete(recursive: true));
    final store = ReliableProfitStore(dir.path);
    final w = StockSession.at(china, close);
    for (final (time, amount) in [
      (w.open, 1.0),
      (close, 2.0),
      (lastMinute, 2.0),
    ]) {
      await store.record(
        amount,
        localDay: true,
        clock: () => time,
        startedAt: time,
        session: SessionProfit(
          w.open,
          w.nextOpen,
          amount,
          100,
          schedule: MarketHours.signature([china]),
        ),
      );
    }
    final reloaded = ReliableProfitStore(dir.path);
    final series = await reloaded.localToday(now: lastMinute);
    expect(series.points.map((p) => p.time), [w.open, close]);
    expect(series.latest!.totalProfit, 2);
    final corrected = await reloaded.record(
      3,
      localDay: true,
      clock: () => lastMinute,
      session: SessionProfit(
        w.open,
        w.nextOpen,
        3,
        100,
        schedule: MarketHours.signature([china]),
      ),
    );
    expect(corrected.latest!.totalProfit, 3);
    expect((await reloaded.localToday(now: reopen)).latest, isNull);
  });

  test('有市场仍在交易时不跨时段去重', () {
    final schedule = MarketHours.signature([china, 'America/New_York']);
    expect(
      StockSession.allClosedAt(schedule, DateTime.utc(2026, 2, 17, 17)),
      isFalse,
    );
    expect(
      StockSession.allClosedAt(schedule, DateTime.utc(2026, 2, 17, 21)),
      isTrue,
    );
  });

  test('韩股首日延迟开盘，考试日延迟开收盘，自定义时段不能倒置', () {
    const kr = 'Asia/Seoul';
    addTearDown(() => MarketHours.apply({}));
    final first = DateTime.utc(2027, 1, 4, 1);
    expect(
      StockSession.at(kr, first.subtract(const Duration(seconds: 1))).nextOpen,
      first,
    );
    expect(StockSession.at(kr, first).close, DateTime.utc(2027, 1, 4, 6, 30));
    MarketHours.apply({
      MarketHours.key(kr): [480, 570],
    });
    expect(StockSession.at(kr, first).close, DateTime.utc(2027, 1, 4, 6, 30));
    final exam = StockSession.at(kr, DateTime.utc(2026, 11, 19, 3));
    expect(exam.open, DateTime.utc(2026, 11, 19, 1));
    expect(exam.close, DateTime.utc(2026, 11, 19, 7, 30));
    expect(
      StockSession.at(kr, DateTime.utc(2026, 11, 20, 3)).open,
      DateTime.utc(2026, 11, 19, 23),
    );
  });

  test('港股半日市、日本振替休日和英国节前半日市', () {
    expect(
      ExchangeSession.closeOn('Asia/Hong_Kong', DateTime.utc(2027, 2, 5)),
      DateTime.utc(2027, 2, 5, 4),
    );
    expect(
      ExchangeSession.closeOn('Asia/Tokyo', DateTime.utc(2027, 3, 22)),
      isNull,
    );
    const uk = 'Europe/London';
    for (final d in [22, 29]) {
      expect(
        ExchangeSession.closeOn(uk, DateTime.utc(2028, 12, d)),
        DateTime.utc(2028, 12, d, 12, 30),
      );
    }
    expect(
      StockSession.at(uk, DateTime.utc(2028, 12, 26, 10)).nextOpen,
      DateTime.utc(2028, 12, 27, 8),
    );
    expect(
      StockSession.at(uk, DateTime.utc(2028, 4, 14, 10)).nextOpen,
      DateTime.utc(2028, 4, 18, 7),
    );
  });
  test('美股独立日、感恩节及圣诞节按纽约时区提前收市', () {
    const us = 'America/New_York';
    for (final d in [
      DateTime.utc(2028, 7, 3),
      DateTime.utc(2029, 7, 3),
      DateTime.utc(2029, 11, 23),
      DateTime.utc(2029, 12, 24),
    ]) {
      expect(
        ExchangeSession.closeOn(us, d),
        d.add(Duration(hours: d.month == 7 ? 17 : 18)),
      );
    }
    expect(ExchangeSession.closeOn(us, DateTime.utc(2029, 7, 4)), isNull);
  });
}
