import 'research_sync.dart';
import '../ai/research/research_desk.dart';
import 'asset_history.dart';
import '../models/deposit_term.dart';
import '../models/asset_activity.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../config/app_config.dart';
import 'icloud_storage.dart';
import 'settings_service.dart';
import 'pro_service.dart';
import 'backup_export_policy.dart';
import '../services/serde/converters.dart';
import 'serde/closed_position.dart';
import 'serde/stock_ledger.dart';
import 'serde/stock_snapshot.dart';
import 'serde/replicated_document.dart';
import 'serde/reliable_profit_store.dart';

enum BackupScope { all, assets, research }

class EmptyResearchBackup implements Exception {}

/// 将股票、操作/股息记录、盈亏历史、手动资产及设置合并为 JSON 备份。
/// 资产总览只带加密货币美元汇总估值，不含逐币余额、交易所凭据、Pro 凭据或本机隐私偏好。
class BackupService {
  BackupService._();

  static const int _backupVersion = 4;

  // 旧客户端按代码归并持仓。即使已清除归属，仍须保留独立键和历史变更。
  static bool _usesAccounts(StockSnapshot snapshot) =>
      [
        ...snapshot.stocks,
        ...snapshot.closed.map((p) => p.stock),
      ].any((s) => s.positionId != null || s.institutionId != null) ||
      [
        ...snapshot.operations.values,
        ...snapshot.closed.map((p) => p.operations),
      ].any((rows) => rows.any((r) => r.adjustment?.accountChanged == true));

  /// 导出支持备份的数据为统一 JSON Map，须先通过 Pro 权益检查。
  static Future<Map<String, dynamic>> exportAll({
    BackupScope scope = BackupScope.all,
  }) => _snapshot(rollback: false, scope: scope);

  static Map<String, List<T>>? _heldRecords<T>(
    Map<String, List<T>>? records,
    Set<String> positions,
  ) => records == null
      ? null
      : {
          for (final entry in records.entries)
            if (positions.contains(entry.key)) entry.key: entry.value,
        };

  // 普通导入先按持仓键筛选，再解析记录正文。无归属历史不阻断有效账本。
  static List<Map<String, dynamic>> _recordGroups(
    Object raw,
    Set<String>? positions,
  ) {
    if (raw is! List) throw const FormatException('Invalid record groups');
    final result = <Map<String, dynamic>>[];
    for (final item in raw) {
      if (item is! Map ||
          item['symbol'] is! String ||
          (item['symbol'] as String).isEmpty) {
        throw const FormatException('Invalid record group identity');
      }
      if (positions == null || positions.contains(item['symbol'])) {
        result.add(item.cast<String, dynamic>());
      }
    }
    return result;
  }

  static void _ignoreDetachedRecovery(
    Map<String, dynamic> archive,
    Set<String> positions,
  ) {
    final stocks = archive['stocks'];
    if (stocks is! Map) return;
    archive['stocks'] = {
      for (final entry in stocks.entries)
        if (entry.key is! String ||
            !const [
              'operation',
              'dividend',
            ].contains((entry.key as String).split('/').first) ||
            (entry.key as String).split('/').length < 2 ||
            positions.contains(
              Uri.decodeComponent((entry.key as String).split('/')[1]),
            ))
          entry.key: entry.value,
    };
  }

  static Future<Map<String, dynamic>> _snapshot({
    required bool rollback,
    required BackupScope scope,
  }) async {
    ProService.instance.requirePro();
    final research = scope == BackupScope.assets
        ? null
        : await ResearchSync.export();
    if (scope == BackupScope.research) {
      if (!rollback && research!.isEmpty) throw EmptyResearchBackup();
      // Version 2 permits partial backups. Never write empty ledger fields here.
      return {
        'version': 2,
        'exportedAt': DateTime.now().toIso8601String(),
        'appVersion': AppConfig.appVersion,
        'research': research,
      };
    }
    final original = await IcloudStorage.loadStockSnapshot();
    final positions = original.stocks.map((s) => s.positionKey).toSet();
    final snapshot = rollback
        ? original
        : StockSnapshot(
            original.stocks,
            _heldRecords(original.operations, positions)!,
            _heldRecords(original.dividends, positions)!,
            closed: original.closed,
          );
    final settings = await SettingsService.getAll()
      ..remove(SettingsService.keySyncSettings);
    final assets = await IcloudStorage.loadAssets();
    final profits = await IcloudStorage.exportProfitHistory();
    final recovery = await IcloudStorage.exportRecoveryArchive();
    if (!rollback) {
      _ignoreDetachedRecovery(recovery, positions);
    }
    final accounts = _usesAccounts(snapshot);

    return {
      'version': accounts
          ? 4
          : snapshot.closed.isEmpty
          ? 2
          : 3,
      'closedPositions': snapshot.closed.map((p) => p.toJson()).toList(),
      'exportedAt': DateTime.now().toIso8601String(),
      'appVersion': AppConfig.appVersion,
      'stocks': stocksToJson(snapshot.stocks),
      'operationRecords': recordsToJson(snapshot.operations),
      'dividendRecords': dividendRecordsToJson(snapshot.dividends),
      'settings': settings,
      if (research != null && (rollback || research.isNotEmpty))
        'research': research,
      'portfolioHistory': [
        for (final day in await IcloudStorage.portfolioDays())
          day.toJson()..remove('ledgerRevision'),
      ],
      'profitHistory': profits,
      'syncRecovery': recovery,
      'assets': assetsToJson(assets),
      'assetActivity': (await IcloudStorage.loadAssetActivity())
          .map((r) => r.toJson())
          .toList(),
    };
  }

