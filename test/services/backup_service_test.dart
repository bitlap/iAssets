import 'package:assets/utils/custom_stock_image.dart';
import 'package:assets/utils/trading_day_util.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/stock_data_manager.dart';
import 'package:assets/utils/stock_calculator.dart';

import '../support/pro_fixtures.dart';

import 'dart:convert';
import 'dart:io';

import 'package:assets/models/asset_account.dart';
import 'package:assets/services/backup_service.dart';
import 'package:assets/services/backup_export_policy.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/serde/converters.dart';
import 'package:assets/services/settings_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUpAll(() async => dir = await initializeTestStorage());
  tearDownAll(() => dir.deleteSync(recursive: true));
  setUp(() async {
    await setTestPro();
    for (final file in dir.listSync()) {
      file.deleteSync(recursive: true);
    }
    await SettingsService.reload();
  });
  Map<String, dynamic> bundle(String symbol, double balance) => {
    'version': 1,
    'stocks': stocksToJson([
      StockCalculator.recalculateFromRecords(stock(symbol: symbol), [
        trade(fee: 1.25),
      ]),
    ]),
    'operationRecords': recordsToJson({
      symbol: [trade(fee: 1.25)],
    }),
    'dividendRecords': dividendRecordsToJson({
      symbol: [dividend()],
    }),
    'settings': {'default_currency': 'HKD', 'theme_mode': 'dark'},
    'assets': assetsToJson([
      CashAccount(
        id: 'cash',
        balance: balance,
        currency: 'USD',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    ]),
  };
  Future<void> expectRestored(Map<String, dynamic> expected) async {
    final exported = await BackupService.exportAll();
    for (final key in [
      'stocks',
      'operationRecords',
      'dividendRecords',
      'assets',
      'settings',
    ]) {
      expect(exported[key], expected[key], reason: 'restored $key');
    }
    expect(exported['version'], 2);
    expect(DateTime.tryParse(exported['exportedAt'] as String), isNotNull);
  }

  test('backup includes migrated custom stock images, restores without cache and rejects malformed images', () async {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAFElEQVR4nGP8z8Dwn4GBgYGJAQoAHxcCAk+Uzr4AAAAASUVORK5CYII=',
    );
    final encoded = await CustomStockImage.encode(png);
    await IcloudStorage.saveStocks(
      [stock(symbol: 'CUSTOM', custom: true)],
      {},
      {},
    );
    await Directory('${dir.path}/logos').create();
    await File('${dir.path}/logos/CUSTOM.png').writeAsBytes(png);
    final exported = await BackupService.exportAll();
    expect((exported['stocks'] as List).single['customLogo'], encoded);
    await Directory('${dir.path}/logos').delete(recursive: true);
    await IcloudStorage.saveStocks([], {}, {});
    expect(await BackupService.importAll(exported, throwOnError: true), isTrue);
    expect((await IcloudStorage.loadStocks()).$1.single.customLogo, encoded);
    expect(await Directory('${dir.path}/logos').exists(), isFalse);
    // 文件携带实际图片内容，不引用原设备路径；普通股 logo 缓存不进入备份。
    expect(jsonEncode(exported), isNot(contains(dir.path)));
    final backup = File('${dir.path}/backup.bak');
    final before = await backup.readAsString();
    final corrupt = <String, dynamic>{
      ...exported,
      'stocks': [
        {
          ...((exported['stocks'] as List).single as Map)
              .cast<String, dynamic>(),
          'customLogo': 'bad!',
        },
      ],
    };
    expect(await BackupService.importAll(corrupt), isFalse);
    expect(await backup.readAsString(), before);
    expect((await IcloudStorage.loadStocks()).$1.single.customLogo, encoded);
  });

  test('旧股票备份导入后首笔有效行情重新起算，回滚完整还原日内记录', () async {
    await IcloudStorage.recordProfitIfNeeded(100, 'USD');
    await IcloudStorage.recordProfitIfNeeded(104, 'USD');
    final original = await IcloudStorage.exportProfitHistory();
    expect(
      await BackupService.importAll(bundle('NEW', 100), throwOnError: true),
      isTrue,
    );
    expect((await IcloudStorage.loadTodayProfit()).points, isEmpty);
    expect(await IcloudStorage.loadTodayBaseline(), isNull);
    await IcloudStorage.recordProfitIfNeeded(double.nan, 'USD');
    expect(await IcloudStorage.loadTodayBaseline(), isNull);
    await IcloudStorage.recordProfitIfNeeded(20, 'USD');
    final today = await IcloudStorage.loadTodayProfit();
    expect(today.day, TradingDayUtil.tradingDayKey(DateTime.now()));
    expect(today.baseline, 20);
    expect(today.points.single.totalProfit, 20);
    expect(await BackupService.rollbackFromBackup(throwOnError: true), isTrue);
    expect(await IcloudStorage.exportProfitHistory(), original);
  });

  test('单独导入设置或资产不清除日内曲线', () async {
    await IcloudStorage.recordProfitIfNeeded(100, 'USD');
    final original = await IcloudStorage.exportProfitHistory();
    for (final field in ['settings', 'assets']) {
      expect(
        await BackupService.importAll({
          'version': 1,
          field: bundle('NEW', 5)[field],
        }, throwOnError: true),
        isTrue,
      );
      expect(await IcloudStorage.exportProfitHistory(), original);
    }
  });

  test('普通备份保留收盘补录、盘中点和基线', () async {
    for (final amount in [10.0, 15.0]) {
      await IcloudStorage.recordProfitIfNeeded(
        amount,
        'USD',
        holdingProfit: amount + 5,
        holdingDividends: 4,
      );
    }
    await IcloudStorage.saveDailyProfitHistory([
      ProfitSnapshot(
        time: DateTime.utc(2026, 12, 22, 22),
        totalProfit: 25,
        holdingProfit: 30,
        holdingDividends: 5,
        closingRates: {'USD': 1},
      ),
    ]);
    final backup = await BackupService.exportAll();
    final history = backup['profitHistory'] as Map;
    expect(history['intraday'], isNotEmpty);
    expect(history['baselines'], isNotEmpty);
    expect((history['daily'] as List).single['holdingProfit'], 30);
    expect(await BackupService.importAll(backup, throwOnError: true), isTrue);
    expect((await IcloudStorage.loadTodayProfit()).baseline, 10);
    final restored = await StockDataManager.loadDailyProfitHistory();
    expect(restored.single.holdingAmount(true), 35);
    await IcloudStorage.recordProfitIfNeeded(
      16,
      'USD',
      holdingProfit: 21,
      holdingDividends: 4,
    );
    expect(
      (await StockDataManager.loadDailyProfitHistory()).single.holdingAmount(
        true,
      ),
      35,
    );
  });

  test(
    'external backup restores intraday data and baselines when supplied',
    () async {
      final profit = {
        'daily': [
          {'time': '2026-12-11T14:00:00.000Z', 'totalProfit': -12.0},
          {
            'time': '2026-12-12T14:00:00.000Z',
            'totalProfit': -10.0,
            'holdingProfit': -3.0,
            'holdingDividends': 5.0,
          },
        ],
        'intraday': [
          {'time': '2026-12-13T14:00:00.000Z', 'totalProfit': 20.0},
        ],
        'baselines': [
          {'day': '2026-12-13', 'baseline': 5.0, 'currency': 'USD'},
        ],
      };
      await IcloudStorage.importProfitHistory(profit);
      final backup = await BackupService.exportAll();
      final portable = {...profit, 'intraday': [], 'baselines': []};
      expect(backup['profitHistory'], profit);
      expect((backup['syncRecovery'] as Map).containsKey('profits'), isTrue);
      await IcloudStorage.importProfitHistory({
        'daily': [],
        'intraday': [],
        'baselines': [],
      });
      expect(await BackupService.importAll(backup, throwOnError: true), isTrue);
      expect(await IcloudStorage.exportProfitHistory(), profit);
      await IcloudStorage.recordProfitIfNeeded(100, 'USD');
      expect(
        await BackupService.importAll({
          ...backup,
          'profitHistory': profit,
        }, throwOnError: true),
        isTrue,
      );
      expect(await IcloudStorage.exportProfitHistory(), profit);
      await IcloudStorage.recordProfitIfNeeded(100, 'USD');
      expect(await BackupService.importAll(bundle('OLD', 20)), isTrue);
      expect(await IcloudStorage.exportProfitHistory(), portable);
      final rollback = File('${dir.path}/backup.bak');
      final previous = await rollback.readAsString();
      expect(
        await BackupService.importAll({
          'version': 2,
          'profitHistory': {'daily': 'bad', 'intraday': [], 'baselines': []},
        }),
        isFalse,
      );
      expect(await rollback.readAsString(), previous);
      expect(await IcloudStorage.exportProfitHistory(), portable);
    },
  );

  test('export refuses anonymous replica files and nested paths inside system replica directories', () async {
    for (final name in [
      'research_sync_state.json.replicas',
      'stock_state.json.replicas',
      'asset_sync_state.json.replicas',
      'settings_sync_state.json.replicas',
      'profit_sync_state.json.replicas',
    ]) {
      final folder = await Directory('${dir.path}/$name/nested')
          .create(recursive: true);
      final target = File('${folder.path}/anonymous-device.json');
      await target.writeAsString('original');
      expect(await BackupService.exportToFile(target.path), isFalse);
      await expectLater(
        BackupService.exportToFile(target.path, throwOnError: true),
        throwsA(isA<ProtectedBackupDestination>()),
      );
      expect(await target.readAsString(), 'original');
    }
  });

  test('格式2保留实际到账，格式1可导入，非法到账在覆盖前拒绝', () async {
    final before = bundle('BEFORE', 1000);
    expect(await BackupService.importAll(before), isTrue);
    final record =
        (before['dividendRecords'] as List).first['records'][0] as Map;
    record['receivedAmount'] = 17.424321;
    record['announcementId'] = 'dividend-announcement';
    expect(await BackupService.importAll({...before, 'version': 2}), isTrue);
    await expectRestored(before);
    final invalid = bundle('AFTER', 10);
    (invalid['dividendRecords'] as List).first['records'][0]['receivedAmount'] =
        -1;
    expect(await BackupService.importAll(invalid), isFalse);
    await expectRestored(before);
    expect(await BackupService.importAll({...before, 'version': 3}), isFalse);
  });
  test('股息统计按记录币种换算实际到账，编辑可恢复原计算金额', () {
    final security = stock(symbol: 'HK-HOLDING', currency: 'HKD');
    final actual = DividendRecord(
      date: DateTime(2026, 1, 1),
      amount: .123456,
      shares: 10,
      taxRate: .1,
      currency: 'USD',
      receivedAmount: 1.044321,
    );
    final overview = StockCalculator.calculateGlobalDividendOverview(
      [security],
      {},
      {
        security.symbol: [actual],
      },
      'HKD',
    );
    expect(overview.totalAfterTaxDividends, closeTo(1.044321 * 8, 1e-9));
    expect(
      actual.copyWith(clearReceivedAmount: true).afterTaxAmount,
      closeTo(.123456 * 10 * .9, 1e-12),
    );
    expect(() => actual.copyWith(receivedAmount: -1), throwsFormatException);
  });

  test('损坏的校正快照在覆盖任何数据前拒绝导入', () async {
    final before = bundle('BEFORE', 1000);
    expect(await BackupService.importAll(before), isTrue);
    final invalid = bundle('AFTER', 2000);
    final operation =
        ((invalid['operationRecords'] as List).single['records'] as List).single
            as Map;
    operation['action'] = 'adjust'; // 故意缺少必需的校正快照。
    expect(await BackupService.importAll(invalid), isFalse);
    await expectRestored(before);
  });

  test('持仓校正随完整备份导入导出，恢复后的股数成本及历史股息一致', () async {
    final corrected = OperationRecord(
      date: DateTime.utc(2026, 2),
      type: 'positionAdjustment',
      description: '',
      action: TradeAction.adjust,
      amount: 0,
      shares: 0,
      adjustment: const PositionAdjustment(
        beforeShares: 10,
        beforeCost: 100,
        shares: 12,
        cost: 120,
        referencePrice: 12,
      ),
    );
    final data = bundle('TEST', 1000);
    data['operationRecords'] = recordsToJson({
      'TEST': [corrected, trade()],
    });
    expect(await BackupService.importAll(data), isTrue);
    final exported = await BackupService.exportAll();
    expect(exported['operationRecords'], data['operationRecords']);
    expect(await BackupService.importAll(exported), isTrue);
    final loaded = await StockDataManager.loadStocks();
    expect(loaded.$1.single.shares, 12);
    expect(
      StockCalculator.calculateRecordStats(loaded.$2['TEST']!).netCost,
      120,
    );
    expect(loaded.$3['TEST']!.single.shares, 10);
  });

  test(
    'full backup import and export retain all core data categories',
    () async {
      final data = bundle('ORIGINAL', 123.45);
      expect(await BackupService.importAll(data), isTrue);
      await expectRestored(data);
      final file = '${dir.path}/export.json';
      expect(await BackupService.exportToFile(file), isTrue);
      final exported =
          jsonDecode(File(file).readAsStringSync()) as Map<String, dynamic>;
      expect(exported['stocks'], data['stocks']);
      expect(exported['assets'], data['assets']);
    },
  );
  test('rollback restores the state before an overwrite', () async {
    final original = bundle('ORIGINAL', 100);
    expect(await BackupService.importAll(original), isTrue);
    expect(await BackupService.importAll(bundle('REPLACEMENT', 999)), isTrue);
    expect((await IcloudStorage.loadStocks()).$1.single.symbol, 'REPLACEMENT');
    expect(await BackupService.hasRollbackBackup(), isTrue);
    expect(await BackupService.rollbackFromBackup(), isTrue);
    await expectRestored(original);
  });
  test(
    'unsupported and missing versions leave current state untouched',
    () async {
      final original = bundle('ORIGINAL', 100);
      await BackupService.importAll(original);
      expect(
        await BackupService.importAll({'version': 999, 'stocks': []}),
        isFalse,
      );
      expect(await BackupService.importAll({'stocks': []}), isFalse);
      await expectRestored(original);
    },
  );
  test('partial import only replaces supplied categories', () async {
    final original = bundle('ORIGINAL', 100);
    await BackupService.importAll(original);
    final newAssets = assetsToJson([
      CashAccount(
        id: 'new',
        balance: 20,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    ]);
    expect(
      await BackupService.importAll({'version': 1, 'assets': newAssets}),
      isTrue,
    );
    await expectRestored({...original, 'assets': newAssets});
  });
  test('missing, corrupt and invalid rollback files fail safely', () async {
    expect(await BackupService.hasRollbackBackup(), isFalse);
    expect(await BackupService.rollbackFromBackup(), isFalse);
    final file = File('${dir.path}/backup.bak');
    file.writeAsStringSync('{broken');
    expect(await BackupService.rollbackFromBackup(), isFalse);
    file.writeAsStringSync('{"version":1}');
    expect(await BackupService.rollbackFromBackup(), isFalse);
  });
  test('export reports failure for an unwritable destination', () async {
    expect(
      await BackupService.exportToFile('${dir.path}/missing/export.json'),
      isFalse,
    );
  });
  test('导出拒绝所有内部文件名及大小写和临时副本，不修改原文件', () async {
    for (final name in BackupExportPolicy.reservedFileNames) {
      final file = File('${dir.path}/$name');
      await file.writeAsString('internal-$name');
      for (final candidate in [name, name.toUpperCase(), '$name.tmp.json']) {
        expect(
          await BackupService.exportToFile('${dir.path}/$candidate'),
          isFalse,
          reason: candidate,
        );
        expect(await file.readAsString(), 'internal-$name', reason: name);
      }
      await file.delete();
      expect(await BackupService.exportToFile(file.path), isFalse);
      expect(await file.exists(), isFalse);
    }
  });
  test('普通备份可导出和覆盖，完成后没有导出临时目录', () async {
    final file = File('${dir.path}/stocks_backup.json');
    await file.writeAsString('old backup');
    expect(await BackupService.exportToFile(file.path), isTrue);
    expect((jsonDecode(await file.readAsString()) as Map)['version'], 2);
    expect(
      dir.listSync().where((e) => e.path.contains('.iassets-export-')),
      isEmpty,
    );
  });
  test('不能通过符号链接别名覆盖内部文件', () async {
    final original = File('${dir.path}/records.json');
    await original.writeAsString('[]');
    final alias = Link('${dir.path}/holiday.json');
    await alias.create(original.path);
    expect(await BackupService.exportToFile(alias.path), isFalse);
    expect(await original.readAsString(), '[]');
    expect(await alias.exists(), isTrue);
  }, skip: Platform.isWindows);
  test('不能通过同目录硬链接别名覆盖内部文件', () async {
    final original = File('${dir.path}/stocks.json');
    await original.writeAsString('[]');
    final alias = '${dir.path}/holiday.json';
    final linked = await Process.run('ln', [original.path, alias]);
    expect(linked.exitCode, 0);
    expect(await BackupService.exportToFile(alias), isFalse);
    expect(await original.readAsString(), '[]');
    expect(await File(alias).readAsString(), '[]');
  }, skip: Platform.isWindows);
  test('文件名校验补齐json后检查，拒绝目录路径并保留普通名称', () {
    for (final name in [
      'stocks',
      ' Stocks.JSON ',
      'records',
      '../stocks',
      'dir/backup',
      r'dir\backup',
      'settings.json.tmp',
    ]) {
      expect(BackupExportPolicy.fileNameForInput(name), isNull, reason: name);
    }
    expect(BackupExportPolicy.fileNameForInput(' weekly '), 'weekly.json');
    expect(BackupExportPolicy.fileNameForInput('Weekly.JSON'), 'Weekly.json');
    expect(
      BackupExportPolicy.fileNameForInput('records_backup.json'),
      'records_backup.json',
    );
  });
  test('持久化文件名注册表新增文件时也必须加入导出保护', () {
    final source = File('lib/services/serde/file_io.dart').readAsStringSync();
    final names = RegExp(r"const String \w+ = '([^']+)';").allMatches(source);
    expect(names, isNotEmpty);
    for (final name in names) {
      expect(
        BackupExportPolicy.isReservedName(name[1]!),
        isTrue,
        reason: name[1],
      );
    }
  });
  test('empty data can be exported and validated for later import', () async {
    final data = await BackupService.exportAll();
    expect(BackupService.validateImportData(data), isTrue);
    expect(data['stocks'], isEmpty);
    expect(data['operationRecords'], isEmpty);
    expect(data['dividendRecords'], isEmpty);
    expect(data['assets'], isEmpty);
    expect(BackupService.validateImportData({}), isFalse);
    expect(BackupService.validateImportData({'version': 1}), isFalse);
  });
}
