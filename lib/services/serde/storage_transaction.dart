import 'dart:async';
import 'dart:io';

import 'atomic_document.dart';
import 'replicated_document.dart';
import 'storage_file_lock.dart';

const importTransactionFile = 'storage_import_transaction.json';
const storageTransactionLock = 'storage_transaction.lock';

/// 所有业务文档共用的本机事务门；进程中断后在任何业务读取前回滚未提交导入。
class StorageTransaction {
  StorageTransaction._();
  static final _zoneKey = Object(), _importKey = Object();
  static const stagingPrefix = '.storage-import-';
  static bool get importing => Zone.current[_importKey] == true;
  static final _queues = <String, Future<void>>{};
  static bool get hasPendingWork => _queues.isNotEmpty;

  static Future<T> guard<T>(
    String directory,
    Future<T> Function() action,
  ) async {
    if (Zone.current[_zoneKey] == directory) return action();
    final previous = _queues[directory] ?? Future.value();
    final complete = Completer<void>();
    _queues[directory] = complete.future;
    try {
      await previous;
      await Directory(directory).create(recursive: true);
      final lock = await StorageFileLock.acquire(
        '$directory/$storageTransactionLock',
      );
      try {
        return await runZoned(() async {
          await _recover(directory);
          return action();
        }, zoneValues: {_zoneKey: directory});
      } finally {
        lock.close();
      }
    } finally {
      complete.complete();
      if (identical(_queues[directory], complete.future)) {
        _queues.remove(directory);
      }
    }
  }

  static File _journal(String directory) =>
      File('$directory/$importTransactionFile');
  static bool _validId(Object? id) =>
      id is String && RegExp(r'^[0-9a-f]{32}$').hasMatch(id);
  static bool _validName(Object? name) =>
      name is String &&
      RegExp(r'^[a-z_]+\.(json|bak)(\.previous)?$').hasMatch(name) &&
      name != importTransactionFile;

  static Future<void> _recover(String directory) async {
    final journal = AtomicDocument(directory, importTransactionFile);
    final data = await journal.read();
    if (data == null) return;
    final id = data['id'], phase = data['phase'], files = data['files'];
    if (!_validId(id) ||
        (phase != 'prepared' && phase != 'committed') ||
        files is! List ||
        files.any(
          (e) => e is! Map || !_validName(e['name']) || e['existed'] is! bool,
        )) {
      throw const FormatException('Invalid import transaction journal');
    }
    final stage = Directory('$directory/$stagingPrefix$id');
    if (phase == 'prepared') {
      // 完整检查备份来源后才回滚，缺失快照不能被误当作原文件不存在。
      for (final row in files) {
        if (row['existed'] == true &&
            !await File('${stage.path}/${row['name']}').exists()) {
          throw const FormatException('Missing import rollback snapshot');
        }
      }
      for (final row in files) {
        final target = File('$directory/${row['name']}');
        if (row['existed'] == true) {
          final temporary = File('${target.path}.rollback.tmp');
          await File('${stage.path}/${row['name']}').copy(temporary.path);
          final handle = await temporary.open(mode: FileMode.append);
          try {
            await handle.flush();
          } finally {
            await handle.close();
          }
          // 导入只允许普通文件；若失败源变成目录，保留快照和日志供下次重试。
          await temporary.rename(target.path);
        } else if (await target.exists()) {
          await target.delete();
        }
      }
    }
    // 日志先移除，清理中断时不会在成功提交后误回滚。
    final previous = File('${journal.file.path}.previous');
    if (await previous.exists()) await previous.delete();
    await _journal(directory).delete();
    if (await stage.exists()) await stage.delete(recursive: true);
  }

  static Future<T> importAtomically<T>(
    String directory,
    Iterable<String> names,
    Future<T> Function() action, {
    Future<void> Function(String)? fault,
  }) => guard(directory, () async {
    final list = names.toSet().toList()..sort();
    if (list.any((name) => !_validName(name))) {
      throw const FormatException('Invalid import destination');
    }
    final id = newStorageId();
    final stage = await Directory('$directory/$stagingPrefix$id').create();
    final journal = AtomicDocument(directory, importTransactionFile);
    final rows = <Map<String, dynamic>>[];
    var prepared = false, committed = false;
    try {
      for (final name in list) {
        final source = File('$directory/$name');
        final kind = await FileSystemEntity.type(
          source.path,
          followLinks: false,
        );
        if (kind != FileSystemEntityType.notFound &&
            kind != FileSystemEntityType.file) {
          throw FileSystemException('Invalid import destination', source.path);
        }
        final existed = kind == FileSystemEntityType.file;
        if (existed) {
          final copy = await source.copy('${stage.path}/$name');
          final handle = await copy.open(mode: FileMode.append);
          try {
            await handle.flush();
          } finally {
            await handle.close();
          }
        }
        rows.add({'name': name, 'existed': existed});
      }
      await journal.write({'id': id, 'phase': 'prepared', 'files': rows});
      prepared = true;
      await fault?.call('prepared');
      final result = await runZoned(action, zoneValues: {_importKey: true});
      await fault?.call('beforeCommit');
      await journal.write({'id': id, 'phase': 'committed', 'files': rows});
      committed = true;
      // 提交点之后的清理失败不应把成功导入误报成失败；下次读取继续清理。
      try {
        await _recover(directory);
      } catch (_) {
        /* committed journal remains recoverable */
      }
      return result;
    } catch (_) {
      if (prepared && !committed) await _recover(directory);
      rethrow;
    } finally {
      if (!prepared && await stage.exists()) {
        await stage.delete(recursive: true);
      }
    }
  });
}
