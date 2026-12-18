import 'dart:convert';
import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/backup_service.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/serde/closed_position.dart';
import 'package:assets/services/serde/converters.dart';
import 'package:assets/services/serde/file_io.dart';
import 'package:assets/services/serde/reliable_stock_store.dart';
import 'package:assets/services/serde/replicated_document.dart';
import 'package:assets/services/serde/stock_ledger.dart';
import 'package:assets/services/serde/stock_snapshot.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/utils/stock_calculator.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/core_fixtures.dart';
import '../support/pro_fixtures.dart';

OperationRecord move(String? from, String? to) => OperationRecord(
  date: DateTime.utc(2026, 3, 1),
  type: 'positionAdjustment',
  action: TradeAction.adjust,
  amount: 0,
  shares: 0,
  description: '',
  adjustment: PositionAdjustment(
    beforeInstitution: from,
    afterInstitution: to,
    beforeShares: 10,
    shares: 10,
    beforeCost: 100,
    cost: 100,
    referencePrice: 12,
  ),
);
ClosedPosition close(StockModel s, OperationRecord buy) => ClosedPosition(
  stock: s.copyWith(shares: 0, totalValue: 0),
  operations: [
    OperationRecord(
      date: DateTime.utc(2026, 4, 1),
      type: StockConfig.opSellType,
      action: TradeAction.close,
      amount: 13.123456789,
      shares: buy.shares,
      fee: .03,
      description: '',
    ),
    buy,
  ],
  dividends: [dividend().copyWith(receivedAmount: 1.0123456789)],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  setUpAll(() async {
    root = await initializeTestStorage();
    await setTestPro();
    await SettingsService.setSyncSettings(false);
  });
  tearDownAll(() => root.delete(recursive: true));
  test('旧版三文件首次升级，补录机构、清除归属及再次启动不迁移记录键或改变精度', () async {
    final dir = await root.createTemp('v1');
    const ticker = 'BRK.B';
    final s = stock(symbol: ticker);
    final rows = recordsToJson({
      ticker: [trade(price: 9.123456789, fee: .003)],
    });
    final payments = dividendRecordsToJson({
      ticker: [dividend(amount: .123456789)],
    });
    for (final group in [rows, payments]) {
      (group.single['records'] as List).single.remove('id');
    }
    for (final e in {
      stocksFile: stocksToJson([s]),
      recordsFile: rows,
      dividendRecordsFile: payments,
    }.entries) {
      await File('${dir.path}/${e.key}').writeAsString(jsonEncode(e.value));
    }
    final store = ReliableStockStore(dir.path);
    final original = await store.read();
    final buy = original.operations[ticker]!.single;
    final paid = original.dividends[ticker]!.single;
    expect(original.stocks.single.institutionId, isNull);
    var snapshot = original;
    for (final account in ['IBKR', 'FUTU', null]) {
      final old = snapshot.stocks.single;
      await store.save(
        [old.copyWith(institutionId: account ?? '')],
        {
          ticker: [
            move(old.institutionId, account),
            ...snapshot.operations[ticker]!,
          ],
        },
        null,
        base: snapshot,
      );
      snapshot = await ReliableStockStore(dir.path).read();
      expect(snapshot.stocks.single.positionKey, ticker);
      expect(snapshot.stocks.single.institutionId, account);
      expect(snapshot.dividends[ticker]!.single.id, paid.id);
      expect(snapshot.dividends[ticker]!.single.amount, .123456789);
      expect(snapshot.operations[ticker]!.last.id, buy.id);
      expect(snapshot.stocks.single.shares, 10);
      expect(
        StockCalculator.calculateRecordStats(
          snapshot.operations[ticker]!,
        ).netCost,
        9.123456789 * 10 + .003,
      );
    }
  });
  test('同股三份持仓，加减仓、改派息、清仓、重开、删除与跨设备补登互相隔离', () async {
    final dir = await root.createTemp('replicas');
    final cloud = await Directory('${dir.path}/cloud').create();
    Future<ReliableStockStore> device(String name) async => ReliableStockStore(
      (await Directory('${dir.path}/$name').create()).path,
      cloudDirectory: cloud.path,
    );
    final left = await device('left'), right = await device('right');
    final a = stock().openIn('IBKR'), b = stock().openIn('FUTU'), c = stock();
    final ka = a.positionKey, kb = b.positionKey, kc = c.positionKey;
    final buy = trade(price: 9.5);
    final d = dividend();
    await left.save(
      [c, a, b],
      {
        ka: [trade()],
        kb: [buy],
        kc: [trade(shares: 3)],
      },
      {
        ka: [d],
        kb: [dividend()],
      },
    );
    final initial = await right.read();
    final changed = await right.save(
      null,
      {
        ...initial.operations,
        ka: [
          trade(type: StockConfig.opSellType, price: 14, shares: 2, fee: .02),
          trade(shares: 5, fee: .01),
          ...initial.operations[ka]!,
        ],
      },
      {
        ...initial.dividends,
        ka: [d.copyWith(receivedAmount: 3.0123456789)],
      },
      base: initial,
    );
    expect(changed.closed, isEmpty);
    expect(changed.stocks.singleWhere((s) => s.positionKey == ka).shares, 13);
    expect(
      StockCalculator.calculateRecordStats(changed.operations[ka]!).netCost,
      closeTo(122.03, 1e-10),
    );
    final beforeClose = await left.read();
    final archived = close(b, buy);
    await left.save(
      [c, a],
      Map.of(beforeClose.operations)..remove(kb),
      Map.of(beforeClose.dividends)..remove(kb),
      closed: [archived],
      base: beforeClose,
    );
    final after = await right.read();
    expect(after.closed.single.stock.institutionId, 'FUTU');
    expect(after.closed.single.profit, closeTo(36.20456789, 1e-9));
    expect(after.dividends[ka]!.single.afterTaxAmount, 3.0123456789);
    expect(after.operations.containsKey(kb), isFalse);
    final reopened = b.openIn('FUTU');
    expect(reopened.positionKey, isNot(kb));
    await right.save(
      [...after.stocks, reopened],
      {
        ...after.operations,
        reopened.positionKey: [trade(shares: 8)],
      },
      null,
      closed: [
        archived.withDividends([...archived.dividends, dividend()]),
      ],
      base: after,
    );
    final next = await left.read();
    expect(next.closed.single.dividends, hasLength(2));
    expect(next.dividends[reopened.positionKey], isNull);
    await left.save(
      next.stocks.where((s) => s.positionKey != ka).toList(),
      Map.of(next.operations)..remove(ka),
      Map.of(next.dividends)..remove(ka),
      base: next,
    );
    final result = await right.read();
    expect(result.operations.keys, unorderedEquals([kc, reopened.positionKey]));
    expect(result.stocks.singleWhere((s) => s.positionKey == kc).shares, 3);
    expect(
      result.stocks.singleWhere((s) => s.institutionId == 'FUTU').shares,
      8,
    );
    expect(result.closed.single.id, archived.id);
    expect(result.dividends[ka], isNull);
  });
  test('并发补录归属与买入按任意合并顺序收敛，重复合并不重复记账', () {
    final s = stock(), b = stock().openIn('FUTU');
    final buy = trade(), a = s.positionKey, k = b.positionKey;
    final base = ReplicatedDocument().apply(
      'start',
      {},
      StockSnapshot(
        [s, b],
        {
          a: [buy],
          k: [trade()],
        },
        {},
      ).entities,
    );
    final changed = StockSnapshot.fromEntities(base.visible);
    final left = base.apply(
      'left',
      base.visible,
      StockSnapshot(
        [s.copyWith(institutionId: 'IBKR'), b],
        {
          ...changed.operations,
          a: [move(null, 'IBKR'), buy],
        },
        {},
      ).entities,
    );
    final right = base.apply(
      'right',
      base.visible,
      StockSnapshot(
        [s, b],
        {
          ...changed.operations,
          a: [trade(shares: 2.5), buy],
        },
        {
          k: [dividend()],
        },
      ).entities,
    );
    for (final merged in [
      StockLedger.merge(left, right),
      StockLedger.merge(right, left),
    ]) {
      final snap = StockSnapshot.fromEntities(
        StockLedger.merge(merged, right).visible,
      ).recalculated;
      expect(snap.stocks.singleWhere((s) => s.positionKey == a).shares, 12.5);
      expect(
        snap.stocks.singleWhere((s) => s.positionKey == a).institutionId,
        'IBKR',
      );
      expect(snap.operations[a], hasLength(3));
      expect(snap.dividends.keys, [k]);
    }
  });
  test('两台离线设备重复开同一账户时拒绝互相覆盖，原始副本仍可读取', () {
    ReplicatedDocument open(String device) {
      final a = stock().openIn('FUTU');
      return ReplicatedDocument().apply(
        device,
        {},
        StockSnapshot(
          [a],
          {
            a.positionKey: [trade()],
          },
          {},
        ).entities,
      );
    }

    final a = open('a'), b = open('b');
    expect(
      () => StockLedger.merge(a, b),
      throwsA(isA<StockTradeConflictException>()),
    );
    for (final doc in [a, b]) {
      expect(
        StockSnapshot.fromEntities(doc.visible).stocks.single.institutionId,
        'FUTU',
      );
    }
  });
  for (final version in [1, 2, 3]) {
    test('格式 $version 导入后补录账户、导出格式 4、导入覆盖及回滚', () async {
      final s = stock(), k = s.positionKey;
      final buy = trade(), d = dividend();
      final legacy = {
        'version': version,
        'stocks': stocksToJson([s]),
        'operationRecords': recordsToJson({
          k: [buy],
        }),
        'dividendRecords': dividendRecordsToJson({
          k: [d],
        }),
        if (version == 3) 'closedPositions': [close(s, trade()).toJson()],
      };
      await IcloudStorage.commitStocks([], {}, {}, closed: []);
      expect(await BackupService.importAll(legacy, throwOnError: true), isTrue);
      final old = await IcloudStorage.loadStockSnapshot();
      expect(old.stocks.single.positionId, isNull);
      expect(
        (await BackupService.exportAll())['version'],
        version == 3 ? 3 : 2,
      );
      await IcloudStorage.commitStocks(
        [s.copyWith(institutionId: 'IBKR')],
        {
          k: [move(null, 'IBKR'), buy],
        },
        null,
        base: old,
      );
      final backup = await BackupService.exportAll();
      expect(backup['version'], 4);
      expect(await BackupService.importAll(legacy), isTrue);
      expect(
        await BackupService.rollbackFromBackup(throwOnError: true),
        isTrue,
      );
      final result = await IcloudStorage.loadStockSnapshot();
      expect(result.stocks.single.institutionId, 'IBKR');
      expect(result.operations[k]!.last.id, buy.id);
      expect(result.dividends[k]!.single.id, d.id);
      expect(result.closed, hasLength(version == 3 ? 1 : 0));
    });
  }
  test('仅剩平仓、已清除归属和含历史变更时仍使用格式 4', () async {
    final s = stock().openIn('IBKR');
    await IcloudStorage.commitStocks([], {}, {}, closed: [close(s, trade())]);
    expect((await BackupService.exportAll())['version'], 4);
    await IcloudStorage.commitStocks(
      [s.copyWith(institutionId: '')],
      {
        s.positionKey: [trade()],
      },
      {},
      closed: [],
    );
    expect((await BackupService.exportAll())['version'], 4);
    await IcloudStorage.commitStocks(
      [stock()],
      {
        'TEST': [move('IBKR', null), move(null, 'IBKR'), trade()],
      },
      {},
      closed: [],
    );
    expect((await BackupService.exportAll())['version'], 4);
  });
  test('损坏、降级、重复、孤立键及不完整备份不得写入本地或覆盖回滚点', () async {
    final s = stock().openIn('FUTU');
    await IcloudStorage.commitStocks(
      [s],
      {
        s.positionKey: [trade()],
      },
      {
        s.positionKey: [dividend()],
      },
      closed: [close(s, trade())],
    );
    final good = await BackupService.exportAll();
    expect(await BackupService.importAll(good, throwOnError: true), isTrue);
    final rollback = File('${root.path}/backup.bak');
    final bytes = await rollback.readAsBytes();
    final mutations = <void Function(dynamic)>[
      (v) => v['version'] = 3,
      (v) => v['version'] = 5,
      (v) => v.remove('stocks'),
      (v) => v.remove('operationRecords'),
      (v) => v.remove('dividendRecords'),
      (v) => v.remove('closedPositions'),
      (v) => v['stocks'][0]['positionId'] = 'broken',
      (v) => v['stocks'][0]['institutionId'] = '',
      (v) => v['stocks'].add(stocksToJson([stock().openIn('FUTU')]).single),
      (v) => v['operationRecords'][0]['symbol'] = 'missing',
      (v) => v['dividendRecords'][0]['symbol'] = 'missing',
      (v) => v['closedPositions'][0]['stock']['positionId'] = 'wrong',
    ];
    for (final mutate in mutations) {
      final bad = jsonDecode(jsonEncode(good));
      mutate(bad);
      expect(await BackupService.importAll(bad), isFalse);
      expect(await rollback.readAsBytes(), bytes);
      expect(
        (await IcloudStorage.loadStockSnapshot()).stocks.single.positionKey,
        s.positionKey,
      );
    }
  });
}