  // A legacy ledger with no profit history cannot inherit another portfolio’s session.
  static Map<String, dynamic> _withoutSession(Map<String, dynamic> profits) => {
    'daily': profits['daily'],
    'intraday': const [],
    'baselines': const [],
  };

  /// 将数据导出为 JSON 并写入指定路径
  static Future<bool> exportToFile(
    String path, {
    BackupScope scope = BackupScope.all,
    bool throwOnError = false,
  }) async {
    ProService.instance.requirePro();
    Directory? temporary;
    try {
      final destination = await BackupExportPolicy.destination(path);
      if (destination == null) {
        if (throwOnError) {
          throw const ProtectedBackupDestination();
        }
        return false;
      }
      final data = await exportAll(scope: scope);
      final jsonStr = const JsonEncoder.withIndent('  ').convert(data);
      // 在目标目录内原子替换，避免直接截断现有文件或写穿硬链接别名。
      temporary = await File(destination).parent.createTemp('.iassets-export-');
      final file = File('${temporary.path}/backup.json');
      await file.writeAsString(jsonStr, flush: true);
      ProService.instance.requirePro();
      if (await BackupExportPolicy.destination(destination) != destination) {
        return false;
      }
      await file.rename(destination);
      debugPrint('[Backup] ===> 导出成功: $path');
      return true;
    } catch (e) {
      debugPrint('[Backup] ===> 导出失败: $e');
      if (throwOnError) rethrow;
      return false;
    } finally {
      if (temporary != null) {
        try {
          await temporary.delete(recursive: true);
        } on FileSystemException {
          debugPrint('[Backup] ===> 导出临时目录清理失败');
        }
      }
    }
  }

  /// 从 JSON 数据导入所有内容（先备份当前数据）
  static Future<bool> importAll(
    Map<String, dynamic> data, {
    bool throwOnError = false,
    BackupScope scope = BackupScope.all,
  }) =>
      _restore(data, scope: scope, throwOnError: throwOnError, rollback: false);

