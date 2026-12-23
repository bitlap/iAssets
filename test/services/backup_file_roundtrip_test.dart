import '../closed_position_test.dart' show cycle;

import 'dart:convert';
import 'dart:io';

import 'package:assets/models/stock_model.dart';
import 'package:assets/services/backup_service.dart';
import 'package:assets/services/demo/demo_portfolio.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/serde/converters.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/core_fixtures.dart';
import '../support/pro_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUpAll(() async {
    dir = await initializeTestStorage();
    await setTestPro();
    await SettingsService.setSyncSettings(false);
  });
  tearDownAll(() => dir.delete(recursive: true));

  Future<Map<String, dynamic>> exportFile(String name) async {
    final file = File('${dir.path}/$name.json');
    expect(
      await BackupService.exportToFile(file.path, throwOnError: true),
      isTrue,
    );
    final data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    expect(BackupService.validateImportData(data), isTrue);
    return data;
  }

  test('完整演示账本写出 JSON 文件后可在同一版本直接导入', () async {
    final demo = DemoPortfolio(DateTime(2026, 12, 18), seed: 3796);
    final snapshot = await demo.loadStockSnapshot();
    await IcloudStorage.commitStocks(
      snapshot.stocks,
      snapshot.operations,
      snapshot.dividends,
      closed: snapshot.closed,
    );
    await IcloudStorage.saveAssets(
      await demo.loadAssets(),
      requireSuccess: true,
      restoredActivity: await demo.loadAssetActivity(),
    );
    final decoded = await exportFile('demo');
    expect(decoded['version'], 4);
    expect(decoded.containsKey('detachedRecordDigests'), isFalse);
    expect(await BackupService.importAll(decoded, throwOnError: true), isTrue);
    final restored = await BackupService.exportAll();
    for (final key in [
      'stocks',
      'operationRecords',
      'dividendRecords',
      'closedPositions',
      'assets',
      'assetActivity',
    ]) {
      expect(restored[key], decoded[key], reason: key);
    }
  });

  test('无归属历史在导入导出时忽略，旧格式4在空账本恢复有效持仓与归档', () async {
    await IcloudStorage.commitStocks([], {}, {}, closed: []);
    final held = stock().copyWith(institutionId: 'IBKR');
    final savedAt = DateTime.utc(2026, 1, 3, 10);
    final executedAt = DateTime(2026, 1, 2, 14, 15);
    final timedTrade = OperationRecord(
      date: savedAt,
      operationTime: savedAt,
      executedAt: executedAt,
      type: trade().type,
      description: 'recorded later',
      action: TradeAction.open,
      amount: 12,
      shares: 10,
    );
    await IcloudStorage.commitStocks(
      [held],
      {
        held.positionKey: [timedTrade],
        'PAST': [trade()],
      },
      {
        held.positionKey: [dividend()],
        'PAST': [dividend()],
      },
      closed: [cycle(buy: timedTrade)],
    );
    final exported = await exportFile('held-only');
    expect(exported['version'], 4);
    expect(exported.containsKey('detachedRecordDigests'), isFalse);
    expect(
      (await IcloudStorage.loadStockSnapshot()).operations.containsKey('PAST'),
      isTrue,
    );
    for (final hasMetadata in [false, true]) {
      final old = jsonDecode(jsonEncode(exported)) as Map<String, dynamic>;
      (old['operationRecords'] as List).add({
        'symbol': 'PAST',
        'records': 'unreadable history',
      });
      (old['dividendRecords'] as List).add({'symbol': 'PAST', 'records': null});
      if (hasMetadata) old['detachedRecordDigests'] = {'PAST': 'obsolete'};
      old['syncRecovery']['stocks'] = {
        'operation/PAST/old': null,
        'dividend/PAST/old': 'unreadable history',
      };
      final raw = jsonEncode(old);
      final file = File('${dir.path}/old-account.json')..writeAsStringSync(raw);
      await IcloudStorage.commitStocks([], {}, {}, closed: []);
      expect(
        await BackupService.importAll(
          jsonDecode(await file.readAsString()) as Map<String, dynamic>,
          throwOnError: true,
        ),
        isTrue,
      );
      expect(await file.readAsString(), raw);
      final restored = await IcloudStorage.loadStockSnapshot();
      expect(restored.stocks.single.institutionId, 'IBKR');
      expect(restored.stocks.single.shares, 10);
      expect(restored.operations.keys, [held.positionKey]);
      final restoredTrade = restored.operations[held.positionKey]!.single;
      expect(restoredTrade.date, savedAt);
      expect(restoredTrade.operationTime, savedAt);
      expect(restoredTrade.executedAt, executedAt.toUtc());
      expect(
        restored.closed.single.operations.last.executedAt,
        executedAt.toUtc(),
      );
      expect(restored.dividends.keys, [held.positionKey]);
      expect(recordsToJson(restored.operations), exported['operationRecords']);
      expect(
        dividendRecordsToJson(restored.dividends),
        exported['dividendRecords'],
      );
      expect(
        restored.closed.map((p) => p.toJson()).toList(),
        exported['closedPositions'],
      );
      final rollback = File('${dir.path}/backup.bak');
      final before = await rollback.readAsBytes();
      final bad = jsonDecode(jsonEncode(exported));
      bad['operationRecords'][0]['records'][0]['amount'] =
          'invalid active amount';
      expect(await BackupService.importAll(bad), isFalse);
      expect(await rollback.readAsBytes(), before);
    }
  });

  test('普通导出跳过无归属分组，私有回滚仍保存完整原始账本', () async {
    final held = stock().copyWith(institutionId: 'IBKR');
    await IcloudStorage.commitStocks(
      [held],
      {
        held.positionKey: [trade()],
        'PAST': [trade()],
      },
      {
        'PAST': [dividend()],
      },
      closed: [],
    );
    final previous = await IcloudStorage.loadStockSnapshot();
    final portable = await exportFile('portable');
    expect((portable['operationRecords'] as List).length, 1);
    expect(portable['dividendRecords'], isEmpty);
    expect(await BackupService.importAll(portable, throwOnError: true), isTrue);
    expect(
      (await IcloudStorage.loadStockSnapshot()).operations.containsKey('PAST'),
      isFalse,
    );
    expect(await BackupService.rollbackFromBackup(throwOnError: true), isTrue);
    final restored = await IcloudStorage.loadStockSnapshot();
    expect(
      recordsToJson(restored.operations),
      recordsToJson(previous.operations),
    );
    expect(
      dividendRecordsToJson(restored.dividends),
      dividendRecordsToJson(previous.dividends),
    );
  });
}
