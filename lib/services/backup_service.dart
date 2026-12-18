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

/// 将股票、操作/股息记录、盈亏历史、手动资产及设置合并为 JSON 备份。
/// 不包含交易所凭据/余额、Pro 凭据或本机隐私偏好。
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
  static Future<Map<String, dynamic>> exportAll() => _snapshot(rollback: false);

  // 旧版分文件保存，可能保留已无持仓的交易或股息。原键和正文均保留，
  // 单独校验这些分组，不能按股票代码猜测它们属于哪个交易账户。
  static Map<String, String> _detachedRecords(StockSnapshot snapshot) {
    final held = snapshot.stocks.map((s) => s.positionKey).toSet();
    final detached = <String, String>{};
    for (final key in {
      ...snapshot.operations.keys,
      ...snapshot.dividends.keys,
    }) {
      if (held.contains(key)) continue;
      final trades = snapshot.operations[key];
      final dividends = snapshot.dividends[key];
      detached[key] = storageFingerprint({
        if (trades != null) 'operations': recordsToJson({key: trades}),
        if (dividends != null)
          'dividends': dividendRecordsToJson({key: dividends}),
      });
    }
    return detached;
  }

  // Only the private rollback file is an exact image of the live session.
  static Future<Map<String, dynamic>> _snapshot({
    required bool rollback,
  }) async {
    ProService.instance.requirePro();
    final snapshot = await IcloudStorage.loadStockSnapshot();
    final settings = await SettingsService.getAll();
    final assets = await IcloudStorage.loadAssets();
    final profits = await IcloudStorage.exportProfitHistory();
    final recovery = await IcloudStorage.exportRecoveryArchive();
    if (!rollback) _dailyOnly(recovery);
    final accounts = _usesAccounts(snapshot);
    final detached = accounts
        ? _detachedRecords(snapshot)
        : const <String, String>{};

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
      if (detached.isNotEmpty) 'detachedRecordDigests': detached,
      'settings': settings,
      'profitHistory': rollback ? profits : _portableHistory(profits),
      'syncRecovery': recovery,
      'assets': assetsToJson(assets),
      'assetActivity': (await IcloudStorage.loadAssetActivity())
          .map((r) => r.toJson())
          .toList(),
    };
  }

  // Empty arrays keep the JSON readable by older format 2/3 clients.
  static Map<String, dynamic> _portableHistory(Map<String, dynamic> profits) =>
      {'daily': profits['daily'], 'intraday': const [], 'baselines': const []};

  static void _dailyOnly(Map<String, dynamic> archive) {
    final profits = archive['profits'];
    if (profits is Map) {
      archive['profits'] = {
        for (final e in profits.cast<String, dynamic>().entries)
          if (e.key.startsWith('daily/')) e.key: e.value,
      };
    }
  }

  /// 将数据导出为 JSON 并写入指定路径
  static Future<bool> exportToFile(
    String path, {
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
      final data = await exportAll();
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
  }) => _restore(data, throwOnError: throwOnError, rollback: false);

  static Future<bool> _restore(
    Map<String, dynamic> data, {
    required bool throwOnError,
    required bool rollback,
  }) async {
    ProService.instance.requirePro();
    try {
      final version = data['version'] as int?;
      if (version == null || version < 1 || version > _backupVersion) {
        debugPrint('[Backup] ===> 不支持的备份版本: $version');
        if (throwOnError) {
          throw const FormatException('Unsupported backup version');
        }
        return false;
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

      // 校正快照必须先完整解析，不能先覆盖股票再发现记录损坏。
      final importedOperations = data['operationRecords'] == null
          ? null
          : recordsFromJson(
              (data['operationRecords'] as List)
                  .map((r) => (r as Map).cast<String, dynamic>())
                  .toList(),
            );

      // 先解析实际到账额，不能覆盖股票后才发现新字段损坏。
      final importedDividends = data['dividendRecords'] == null
          ? null
          : dividendRecordsFromJson(
              (data['dividendRecords'] as List)
                  .map((r) => (r as Map).cast<String, dynamic>())
                  .toList(),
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
      if (version < 4 &&
          (_usesAccounts(incoming) ||
              data.containsKey('detachedRecordDigests'))) {
        throw const FormatException('Invalid account backup version');
      }
      Map<String, String>? verifyAgainstLocal;
      if (version == 4) {
        final detached = _detachedRecords(incoming);
        if (data.containsKey('detachedRecordDigests')) {
          final expected = data['detachedRecordDigests'];
          if (expected is! Map ||
              !mapEquals<Object?, Object?>(expected, detached)) {
            throw const FormatException('Invalid detached records');
          }
        } else if (detached.isNotEmpty) {
          verifyAgainstLocal = detached;
        }
        StockLedger.validate(incoming.entities);
      }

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

      final history = (data['profitHistory'] as Map?)?.cast<String, dynamic>();
      if (history != null) ReliableProfitStore.parseBackup(history);

      final archive = data['syncRecovery'] == null
          ? null
          : Map<String, dynamic>.from(data['syncRecovery'] as Map);
      if (archive != null) {
        for (final scope in archive.values) {
          ReplicatedDocument.fromJson({
            'schema': 1,
            'records': <String, dynamic>{},
            'conflicts': scope,
          });
        }
      }

      // 原子导入期间暂停云端发布，进程中断由日志恢复。
      await IcloudStorage.importAtomically(() async {
        // 早期格式 4 没有摘要。仅允许与本机无归属记录逐组一致的旧文件，
        // 在同一事务内核对，失败时不替换回滚点。
        if (verifyAgainstLocal != null) {
          final local = _detachedRecords(
            await IcloudStorage.loadStockSnapshot(),
          );
          if (verifyAgainstLocal.entries.any((e) => local[e.key] != e.value)) {
            throw const FormatException('Unknown position in account backup');
          }
        }
        // 备份当前数据到 .bak
        await _backupCurrent();
        ProService.instance.requirePro();

        if (closed != null ||
            data['stocks'] != null ||
            data['operationRecords'] != null ||
            data['dividendRecords'] != null) {
          final current = data['stocks'] == null
              ? await IcloudStorage.loadStocks()
              : null;
          final stocks = importedStocks ?? current!.$1;
          await IcloudStorage.commitStocks(
            stocks,
            importedOperations,
            importedDividends,
            closed: closed,
          );
        }

        // 导入设置
        if (data['settings'] != null) {
          final settings = data['settings'] as Map<String, dynamic>;
          await SettingsService.applyAll(settings);
        }

        // 导入资产
        if (data['assets'] != null) {
          await IcloudStorage.saveAssets(
            importedAssets!,
            requireSuccess: true,
            restoredActivity: importedActivity,
          );
        }

        if (history != null) {
          await IcloudStorage.importProfitHistory(
            rollback ? history : _portableHistory(history),
          );
        } else if (importedStocks != null || importedOperations != null) {
          // A legacy stock import cannot inherit this device's previous session.
          await IcloudStorage.importProfitHistory(
            _portableHistory(await IcloudStorage.exportProfitHistory()),
          );
        }

        if (archive != null) {
          if (!rollback) _dailyOnly(archive);
          await IcloudStorage.importRecoveryArchive(archive);
        }
      });
      await IcloudStorage.syncAfterImport();
      return true;
    } catch (e) {
      debugPrint('[Backup] ===> 导入失败: $e');
      if (throwOnError) rethrow;
      return false;
    }
  }

  /// 备份当前数据到 .bak 文件（用于导入失败时回滚）
  static Future<void> _backupCurrent() async {
    try {
      final data = await _snapshot(rollback: true);
      final jsonStr = jsonEncode(data);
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

  /// 校验导入数据格式是否有效
  static bool validateImportData(Map<String, dynamic> data) {
    if (data['version'] == null) return false;
    // 至少包含一项有效数据
    return data['closedPositions'] != null ||
        data['stocks'] != null ||
        data['operationRecords'] != null ||
        data['dividendRecords'] != null ||
        data['settings'] != null ||
        data['assets'] != null ||
        data['profitHistory'] != null;
  }

  /// 检查是否有可用于回滚的备份
  static Future<bool> hasRollbackBackup() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/backup.bak');
      return await file.exists();
    } catch (e) {
      debugPrint('[Backup] ===> 检查备份文件失败: $e');
      return false;
    }
  }

  /// 从 .bak 文件回滚到上次导入前的数据
  static Future<bool> rollbackFromBackup({bool throwOnError = false}) async {
    ProService.instance.requirePro();
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/backup.bak');
      if (!await file.exists()) return false;
      final jsonStr = await file.readAsString();
      final data = jsonDecode(jsonStr) as Map<String, dynamic>;
      if (!validateImportData(data)) return false;
      return await _restore(data, throwOnError: throwOnError, rollback: true);
    } catch (e) {
      debugPrint('[Backup] ===> 回滚失败: $e');
      if (throwOnError) rethrow;
      return false;
    }
  }
}