  static Future<bool> _restore(
    Map<String, dynamic> data, {
    BackupScope scope = BackupScope.all,
    required bool throwOnError,
    required bool rollback,
  }) async {
    ProService.instance.requirePro();
    try {
      var version = data['version'] as int?;
      if (version == null || version < 1 || version > _backupVersion) {
        debugPrint('[Backup] ===> 不支持的备份版本: $version');
        if (throwOnError) {
          throw const FormatException('Unsupported backup version');
        }
        return false;
      }

      final selected = contents(data, scope);
      if (selected == null) {
        throw const FormatException('Missing backup section');
      }
      if (selected == BackupScope.research) {
        if (!rollback &&
            data['research'] is Map &&
            (data['research'] as Map).isEmpty) {
          throw const FormatException('Empty research');
        }
        version = 2;
        data = {'version': version, 'research': data['research']};
      } else if (selected == BackupScope.assets) {
        data = Map.of(data)..remove('research');
      }
      // 图片字段与股票正文先校验，坏图片备份不能覆盖现有回滚备份。
      final closed = (data['closedPositions'] as List?)
          ?.map(
            (item) =>
                ClosedPosition.fromJson((item as Map).cast<String, dynamic>()),
          )
          .toList();
      if ((version >= 3 && closed == null) ||
          (closed != null &&
              closed.map((p) => p.id).toSet().length != closed.length)) {
        throw const FormatException('Invalid closed positions');
      }
      final importedStocks = data['stocks'] == null
          ? null
          : stocksFromJson(
              (data['stocks'] as List)
                  .map((r) => (r as Map).cast<String, dynamic>())
                  .toList(),
            );

      final importedPositions = rollback
          ? null
          : importedStocks?.map((s) => s.positionKey).toSet();

      // 校正快照必须先完整解析，不能先覆盖股票再发现记录损坏。
      final importedOperations = data['operationRecords'] == null
          ? null
          : recordsFromJson(
              _recordGroups(data['operationRecords'], importedPositions),
            );

      // 先解析实际到账额，不能覆盖股票后才发现新字段损坏。
      final importedDividends = data['dividendRecords'] == null
          ? null
          : dividendRecordsFromJson(
              _recordGroups(data['dividendRecords'], importedPositions),
            );

      // 分账户备份是完整账本，不能把缺失的分组与本机旧记录拼接。
      if (version == 4 &&
          (importedStocks == null ||
              importedOperations == null ||
              importedDividends == null)) {
        throw const FormatException('Incomplete account backup');
      }
      final incoming = StockSnapshot(
        importedStocks ?? const [],
        importedOperations ?? const {},
        importedDividends ?? const {},
        closed: closed ?? const [],
      );
      if (version < 4 && _usesAccounts(incoming)) {
        throw const FormatException('Invalid account backup version');
      }
      if (version == 4) StockLedger.validate(incoming.entities);

      final importedAssets = data['assets'] == null
          ? null
          : assetsFromJson(
              (data['assets'] as List)
                  .map((e) => (e as Map).cast<String, dynamic>())
                  .toList(),
            );
      final importedActivity = data['assetActivity'] == null
          ? <AssetActivity>[]
          : (data['assetActivity'] as List)
                .map(
                  (r) => AssetActivity.fromJson(
                    (r as Map).cast<String, dynamic>(),
                  ),
                )
                .toList();
      // Reject malformed settlement snapshots before replacing any account.
      if (importedActivity.any((row) => row.action == DepositTerm.action)) {
        DepositTerm.collect(importedAssets ?? [], importedActivity);
      }
      if (data['settings'] != null &&
          data['settings'] is! Map<String, dynamic>) {
        throw const FormatException('Invalid imported settings');
      }
      // 拒绝 NaN、Infinity 和不能序列化的备份对象，再创建回滚备份。
      jsonEncode(data);

      final portfolio = data.containsKey('portfolioHistory')
          ? AssetHistory.parseBackup(data['portfolioHistory'])
          : null;
      final history = (data['profitHistory'] as Map?)?.cast<String, dynamic>();
      if (history != null) ReliableProfitStore.parseBackup(history);

      final archive = data['syncRecovery'] == null
          ? null
          : Map<String, dynamic>.from(data['syncRecovery'] as Map);
      if (archive != null) {
        if (!rollback && importedPositions != null) {
          _ignoreDetachedRecovery(archive, importedPositions);
        }
        for (final scope in archive.values) {
          ReplicatedDocument.fromJson({
            'schema': 1,
            'records': <String, dynamic>{},
            'conflicts': scope,
          });
        }
      }

      final research = data['research'] as Map<String, dynamic>?;
      if (research != null) {
        if (ResearchDesk.shared.working) {
          throw StateError('Research in progress');
        }
        await ResearchSync.validate(research);
      }
      if (research != null) await ResearchSync.finishImport();
      // 原子导入期间暂停云端发布，进程中断由日志恢复。
      await IcloudStorage.importAtomically(() async {
        // 备份当前数据到 .bak
        await _backupCurrent(selected);
        ProService.instance.requirePro();

        if (closed != null ||
            data['stocks'] != null ||
            data['operationRecords'] != null ||
            data['dividendRecords'] != null) {
          final current = data['stocks'] == null
              ? await IcloudStorage.loadStocks()
              : null;
          final stocks = importedStocks ?? current!.$1;
          final positions = stocks.map((s) => s.positionKey).toSet();
          await IcloudStorage.commitStocks(
            stocks,
            rollback
                ? importedOperations
                : _heldRecords(importedOperations, positions),
            rollback
                ? importedDividends
                : _heldRecords(importedDividends, positions),
            closed: closed,
          );
        }

        // 导入设置
        if (data['settings'] != null) {
          final settings = data['settings'] as Map<String, dynamic>;
          await SettingsService.applyAll(
            {...settings}..remove(SettingsService.keySyncSettings),
          );
        }

        // 导入资产
        if (data['assets'] != null) {
          await IcloudStorage.saveAssets(
            importedAssets!,
            requireSuccess: true,
            restoredActivity: importedActivity,
          );
        }

        // Older backups have no portfolio field. An absent section must not erase history.
        if (portfolio != null) await IcloudStorage.restorePortfolio(portfolio);
        if (history != null) {
          await IcloudStorage.importProfitHistory(history);
        } else if (importedStocks != null || importedOperations != null) {
          // A legacy stock import cannot inherit this device's previous session.
          await IcloudStorage.importProfitHistory(
            _withoutSession(await IcloudStorage.exportProfitHistory()),
          );
        }

        if (archive != null) {
          if (!rollback && importedPositions == null) {
            _ignoreDetachedRecovery(
              archive,
              (await IcloudStorage.loadStockSnapshot()).stocks
                  .map((s) => s.positionKey)
                  .toSet(),
            );
          }
          await IcloudStorage.importRecoveryArchive(archive);
        }
        if (research != null) await ResearchSync.stage(research);
      });
      if (research != null) await ResearchSync.finishImport();
      await IcloudStorage.syncAfterImport(
        researchOnly: selected == BackupScope.research,
        includeResearch: selected != BackupScope.assets,
      );
      return true;
    } catch (e) {
      debugPrint('[Backup] ===> 导入失败: $e');
      if (throwOnError) rethrow;
      return false;
    }
  }

