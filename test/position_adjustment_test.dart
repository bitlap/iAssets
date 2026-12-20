import 'dart:convert';
import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/serde/converters.dart';
import 'package:assets/services/stock_data_manager.dart';
import 'package:assets/utils/stock_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

OperationRecord adjustment({
  double beforeShares = 10,
  double beforeCost = 2000,
  double shares = 12,
  double cost = 2340,
  double price = 225,
  int day = 3,
}) => OperationRecord(
  date: DateTime.utc(2026, 1, day),
  operationTime: DateTime.utc(2026, 1, day),
  type: 'positionAdjustment',
  description: '',
  action: TradeAction.adjust,
  amount: 0,
  shares: 0,
  adjustment: PositionAdjustment(
    beforeShares: beforeShares,
    beforeCost: beforeCost,
    shares: shares,
    cost: cost,
    referencePrice: price,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  setUpAll(() async => directory = await initializeTestStorage());
  tearDownAll(() => directory.deleteSync(recursive: true));
  final original = trade(price: 200);
  test('校正改变绝对股数和成本，保留真实买卖流水及次数', () {
    final records = [adjustment(), original];
    final stats = StockCalculator.calculateRecordStats(records);
    expect(stats.currentShares, 12);
    expect(stats.netCost, 2340);
    expect(stats.totalBuyAmount, 2000);
    expect(stats.totalSellAmount, 0);
    expect(stats.buyCount, 1);
    expect(stats.sellCount, 0);
    expect(stats.avgBuyPrice, 195);
    expect(stats.profitAdjustment, 110);
    final holding = StockCalculator.recalculateFromRecords(
      stock(price: 225),
      records,
    );
    expect(holding.shares, 12);
    expect(holding.totalValue, 2700);
    expect(holding.profitLossAmount, 360);
    expect(original.shares, 10);
    expect(original.amount, 200);
  });
  test('后续买卖在校正基础上回放，卖出费用不丢失', () {
    final later = trade(
      type: StockConfig.opSellType,
      price: 230,
      shares: 2,
      fee: 1,
    ).copyWith(date: DateTime.utc(2026, 1, 4));
    final stats = StockCalculator.calculateRecordStats([
      later,
      adjustment(),
      original,
    ]);
    expect(stats.currentShares, 10);
    expect(stats.netCost, 1881);
    expect(stats.totalSellAmount, 459);
    expect(stats.sellCount, 1);
    final buy = trade(
      price: 210,
      shares: 1,
      fee: 1,
    ).copyWith(date: DateTime.utc(2026, 1, 4));
    final next = StockCalculator.calculateRecordStats([
      buy,
      adjustment(),
      original,
    ]);
    expect(next.currentShares, 13);
    expect(next.netCost, 2551);
    expect(next.totalBuyAmount, 2211);
    expect(next.buyCount, 2);
  });
  test('多次校正按创建时间回放，编辑时间不会重新排序', () {
    final second = adjustment(
      beforeShares: 12,
      beforeCost: 2340,
      shares: 11,
      cost: 2000,
      price: 230,
      day: 4,
    );
    final records = [
      second,
      adjustment(),
      original.copyWith(operationTime: DateTime.utc(2030)),
    ];
    final stats = StockCalculator.calculateRecordStats(records);
    expect(stats.currentShares, 11);
    expect(stats.netCost, 2000);
    expect(stats.profitAdjustment, 220);
    // 早期成交编辑不改写校正时已经确认的绝对快照。
    expect(
      StockCalculator.calculateRecordStats([
        second,
        adjustment(),
        original.copyWith(shares: 8),
      ]).currentShares,
      11,
    );
    expect(
      StockCalculator.calculateRecordStats([
        second,
        adjustment(),
        original.copyWith(amount: 190),
      ]).netCost,
      2000,
    );
  });
  test('删除校正恢复历史持仓，平仓后按校正成本算盈亏', () {
    final closed = trade(
      type: StockConfig.opSellType,
      price: 230,
      shares: 12,
      fee: 1,
    ).copyWith(date: DateTime.utc(2026, 1, 4));
    final holding = StockCalculator.recalculateFromRecords(stock(price: 230), [
      closed,
      adjustment(),
      original,
    ]);
    expect(holding.shares, 0);
    expect(holding.profitLossAmount, 419);
    expect(
      StockCalculator.recalculateFromRecords(stock(price: 225), [
        original,
      ]).profitLossAmount,
      250,
    );
  });
  test('校正差额不作为收益，后续行情涨幅按新股数计算', () {
    final records = {
      'TEST': [adjustment(), original],
    };
    final current = StockCalculator.recalculateFromRecords(
      stock(price: 225),
      records['TEST']!,
    );
    final offset = StockCalculator.performanceAdjustment(
      [current],
      records,
      'USD',
    );
    expect(current.profitLossAmount - offset, 250);
    final later = StockCalculator.recalculateFromRecords(
      current.copyWith(currentPrice: 230),
      records['TEST']!,
    );
    expect(later.profitLossAmount - offset, 310);
    expect(
      StockCalculator.performanceAdjustment([current], records, 'CNY'),
      770,
    );
  });
  test('零成本和负净投入可校正，不虚增成交金额', () {
    for (final cost in [0.0, -100.0]) {
      final records = [adjustment(cost: cost), original];
      final stats = StockCalculator.calculateRecordStats(records);
      final holding = StockCalculator.recalculateFromRecords(
        stock(price: 225),
        records,
      );
      expect(stats.netCost, cost);
      expect(stats.totalBuyAmount, 2000);
      expect(holding.profitLossAmount - stats.profitAdjustment, 250);
    }
  });
  test('序列化、复制、历史派息保留校正快照及稳定操作类型', () {
    final map = recordsToJson({
      'TEST': [adjustment(), original],
    });
    final wire = (jsonDecode(jsonEncode(map)) as List)
        .cast<Map<String, dynamic>>();
    final restored = recordsFromJson(wire)['TEST']!;
    expect(recordsToJson({'TEST': restored}), map);
    expect(restored.first.action, TradeAction.adjust);
    expect(restored.first.copyWith().adjustment!.cost, 2340);
    final item = StockCalculator.calculateDividendItem(
      stock(shares: 12),
      restored,
      [dividend(shares: 10)],
    );
    expect(item.records.single.shares, 10);
    expect(item.currentCost, 2340);
  });
  test('绝对校正不因大额历史成本相减而丢失小额新成本', () {
    final records = [
      adjustment(beforeCost: 1e20, cost: .01),
      trade(price: 1e19),
    ];
    expect(StockCalculator.calculateRecordStats(records).netCost, .01);
    expect(StockCalculator.calculateAvgBuyPrice(records), .01 / 12);
  });
  test('非法校正快照拒绝载入', () {
    for (final value in [double.nan, double.infinity, 0.0, -1.0]) {
      final raw = adjustment().adjustment!.toJson()..['shares'] = value;
      expect(() => PositionAdjustment.fromJson(raw), throwsFormatException);
    }
  });
  test('原子保存后即使股票缓存过期，重载仍以校正记录为准', () async {
    await IcloudStorage.saveStocks(
      [stock(price: 225)],
      {
        'TEST': [original],
      },
      {},
    );
    await IcloudStorage.saveOperationRecords({
      'TEST': [adjustment(), original],
    });
    expect((await IcloudStorage.loadStocks()).$1.single.shares, 12);
    final loaded = await StockDataManager.loadStocks();
    expect(loaded.$1.single.shares, 12);
    expect(loaded.$1.single.profitLossAmount, 360);
    expect(loaded.$2['TEST']!.last.amount, 200);
    expect(StockCalculator.calculateAvgBuyPrice(loaded.$2['TEST']!), 195);
  });
  test('原子写入失败保留已有记录，失败不会被吞掉', () async {
    await IcloudStorage.saveOperationRecords({
      'TEST': [original],
    });
    final before = File('${directory.path}/records.json').readAsStringSync();
    final invalid = adjustment(cost: double.nan);
    await expectLater(
      IcloudStorage.saveOperationRecords({
        'TEST': [invalid, original],
      }),
      throwsA(anything),
    );
    expect(File('${directory.path}/records.json').readAsStringSync(), before);
  });
}
