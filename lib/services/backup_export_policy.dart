import '../ai/storage/research_store.dart';
import 'asset_history.dart';
import 'serde/sync_account_binding.dart';
import 'serde/storage_transaction.dart';

import 'dart:io';

import 'serde/file_io.dart';
import 'serde/sync_request_history.dart';
import 'serde/reliable_stock_store.dart';
import 'serde/reliable_profit_store.dart';
import 'serde/reliable_asset_store.dart';
import 'serde/reliable_settings_store.dart';

class ProtectedBackupDestination extends FormatException {
  const ProtectedBackupDestination() : super('Protected export destination');
}

/// 导出备份不能覆盖应用维护的数据、缓存和回滚文件。
class BackupExportPolicy {
  BackupExportPolicy._();

  static const reservedFileNames = {
    ResearchTransfer.cloudFile,
    ResearchTransfer.pendingFile,
    stocksFile,
    stockStateFile,
    portfolioStateFile,
    profitSyncStateFile,
    syncDeviceFile,
    syncRequestHistoryFile,
    syncAccountBindingFile,
    'sync_account_identity.plist',
    importTransactionFile,
    storageTransactionLock,
    'sync_installation.id',
    recordsFile,
    dividendRecordsFile,
    profitHistoryFile,
    dailyProfitFile,
    intradayProfitFile,
    settingsFile,
    settingsSyncStateFile,
    assetStateFile,
    assetSyncStateFile,
    assetsFile,
    exchangeRatesFile,
    todayBaselineFile,
    'backup.bak',
    'exchange-snapshot-v1.json',
    'widget-snapshot-v1.json',
  };

  /// 同时保留内部文件的临时写入、历史副本等后缀名称。
  static bool isReservedName(String name) {
    final normalized = name.trim().toLowerCase();
    if (RegExp(r'^portfolio_daily_[a-z]{3}\.json(\.|$)').hasMatch(normalized)) {
      return true;
    }
    return reservedFileNames.any(
      (reserved) =>
          normalized == reserved || normalized.startsWith('$reserved.'),
    );
  }

  /// 文件名不接受路径；补齐扩展名后再检查，避免 stocks 绕过保护。
  static String? fileNameForInput(String input) {
    final name = input.trim();
    if (name.isEmpty || RegExp(r'[/\\\x00-\x1f]').hasMatch(name)) return null;
    final complete = name.toLowerCase().endsWith('.json')
        ? '${name.substring(0, name.length - 5)}.json'
        : '$name.json';
    return isReservedName(complete) ? null : complete;
  }

  /// 使用真实父目录并拒绝符号链接，服务层调用也不能绕过界面校验。
  static Future<String?> destination(String path) async {
    try {
      final file = File(path).absolute;
      final name = file.uri.pathSegments.last;
      if (!name.toLowerCase().endsWith('.json') || isReservedName(name)) {
        return null;
      }
      final parent = await file.parent.resolveSymbolicLinks();
      const replicaDirectories = {
        '${ResearchTransfer.cloudFile}.replicas',
        '$stockStateFile.replicas',
        '$portfolioStateFile.replicas',
        '$profitSyncStateFile.replicas',
        '$assetSyncStateFile.replicas',
        '$settingsSyncStateFile.replicas',
      };
      if (parent
          .split(Platform.pathSeparator)
          .any(
            (part) =>
                replicaDirectories.contains(part.toLowerCase()) ||
                part.startsWith(StorageTransaction.stagingPrefix),
          )) {
        return null;
      }
      final destination = File('$parent${Platform.pathSeparator}$name');
      final type = await FileSystemEntity.type(
        destination.path,
        followLinks: false,
      );
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.file) {
        return null;
      }
      if (type == FileSystemEntityType.file) {
        // 按文件身份检查现有目标，覆盖文件系统大小写/Unicode别名及硬链接。
        for (final reserved in reservedFileNames) {
          final internal = File('$parent${Platform.pathSeparator}$reserved');
          if (await internal.exists() &&
              await FileSystemEntity.identical(
                destination.path,
                internal.path,
              )) {
            return null;
          }
        }
      }
      return destination.path;
    } on FileSystemException {
      return null;
    } on ArgumentError {
      return null;
    }
  }
}
