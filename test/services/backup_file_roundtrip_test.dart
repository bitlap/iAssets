import 'dart:convert';
import 'dart:io';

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

  test('旧版账本保留已删除股票的历史分组，升级并添加账户后仍能导入同版导出的备份', () async {
    await IcloudStorage.commitStocks([], {}, {}, closed: []);
    final original = stock();
    final legacy = <String, dynamic>{
      'version': 2,
      'stocks': stocksToJson([original]),
      'operationRecords': recordsToJson({
        original.symbol: [trade()],
        'PAST': [trade()],
      }),
      'dividendRecords': dividendRecordsToJson({
        'PAST': [dividend()],
      }),
    };
    expect(await BackupService.importAll(legacy, throwOnError: true), isTrue);
    final saved = await IcloudStorage.loadStockSnapshot();
    await IcloudStorage.commitStocks(
      [saved.stocks.single.copyWith(institutionId: 'IBKR')],
      saved.operations,
      saved.dividends,
      base: saved,
    );
    final exported = await exportFile('legacy');
    expect(exported['version'], 4);
    expect((exported['detachedRecordDigests'] as Map).keys, ['PAST']);
    // 已经导出的 TestFlight 文件只有原来的记录数组。
    final previous = {...exported}..remove('detachedRecordDigests');
    expect(await BackupService.importAll(previous, throwOnError: true), isTrue);
    final rollback = File('${dir.path}/backup.bak');
    final before = await rollback.readAsBytes();
    for (final source in [previous, exported]) {
      final bad = jsonDecode(jsonEncode(source));
      bad['dividendRecords'][0]['records'][0]['amount'] = 9.99;
      expect(await BackupService.importAll(bad), isFalse);
      expect(await rollback.readAsBytes(), before);
    }
    // 旧文件无法核对时不能擅自恢复，新导出可在空账本上恢复。
    await IcloudStorage.commitStocks([], {}, {}, closed: []);
    expect(await BackupService.importAll(previous), isFalse);
    expect(await rollback.readAsBytes(), before);
    expect(await BackupService.importAll(exported, throwOnError: true), isTrue);
    Future<void> verify() async {
      final restored = await IcloudStorage.loadStockSnapshot();
      expect(restored.stocks.single.institutionId, 'IBKR');
      expect(restored.stocks.single.shares, 10);
      expect(recordsToJson(restored.operations), exported['operationRecords']);
      expect(
        dividendRecordsToJson(restored.dividends),
        exported['dividendRecords'],
      );
    }

    await verify();
    expect(await BackupService.importAll(legacy, throwOnError: true), isTrue);
    expect(await BackupService.rollbackFromBackup(throwOnError: true), isTrue);
    await verify();
  });
}
