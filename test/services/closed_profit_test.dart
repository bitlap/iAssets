import 'dart:io';

import 'package:assets/utils/monthly_stock_income.dart';

import 'package:assets/config/stock_config.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/closed_profit.dart';
import 'package:assets/services/serde/closed_position.dart';
import 'package:assets/services/serde/reliable_profit_store.dart';
import 'package:assets/services/serde/reliable_stock_store.dart';
import 'package:assets/services/serde/stock_snapshot.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/backup_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/core_fixtures.dart';
import '../support/pro_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 22, 18);
  final earlier = now.subtract(const Duration(hours: 2));
  final yesterday = now.subtract(const Duration(days: 1));
  final buy = trade(price: 100).copyWith(date: DateTime(2026, 12, 1));
  ClosedPosition cycle({
    double price = 120,
    DateTime? executedAt,
    DateTime? saved,
    String currency = 'USD',
    bool missing = false,
    bool adjusted = false,
  }) => ClosedPosition(
    stock: stock(shares: 0, currency: currency),
    saleRates: const {'USD': 1, 'HKD': 8},
    operations: [
      OperationRecord(
        date: saved ?? earlier,
        executedAt: executedAt,
        description: '',
        type: StockConfig.opSellType,
        action: TradeAction.close,
        amount: price,
        shares: 10,
      ),
      if (adjusted)
        OperationRecord(
          date: yesterday.subtract(const Duration(hours: 3)),
          description: '',
          type: 'adjustment',
          amount: 0,
          shares: 0,
          adjustment: const PositionAdjustment(
            beforeShares: 10,
            beforeCost: 1000,
            shares: 10,
            cost: 1100,
            referencePrice: 100,
          ),
        ),
      if (!missing) buy,
    ],
    dividends: [],
  );
  StockSnapshot ledger(ClosedPosition p) =>
      StockSnapshot([], {}, {}, closed: [p]);
  test('按成交时间纳入日线，已卖出股息仅在到账后计入，原币成交及汇率可回读', () {
    final p = cycle(currency: 'HKD', executedAt: yesterday).withDividends([
      DividendRecord(
        date: now,
        amount: 0,
        shares: 10,
        currency: 'HKD',
        receivedAmount: 8,
      ),
    ]);
    final copy = ClosedPosition.fromJson(p.toJson());
    expect(copy.saleRates, p.saleRates);
    final total = ClosedProfitTimeline(ledger(copy), 'USD');
    expect(
      total.amount(yesterday.subtract(const Duration(seconds: 1)), true),
      0,
    );
    expect(total.amount(yesterday, true), 25);
    expect(total.amount(now, false), 25);
    expect(total.amount(now, true), 26);
    expect(total.dividendsAt(yesterday), 0);
    expect(total.dividendsAt(now), 1);
    final noCost = cycle(missing: true).withDividends(copy.dividends);
    expect(ClosedProfitTimeline(ledger(noCost), 'USD').dividendsAt(now), 1);
    final legacy = ClosedPosition.fromJson(p.toJson()..remove('saleRates'));
    expect(ClosedProfitTimeline(ledger(legacy), 'HKD').amount(now, true), 208);
    expect(
      ClosedProfitTimeline(
        ledger(cycle(missing: true)),
        'USD',
      ).amount(now, true).isNaN,
      isTrue,
    );
  });
  test('月中平仓时保留交易收益且不重复加股息', () {
    final sale = cycle().withDividends([
      DividendRecord(
        date: earlier,
        amount: 0,
        shares: 10,
        currency: 'USD',
        receivedAmount: 25,
      ),
    ]);
    final rows = monthlyStockIncome(
      [
        ProfitSnapshot(
          time: DateTime.utc(2026, 11, 30, 22),
          totalProfit: 160,
          holdingProfit: 160,
          cycleProfits: {profitCycleKey(sale.stock, sale.operations): 160},
          holdingDividends: 30,
          closingRates: const {'USD': 1},
        ),
        ProfitSnapshot(
          time: DateTime.utc(2026, 12, 22, 22),
          totalProfit: 0,
          cycleProfits: const {},
          holdingProfit: 0,
          holdingDividends: 0,
          closingRates: const {'USD': 1},
        ),
      ],
      ledger(sale),
      'USD',
      DateTime.utc(2026, 12, 24),
    );
    expect(rows.single.amount, 40);
    expect(stockIncomeGroups(rows).single.total, 40);
  });

  test('部分减仓和手续费仅算一次，重复开仓按周期累计', () {
    final sell = cycle().sale;
    final a = ClosedPosition(
      stock: stock(shares: 0),
      operations: [
        sell.copyWith(shares: 6, fee: 2),
        OperationRecord(
          date: yesterday,
          type: StockConfig.opSellType,
          action: TradeAction.reduce,
          description: '',
          amount: 110,
          shares: 4,
          fee: 1,
        ),
        buy.copyWith(fee: 1),
      ],
      dividends: [],
    );
    final b = ClosedPosition(
      stock: stock(shares: 0),
      operations: [
        cycle(price: 95, saved: now).sale,
        trade(price: 100).copyWith(date: earlier),
      ],
      dividends: [],
    );
    final total = ClosedProfitTimeline(
      StockSnapshot([], {}, {}, closed: [a, b]),
      'USD',
    );
    expect(total.amount(yesterday, true), 0);
    expect(total.amount(earlier, false), 156);
    expect(total.amount(now, true), 106);
    expect(ClosedProfitTimeline.todayNet(ledger(a), now, 'USD'), 718);
    final sameDay = ClosedPosition(
      stock: a.stock,
      operations: [
        a.sale,
        a.operations[1].copyWith(
          date: earlier.subtract(const Duration(minutes: 25)),
        ),
        a.operations.last,
      ],
      dividends: [],
    );
    expect(ClosedProfitTimeline.todayNet(ledger(sameDay), now, 'USD'), 1157);
  });
  test('空仓期间只延续累计盈亏，盘中不生成收盘估值，老版零持仓按交易还原', () {
    final archived = cycle();
    final total = ClosedProfitTimeline(ledger(archived), 'USD');
    final end = DateTime.utc(2026, 12, 30, 18);
    final tail = total.flatBoundaries(null, end, true).toList();
    expect(tail.last, DateTime.utc(2026, 12, 29, 22));
    expect(total.amount(tail.last, true), 200);
    final legacy = StockSnapshot(
      [archived.stock],
      {archived.stock.positionKey: archived.operations},
      {},
    );
    expect(ClosedProfitTimeline(legacy, 'USD').amount(now, false), 200);
    expect(
      ClosedProfitTimeline(
        StockSnapshot(legacy.stocks, legacy.operations, {}, closed: [archived]),
        'USD',
      ).amount(now, false),
      200,
    );
    expect(
      ClosedProfitTimeline(
        StockSnapshot([stock()], {}, {}, closed: [archived]),
        'USD',
      ).flatBoundaries(null, end, true),
      isEmpty,
    );
  });
  for (final finalClose in [false, true]) {
    test('昨日基准、平仓、重开与重置，保留原始采样 finalClose=$finalClose', () async {
      final dir = Directory.systemTemp.createTempSync();
      addTearDown(() => dir.delete(recursive: true));
      final store = ReliableProfitStore(dir.path);
      final source = ledger(cycle(executedAt: yesterday));
      final raw = [
        ProfitSnapshot(time: yesterday, totalProfit: 100, localDaySample: true),
        ProfitSnapshot(
          time: earlier.subtract(const Duration(minutes: 20)),
          totalProfit: 150,
          localDaySample: true,
        ),
        ProfitSnapshot(
          time: earlier,
          totalProfit: finalClose ? 150 : 30,
          localDaySample: true,
          finalClose: finalClose,
          holdingProfit: finalClose ? 0 : 30,
          holdingDividends: 0,
        ),
        ProfitSnapshot(time: now, totalProfit: 40, localDaySample: true),
      ];
      await store.saveHistory('intraday', raw);
      if (finalClose) {
        final pending = await store.localToday(
          now: now,
          stocks: StockSnapshot([], {}, {}),
        );
        expect(pending.baseline, isNull);
      }
      final today = await store.localToday(now: now, stocks: source);
      expect(today.baseline, 100);
      expect(today.points.map((p) => p.totalProfit - 100), [
        50,
        finalClose ? 100 : 130,
        140,
      ]);
      final after = await store.removePoint(
        today.points[1],
        100,
        localDay: true,
        at: now,
        stocks: source,
      );
      expect(after.points.length, 2);
      expect((await store.readHistory('intraday')).last.totalProfit, 40);
      final hidden = await store.clearLocalToday(
        today.day,
        100,
        at: now,
        stocks: source,
      );
      expect(hidden.points, isEmpty);
      expect(hidden.latest!.totalProfit, 240);
      expect(
        (await store.localToday(
          now: now.add(const Duration(days: 1)),
          stocks: source,
        )).baseline,
        40,
      );
    });
  }
  test('校正与亏损平仓后不沿用最后报价，次日重新开仓基准为零', () async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.delete(recursive: true));
    final store = ReliableProfitStore(dir.path);
    final source = ledger(cycle(price: 90, adjusted: true));
    await store.saveHistory('intraday', [
      ProfitSnapshot(time: yesterday, totalProfit: 100, localDaySample: true),
      ProfitSnapshot(
        time: now,
        totalProfit: 100,
        localDaySample: true,
        finalClose: true,
        holdingProfit: 0,
        holdingDividends: 0,
      ),
    ]);
    final today = await store.localToday(now: now, stocks: source);
    expect(today.latest!.totalProfit - today.baseline!, -200);
    expect(
      (await store.localToday(
        now: now.add(const Duration(days: 1)),
        stocks: source,
      )).baseline,
      0,
    );
  });
  test('平仓金额与汇率随两端副本同步及便携备份恢复', () async {
    final dir = await initializeTestStorage();
    addTearDown(() => dir.delete(recursive: true));
    await setTestPro();
    final cloud = Directory('${dir.path}/remote')..createSync();
    final a = ReliableStockStore('${dir.path}/a', cloudDirectory: cloud.path);
    final b = ReliableStockStore('${dir.path}/b', cloudDirectory: cloud.path);
    final p = cycle(currency: 'HKD');
    await a.save([], {}, {}, closed: [p]);
    final synced = await b.read();
    expect(ClosedProfitTimeline(synced, 'USD').amount(now, false), 25);
    await IcloudStorage.commitStocks([], {}, {}, closed: [p]);
    final data = await BackupService.exportAll();
    await IcloudStorage.commitStocks([], {}, {}, closed: []);
    expect(await BackupService.importAll(data, throwOnError: true), isTrue);
    final restored = await IcloudStorage.loadStockSnapshot();
    expect(restored.closed.single.saleRates, p.saleRates);
    expect(ClosedProfitTimeline(restored, 'USD').amount(now, false), 25);
  });
}
