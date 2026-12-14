import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'replicated_document.dart';
import 'storage_file_lock.dart';

/// 一次 rename 是唯一提交点，临时文件不参与读取；上一完整版本独立保留。
class AtomicDocument {
  AtomicDocument(this.directory, this.name, {this.validate, this.fault});
  final String directory, name;
  final void Function(Map<String, dynamic>)? validate;
  // 故障注入只在测试构造实例时传入，应用默认不安装钩子。
  final Future<void> Function(String stage)? fault;
  static final Map<String, Future<void>> _queues = {};
  static bool get hasPendingOperations => _queues.isNotEmpty;

  File get file => File('$directory/$name');
  File get previous => File('${file.path}.previous');

  Future<T> locked<T>(Future<T> Function() action) async {
    final key = file.absolute.path;
    final before = _queues[key] ?? Future.value();
    final done = Completer<void>();
    _queues[key] = done.future;
    try {
      await before;
      final lock = await StorageFileLock.acquire('${file.path}.lock');
      try {
        return await action();
      } finally {
        lock.close();
      }
    } finally {
      done.complete();
      if (identical(_queues[key], done.future)) _queues.remove(key);
    }
  }

  Map<String, dynamic> decode(String text) {
    final decoded = jsonDecode(text);
    if (decoded is! Map ||
        decoded['format'] != 1 ||
        decoded['payload'] is! Map ||
        decoded['checksum'] is! String) {
      throw const FormatException('Invalid document envelope');
    }
    final payload = (decoded['payload'] as Map).cast<String, dynamic>();
    if (storageFingerprint(payload) != decoded['checksum']) {
      throw const FormatException('Document checksum mismatch');
    }
    validate?.call(payload);
    return payload;
  }

  Future<Map<String, dynamic>?> read() async {
    // 目录、不可读文件及损坏内容不能伪装为“尚无数据”。
    final kind = await FileSystemEntity.type(file.path, followLinks: false);
    if (kind == FileSystemEntityType.notFound) {
      if (await previous.exists()) {
        throw const FormatException(
          'Primary document missing; recovery exists',
        );
      }
      return null;
    }
    if (kind != FileSystemEntityType.file) {
      throw FileSystemException('Invalid document destination', file.path);
    }
    return decode(await file.readAsString());
  }

  Future<void> write(Map<String, dynamic> payload) async {
    validate?.call(payload);
    final content = jsonEncode({
      'format': 1,
      'payload': payload,
      'checksum': storageFingerprint(payload),
    });
    final pending = File('${file.path}.${newStorageId()}.tmp');
    try {
      await fault?.call('beforeTemporaryWrite');
      await pending.writeAsString(content, flush: true);
      await fault?.call('afterTemporaryWrite');
      final old = await read();
      if (old != null) {
        final backup = File('${previous.path}.${newStorageId()}.tmp');
        try {
          await backup.writeAsString(await file.readAsString(), flush: true);
          await fault?.call('beforeBackupReplace');
          await backup.rename(previous.path);
        } finally {
          try {
            if (await backup.exists()) await backup.delete();
          } on FileSystemException {
            /* 提交结果不受临时文件清理影响。 */
          }
        }
      }
      await fault?.call('beforeCommit');
      await pending.rename(file.path);
      // 提交后不再执行可让调用者误认为“未提交”的故障钩子。
    } finally {
      try {
        if (await pending.exists()) await pending.delete();
      } on FileSystemException {
        /* 提交结果不受临时文件清理影响。 */
      }
    }
  }

  /// 显式恢复会保留损坏原件，不在普通读取时静默回退到旧金额。
  Future<void> restorePrevious() => locked(() async {
    final content = await previous.readAsString();
    decode(content);
    if (await file.exists()) {
      await file.copy('${file.path}.damaged.${newStorageId()}');
    }
    final pending = File('${file.path}.${newStorageId()}.tmp');
    try {
      await pending.writeAsString(content, flush: true);
      await pending.rename(file.path);
    } finally {
      try {
        if (await pending.exists()) await pending.delete();
      } on FileSystemException {
        /* 提交结果不受临时文件清理影响。 */
      }
    }
  });
}
