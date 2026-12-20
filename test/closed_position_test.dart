import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/backup_service.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/serde/closed_position.dart';
import 'package:assets/services/serde/reliable_stock_store.dart';
import 'package:assets/services/serde/replicated_document.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/utils/stock_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';
import 'support/pro_fixtures.dart';

ClosedPosition cycle({OperationRecord? buy, DividendRecord? receipt}) =>
    ClosedPosition(
      stock: stock(shares: 0, profit: 0),
      operations: [
        OperationRecord(
          date: DateTime(2026, 3, 3, 14, 5, 37).toUtc(),
          type: StockConfig.opSellType,
          action: TradeAction.close,
          description: 'close',
          amount: 13,
          shares: 6,
          fee: 2,
        ),
        OperationRecord(
          date: DateTime(2026, 2, 2),
          type: StockConfig.opSellType,
          action: TradeAction.reduce,
          description: 'reduce',
          amount: 12,
          shares: 4,
          fee: 1,
        ),
        buy ?? trade(fee: 1),
      ],
      dividends: [receipt ?? dividend()],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('平仓提交前如新增了派息记录，拒绝以旧快照移除持仓', () async {
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final store = ReliableStockStore(root.path);
    final p = cycle();
    final original = await store.save(
      [stock(shares: 6)],
      {'TEST': p.operations.skip(1).toList()},
      {'TEST': p.dividends},
    );
    await store.save(null, null, {
      'TEST': [...p.dividends, dividend()],
    });
    await expectLater(
      store.save([], {}, {}, closed: [p], base: original),
      throwsA(isA<StockTradeConflictException>()),
    );
    final state = await store.read();
    expect(state.closed, isEmpty);
    expect(state.dividends['TEST'], hasLength(2));
    expect(state.stocks.single.shares, 6);
  });
  test('两端离线平仓同一周期只统计一次，两个版本可选，恢复后不再显示冲突', () async {
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final cloud = await Directory('${root.path}/cloud').create();
    Future<ReliableStockStore> device(String name) async => ReliableStockStore(
      (await Directory('${root.path}/$name').create()).path,
      cloudDirectory: cloud.path,
    );
    final a = await device('a'), b = await device('b');
    final p = cycle();
    await a.save([stock(shares: 6)], {'TEST': p.operations.skip(1).toList()}, {
      'TEST': p.dividends,
    });
    final before = await b.read();
    final q = ClosedPosition(
      stock: p.stock,
      operations: [p.sale.copyWith(amount: 14), ...before.operations['TEST']!],
      dividends: before.dividends['TEST']!,
    );
    expect(p.id, q.id);
    b.cloudDirectory = null;
    await a.save([], {}, {}, closed: [p]);
    await b.save([], {}, {}, closed: [q]);
    b.cloudDirectory = cloud.path;
    final merged = await b.read();
    expect(merged.stocks, isEmpty);
    expect(merged.closed.single.dividends, hasLength(1));
    final conflicts = await b.conflicts(unresolvedOnly: true);
    final key = 'closed/${p.id}';
    expect(conflicts[key], hasLength(2));
    final selected = conflicts[key]!.firstWhere(
      (row) => ((row['value'] as Map)['data']['operations'][0]['amount'] == 14),
    );
    await b.resolve(key, storageFingerprint(selected));
    expect((await a.read()).closed.single.net, 82);
    expect(await b.conflicts(unresolvedOnly: true), isEmpty);
  });
  test('末笔卖出净额和整个持仓盈亏分开计算，含部分卖出与三笔手续费', () {
    final p = cycle();
    expect(p.net, 76);
    expect(p.profit, 22);
    expect(p.opening!.date, DateTime.utc(2026, 1, 2));
    expect(ClosedPosition.fromJson(p.toJson()).toJson(), p.toJson());
    expect(
      ClosedPosition(
        stock: p.stock,
        operations: [p.sale],
        dividends: [],
      ).profit,
      isNull,
    );
    expect(
      () => ClosedPosition(
        stock: p.stock,
        operations: [p.sale, p.operations.last],
        dividends: [],
      ),
      throwsFormatException,
    );
    expect(
      () => ClosedPosition(
        stock: p.stock,
        operations: p.operations,
        dividends: [...p.dividends, ...p.dividends],
      ),
      throwsFormatException,
    );
  });
  test('含归档的备份恢复同名不同周期、补录到账与新持仓，损坏备份不覆盖', () async {
    final dir = await initializeTestStorage();
    addTearDown(() => dir.delete(recursive: true));
    await setTestPro();
    await SettingsService.setSyncSettings(false);
    final a = cycle(),
        b = cycle(receipt: dividend().copyWith(receivedAmount: 7));
    await IcloudStorage.commitStocks(
      [stock()],
      {
        'TEST': [trade()],
      },
      {
        'TEST': [dividend()],
      },
      closed: [a, b],
    );
    final json = await BackupService.exportAll();
    expect(json['version'], 3);
    await IcloudStorage.commitStocks([], {}, {}, closed: []);
    expect(await BackupService.importAll(json, throwOnError: true), isTrue);
    final result = await IcloudStorage.loadStockSnapshot();
    expect(result.closed.map((p) => p.id), unorderedEquals([a.id, b.id]));
    expect(
      result.closed
          .singleWhere((p) => p.id == b.id)
          .dividends
          .single
          .afterTaxAmount,
      7,
    );
    expect(result.stocks.single.shares, 10);
    expect(result.operations['TEST'], hasLength(1));
    expect(result.dividends['TEST'], hasLength(1));
    expect(await IcloudStorage.loadAssets(), isEmpty);
    expect(
      await BackupService.importAll({
        ...json,
        'closedPositions': [a.toJson(), a.toJson()],
      }),
      isFalse,
    );
    expect(
      await BackupService.importAll({
        'version': 2,
        'stocks': [],
        'operationRecords': [],
        'dividendRecords': [],
      }),
      isTrue,
    );
    expect((await IcloudStorage.loadStockSnapshot()).closed, hasLength(2));
  });
  test('无持仓也可在另一设备补录股息，重新开仓不覆盖归档，删除一个周期不会复活', () async {
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final cloud = await Directory('${root.path}/cloud').create();
    Future<ReliableStockStore> device(String name) async => ReliableStockStore(
      (await Directory('${root.path}/$name').create()).path,
      cloudDirectory: cloud.path,
    );
    final a = await device('a'), b = await device('b');
    final p = cycle(), other = cycle();
    await a.save([], {}, {}, closed: [p, other]);
    final state = await b.read();
    expect(state.stocks, isEmpty);
    final late = dividend(date: DateTime(2026, 4, 5));
    await b.save(
      null,
      null,
      null,
      closed: [
        other,
        p.withDividends([...p.dividends, late]),
      ],
      base: state,
    );
    final changed = await a.read();
    expect(
      changed.closed.singleWhere((v) => v.id == p.id).dividends.last.id,
      late.id,
    );
    await a.save(
      [stock()],
      {
        'TEST': [trade()],
      },
      {},
      base: changed,
    );
    final reopened = await b.read();
    expect(reopened.stocks.single.shares, 10);
    expect(reopened.dividends, isEmpty);
    await b.save(null, null, null, closed: [other], base: reopened);
    final finalState = await a.read();
    expect(finalState.closed.single.id, other.id);
    expect(finalState.operations['TEST'], hasLength(1));
    expect((await b.read()).closed.single.id, other.id);
    await expectLater(
      a.save(null, null, null, closed: [other, p], base: changed),
      throwsA(isA<SyncConflictException>()),
    );
  });
  test('同代码重新开仓，归档股息仅加入到账额，不计入持仓股息率', () async {
    final dir = await initializeTestStorage();
    addTearDown(() => dir.delete(recursive: true));
    final now = DateTime.now().subtract(const Duration(days: 1));
    final p = cycle(receipt: dividend(date: now, amount: 2));
    final result = StockCalculator.calculateGlobalDividendOverview(
      [stock()],
      {
        'TEST': [trade()],
      },
      {
        'TEST': [dividend(date: now)],
      },
      'USD',
      archived: [(p.stock, p.dividends)],
    );
    expect(result.totalAfterTaxDividends, 27);
    expect(result.trailingAfterTaxDividends, 27);
    expect(result.costDividendYield, 9);
    expect(result.marketDividendYield, 7.5);
  });
}
