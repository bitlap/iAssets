import 'dart:io';

import 'package:assets/services/serde/closed_position.dart';
import 'package:assets/services/serde/reliable_profit_store.dart';

import 'support/core_fixtures.dart';

import 'package:assets/models/stock_model.dart';
import 'package:assets/services/serde/stock_snapshot.dart';
import 'package:assets/utils/annual_income.dart';
import 'package:assets/utils/monthly_stock_income.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUpAll(() async {
    dir = await initializeTestStorage();
  });
  tearDownAll(() async {
    await dir.delete(recursive: true);
  });
  final now = DateTime.utc(2026, 3, 18, 19);
  const ledger = StockSnapshot([], {}, {});
  ProfitSnapshot point(
    int month,
    int day,
    double value, {
    bool close = true,
    bool intraday = false,
  }) => ProfitSnapshot(
    time: DateTime.utc(2026, month, day, 22, 0, 0, 0, 1),
    totalProfit: value + 42,
    holdingProfit: value,
    holdingDividends: 501,
    localDaySample: intraday,
    closingRates: close ? const {'USD': 1} : null,
  );
  List<StockMonth> read(List<ProfitSnapshot> points) =>
      monthlyStockIncome(points, ledger, 'USD', now);

  test('旧日线不挡住收盘补算，年度统计截止日从 12 月 3 日推进到 24 日', () async {
    final store = ReliableProfitStore('${dir.path}/annual-closes');
    final end = DateTime.utc(2026, 12, 26);
    await store.saveHistory('daily', [
      point(11, 30, 50),
      point(12, 3, 40),
      point(12, 24, 999, close: false),
    ]);
    Future<StockMonth> december() async => monthlyStockIncome(
      await store.readHistory('daily'),
      ledger,
      'USD',
      end,
    ).single;
    expect((await december()).through.day, 3);
    expect(
      await store.insertBackfills(
        [point(12, 24, 75)],
        now: end,
        isCurrent: () => true,
      ),
      1,
    );
    final month = await december();
    expect(month.through.day, 24);
    expect(month.amount, 25);
    expect((await store.exportData(portable: true))['daily'], hasLength(4));
  });

  test('同代码按账户分拆，金额不符时保留组合收益并隐藏分拆', () {
    final a = stock(symbol: 'AAPL').openIn('IBKR');
    final b = stock(symbol: 'AAPL').openIn('FUTU');
    final book = StockSnapshot([a, b], {}, {});
    ProfitSnapshot end(int m, int d, double x, double y, {double error = 0}) =>
        ProfitSnapshot(
          time: DateTime.utc(2026, m, d, 22),
          totalProfit: x + y,
          holdingProfit: x + y,
          holdingDividends: 0,
          closingRates: const {'USD': 1},
          cycleProfits: {
            profitCycleKey(a, []): x + error,
            profitCycleKey(b, []): y,
          },
        );
    List<StockMonth> run(double error) => monthlyStockIncome(
      [end(2, 27, 10, 30), end(3, 17, 110, 10, error: error)],
      book,
      'USD',
      now,
    );
    final g = stockIncomeGroups(run(0)).single;
    expect(g.total, 80);
    expect(g.accounts, {'IBKR': 100, 'FUTU': -20});
    expect(run(1).single.accounts, isNull);
    expect(run(1).single.amount, 80);
  });
  test('分账户交易按实际收盘归期，同期截止日不取上年之后的记录', () {
    final a = stock(symbol: 'GOOG').openIn('IBKR');
    final b = stock(symbol: 'GOOG').openIn('CMB');
    final x = stock(symbol: 'PEP');
    final buy = trade().copyWith(date: DateTime.utc(2026, 2, 27, 21, 1));
    final operations = {
      a.positionKey: [
        buy,
        trade().copyWith(
          date: DateTime.utc(2026, 3, 6),
          action: TradeAction.adjust,
        ),
      ],
      b.positionKey: [
        trade().copyWith(date: DateTime.utc(2026, 3, 17, 20)),
        trade().copyWith(date: DateTime.utc(2026, 3, 17, 20, 1)),
      ],
    };
    final book = StockSnapshot([a, b, x], operations, {});
    ProfitSnapshot pointAt(
      int y,
      int m,
      int day,
      double av,
      double bv,
      double xv,
    ) => ProfitSnapshot(
      time: DateTime.utc(y, m, day, 22),
      totalProfit: av + bv + xv,
      holdingProfit: av + bv + xv,
      closingRates: const {'USD': 1},
      marketCloseCutoff: true,
      cycleProfits: {
        profitCycleKey(a, operations[a.positionKey]!): av,
        profitCycleKey(b, operations[b.positionKey]!): bv,
        profitCycleKey(x, []): xv,
      },
    );
    final result = monthlyStockIncome(
      [
        pointAt(2025, 2, 28, 0, 0, 0),
        pointAt(2025, 3, 17, -30, -10, 0),
        pointAt(2025, 3, 31, 99, 0, 0),
        pointAt(2026, 2, 27, 0, 0, 0),
        pointAt(2026, 3, 17, -15, -5, 15),
      ],
      book,
      'USD',
      now,
    );
    final groups = stockIncomeGroups(result.where((m) => m.date.year == 2026));
    final g = groups.last;
    expect(g.accounts, {'IBKR': -15, 'CMB': -5});
    expect(g.trades, {'IBKR': 1, 'CMB': 1});
    expect(g.tradeCount, 2);
    expect(g.previous, -40);
    expect(g.changePercent, 50);
    expect(g.share, 4);
    expect(groups.first.share, -3);
    expect(groups.first.changePercent, isNull);
  });

  test('盈亏抵消不显示占比，缺同期分项不显示同比', () {
    final a = stock(symbol: 'A'), b = stock(symbol: 'B');
    final groups = stockIncomeGroups([
      (
        date: DateTime(2026, 3),
        through: now,
        amount: 0.0,
        accounts: [(stock: a, amount: 10.0), (stock: b, amount: -10.0)],
        priorAccounts: null,
        trades: const <(String, String?), int>{},
      ),
    ]);
    expect(
      groups.every(
        (g) => g.share == null && g.changePercent == null && g.previous == null,
      ),
      isTrue,
    );
  });
  test('跨年、周末月末、本月乱序日线，只取最新已收盘的不含息累计盈亏', () {
    final rows = read([
      point(3, 17, 37),
      point(3, 11, 69),
      point(3, 18, 1000),
      point(3, 18, 999, intraday: true),
      point(2, 27, 50),
      point(0, 31, -10),
      point(1, 30, 50),
      point(2, 26, 110),
    ]);
    expect(rows.map((e) => e.amount), [60, 0, -13]);
    expect(rows.last.through.day, 17);
    expect(rows.first.date, DateTime(2026, 1));
  });
  test('月末缺价使用当月最后有效收盘，前后两个月共用该点，不跨空月或用盘中样本', () {
    final rows = read([
      point(1, 30, 20),
      point(2, 26, 6),
      point(2, 27, 8, close: false),
      point(3, 17, 38),
    ]);
    expect(rows.map((m) => m.amount), [-14, 32]);
    expect(rows.first.through.day, 26);
    expect(read([point(1, 30, 20), point(3, 17, 38)]), isEmpty);
    expect(read([point(2, 27, 2), point(3, 17, 8, intraday: true)]), isEmpty);
    expect(
      read([point(2, 27, 2), point(3, 16, 8), point(3, 17, double.nan)])
          .single
          .amount,
      6,
    );
    expect(read([point(2, 27, 2), point(3, 16, 8), point(3, 16, 12)]), isEmpty);
  });
  test('跨年回退，乱序冲突日和无效日不参与月度对比', () {
    final points = [
      point(1, 30, 101),
      point(0, 29, 50),
      point(1, 28, 62),
      point(0, 31, double.nan),
      point(1, 30, 100),
    ];
    final months = read(points);
    expect(months.single.through.day, 28);
    expect(months.single.amount, 12);
    final periods = StockPeriods(months, points, ledger, 'USD', now);
    expect(periods.amount(DateTime(2026, 1), day: 30), 12);
  });
  test('股票月均只除以有效月份，真实零值计入，缺失不计', () {
    final stats = AnnualIncome(
      year: 2026,
      today: now,
      currency: 'USD',
      stockOnly: true,
    );
    stats.addStock(DateTime(2026, 1), -48);
    stats.addStock(DateTime(2026, 3), 0);
    expect(stats.average.amount, -24);
    expect(stats.monthly[1].counted, 0);
    expect(stats.monthly[2].counted, 1);
    expect(stats.dividends.counted, 0);
    expect(stats.interest.counted, 0);
  });
  test('当月按最新收盘日截断比较，月末值仍供完整月份使用', () {
    final points = [
      point(-10, 28, 10),
      point(-9, 17, 34),
      point(-9, 31, 95),
      point(1, 30, 20),
      point(2, 17, 25),
      point(2, 27, 50),
      point(3, 17, 100),
    ];
    final periods = StockPeriods(read(points), points, ledger, 'USD', now);
    final stats = AnnualIncome(year: 2026, today: now, currency: 'USD');
    periods.apply(stats);
    expect(stats.stockByMonth[1].amount, 30);
    expect(stats.stockByMonth[2].amount, 50);
    expect(stats.history[2025]!.amount, 24);
    expect(periods.amount(DateTime(2026, 2), day: 17), 5);
    expect(periods.amount(DateTime(2026, 2), day: 18), 5);
    expect(periods.amount(DateTime(2026, 2), day: 16)!.isNaN, isTrue);
    expect(periods.amount(DateTime(2026, 2), day: 28), 30);
  });
  test('有持仓却缺收盘记录时现金合计标为部分数据，不计算同比', () {
    final book = StockSnapshot([stock()], {}, {});
    final periods = StockPeriods([], [], book, 'USD', now);
    final stats = AnnualIncome(year: 2026, today: now, currency: 'USD');
    for (final y in [2025, 2026]) {
      stats.add(DateTime(y, 1), 25, 'USD', isInterest: true);
    }
    periods.apply(stats);
    expect(stats.total.amount, 25);
    expect(stats.total.missing, 1);
    expect(stats.stock.counted, 0);
    expect(stats.changePercent, isNull);
    expect(periods.amount(DateTime(2026, 2)), isNull);
  });
}