  /// 备份当前数据到 .bak 文件（用于导入失败时回滚）
  static Future<void> _backupCurrent(BackupScope scope) async {
    try {
      final data = await _snapshot(rollback: true, scope: scope);
      final jsonStr = jsonEncode({'scope': scope.name, ...data});
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/backup.bak');
      ProService.instance.requirePro();
      final pending = File('${file.path}.tmp');
      await pending.writeAsString(jsonStr, flush: true);
      await pending.rename(file.path);
    } catch (e) {
      debugPrint('[Backup] ===> 备份当前数据失败: $e');
      rethrow;
    }
  }

  static BackupScope? contents(Map<String, dynamic> data, BackupScope scope) {
    final assets = scope != BackupScope.research && _hasAssets(data);
    final research = scope != BackupScope.assets && data['research'] != null;
    if (assets) return research ? BackupScope.all : BackupScope.assets;
    return research ? BackupScope.research : null;
  }

  /// 校验导入数据格式是否有效
  static bool validateImportData(Map<String, dynamic> data) {
    if (data['version'] == null) return false;
    // 至少包含一项有效数据
    return contents(data, BackupScope.all) != null;
  }

  static bool _hasAssets(Map<String, dynamic> data) {
    return data['closedPositions'] != null ||
        data['stocks'] != null ||
        data['operationRecords'] != null ||
        data['dividendRecords'] != null ||
        data['settings'] != null ||
        data['assets'] != null ||
        data['portfolioHistory'] != null ||
        data['profitHistory'] != null;
  }

  static Future<bool> hasRollbackBackup() async =>
      await rollbackScope() != null;

  // Read only the ASCII prefix. Older files have no scope and are offered globally.
  static Future<BackupScope?> rollbackScope() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/backup.bak');
      if (!await file.exists()) return null;
      final handle = await file.open();
      try {
        final prefix = String.fromCharCodes(await handle.read(32));
        return BackupScope.values.firstWhere(
          (s) => prefix.startsWith('{"scope":"${s.name}"'),
          orElse: () => BackupScope.all,
        );
      } finally {
        await handle.close();
      }
    } on FileSystemException {
      return null;
    }
  }

  /// 从 .bak 文件回滚到上次导入前的数据
  static Future<bool> rollbackFromBackup({
    bool throwOnError = false,
    BackupScope scope = BackupScope.all,
  }) async {
    ProService.instance.requirePro();
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/backup.bak');
      if (!await file.exists()) return false;
      final jsonStr = await file.readAsString();
      final data = jsonDecode(jsonStr) as Map<String, dynamic>;
      if (!validateImportData(data)) return false;
      if (scope != BackupScope.all &&
          contents(data, BackupScope.all) != scope) {
        return false;
      }
      return await _restore(data, throwOnError: throwOnError, rollback: true);
    } catch (e) {
      debugPrint('[Backup] ===> 回滚失败: $e');
      if (throwOnError) rethrow;
      return false;
    }
  }
}
