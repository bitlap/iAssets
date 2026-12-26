import 'storage_transaction.dart';

import 'dart:convert';
import 'dart:io';

import 'atomic_document.dart';
import 'replicated_document.dart';

const syncDeviceFile = 'sync_device.json';
typedef ReplicatedState = ({
  Map<String, Object?> visible,
  ReplicatedDocument revision,
});

/// 一个业务聚合对应一个原子文档；云端使用独立设备副本进行反熵合并。
class ReplicatedFileStore {
  ReplicatedFileStore(
    this.directory,
    this.name, {
    required this.validateEntities,
    required this.readLegacy,
    this.checkExternalLegacy = false,
    required this.compatibilityFiles,
    this.cloudDirectory,
    this.onCloudError,
    this.deviceIdentity,
    this.writeReplica,
    this.readReplica,
    this.mergeDocuments,
    this.beforeUpdate,
    this.conflictError,
    this.supersededPendingIsResolved,
  }) {
    _file = AtomicDocument(directory, name, validate: _validate);
  }
  final String directory, name;
  final bool checkExternalLegacy;
  final void Function(Map<String, Object?>) validateEntities;
  final Future<Map<String, Object?>> Function() readLegacy;
  final Map<String, Object> Function(Map<String, Object?>, ReplicatedDocument)
  compatibilityFiles;
  String? cloudDirectory;
  final void Function(Object?)? onCloudError;
  final Future<String> Function()? deviceIdentity;
  final Future<void> Function(String name, String device, String content)?
  writeReplica;
  final Future<String> Function(String name, String leaf)? readReplica;
  final ReplicatedDocument Function(ReplicatedDocument, ReplicatedDocument)?
  mergeDocuments;
  final void Function(
    ReplicatedDocument,
    ReplicatedDocument,
    Map<String, Object?>,
  )?
  beforeUpdate;
  final Object Function(ReplicatedDocument)? conflictError;
  final bool Function(String, RecordVersion, RecordVersion)?
  supersededPendingIsResolved;
  Object? _reportedCloudError;
  void _report(Object? error) {
    _reportedCloudError = error;
    onCloudError?.call(error);
  }

  ReplicatedDocument _merge(ReplicatedDocument a, ReplicatedDocument b) =>
      mergeDocuments?.call(a, b) ?? a.merge(b);
  late final AtomicDocument _file;
  ReplicatedDocument? _baseline;
  String? _device;
  void resetDeviceIdentity() {
    _device = null;
  }

  Future<T> _locked<T>(Future<T> Function() action) =>
      StorageTransaction.guard(directory, () => _file.locked(action));

  void _validate(Map<String, dynamic> json) {
    try {
      final document = ReplicatedDocument.fromJson(json);
      validateEntities(document.visible);
      for (final e in document.pending.entries) {
        for (final v in e.value) {
          if (!v.deleted) validateEntities({e.key: v.value});
        }
      }
      for (final e in document.conflicts.entries) {
        for (final v in e.value.values) {
          if (!v.deleted) validateEntities({e.key: v.value});
        }
      }
    } on TypeError {
      throw const FormatException('Invalid document content');
    }
  }

  // Stable per-writer slot for journals. Never include the installation ID in portable backups.
  Future<String> writerSlot() async =>
      storageFingerprint([name, await _deviceId()]);

  Future<String> _deviceId() async {
    if (_device != null) return _device!;
    if (deviceIdentity != null) {
      final id = await deviceIdentity!();
      if (!RegExp(r'^[a-zA-Z0-9_-]{16,80}$').hasMatch(id)) {
        throw const FormatException('Invalid device identity');
      }
      return _device = id;
    }
    final store = AtomicDocument(directory, syncDeviceFile);
    return store.locked(() async {
      final current = await store.read();
      if (current != null) {
        final id = current['id'];
        if (id is! String || id.isEmpty) {
          throw const FormatException('Invalid device identity');
        }
        return _device = id;
      }
      final id = newStorageId();
      await store.write({'id': id});
      return _device = id;
    });
  }

  Future<String> _readCloudFile(File entry) => readReplica == null
      ? entry.readAsString()
      : readReplica!(name, entry.uri.pathSegments.last);

  ReplicatedDocument _decodeReplica(String content) {
    final document = ReplicatedDocument.fromJson(_file.decode(content));
    if (document.pending.isNotEmpty) {
      throw const FormatException('Replica contains local-only state');
    }
    return document;
  }

  Future<ReplicatedDocument?> _bootstrapCloud() async {
    if (cloudDirectory == null) return null;
    final replicas = Directory('$cloudDirectory/$name.replicas');
    if (!await replicas.exists()) return null;
    ReplicatedDocument? merged;
    Object? failure;
    var found = false;
    await for (final entry in replicas.list()) {
      if (entry is! File ||
          (!entry.path.endsWith('.json') &&
              !entry.path.endsWith('.json.icloud'))) {
        continue;
      }
      found = true;
      try {
        final document = _decodeReplica(await _readCloudFile(entry));
        final candidate = merged == null ? document : _merge(merged, document);
        _validate(candidate.toJson());
        merged = candidate;
      } catch (error) {
        failure = error;
      }
    }
    if (merged == null && found) {
      throw failure ?? const FormatException('Cloud documents unavailable');
    }
    return merged;
  }

  Future<Map<String, Object?>> _legacyEntities() async {
    try {
      return await readLegacy();
    } on TypeError {
      throw const FormatException('Invalid legacy data');
    }
  }

  Future<ReplicatedDocument> _local() async {
    final current = await _file.read();
    if (current != null) {
      final document = ReplicatedDocument.fromJson(current);
      await _repairCompatibility(document);
      return document;
    }
    var hasLocalLegacy = false;
    for (final key in compatibilityFiles({}, ReplicatedDocument()).keys) {
      if (await FileSystemEntity.type('$directory/$key', followLinks: false) !=
          FileSystemEntityType.notFound) {
        hasLocalLegacy = true;
      }
    }
    // Some older stores live outside the compatibility file directory.
    final seed = checkExternalLegacy ? await _legacyEntities() : null;
    if (!hasLocalLegacy && (seed == null || seed.isEmpty)) {
      final cloud = await _bootstrapCloud();
      if (cloud != null) {
        await _commit(cloud);
        return cloud;
      }
    }
    final entities = seed ?? await _legacyEntities();
    final migrated = ReplicatedDocument(
      records: {
        for (final e in entities.entries)
          e.key: [
            RecordVersion({'legacy': 1}, e.value),
          ],
      },
    );
    await _commit(migrated);
    return migrated;
  }

  Future<void> _repairCompatibility(ReplicatedDocument document) async {
    for (final entry in compatibilityFiles(
      document.visible,
      document,
    ).entries) {
      final file = File('$directory/${entry.key}');
      final pending = File('${file.path}.${newStorageId()}.tmp');
      try {
        final content = jsonEncode(entry.value);
        final kind = await FileSystemEntity.type(file.path, followLinks: false);
        if (kind == FileSystemEntityType.file &&
            await file.readAsString() == content) {
          continue;
        }
        if (kind != FileSystemEntityType.file &&
            kind != FileSystemEntityType.notFound) {
          continue;
        }
        await pending.writeAsString(content, flush: true);
        await pending.rename(file.path);
      } on FileSystemException {
        // 兼容镜像不可写不改变已经提交的权威数据；下次读取继续修复。
      } finally {
        try {
          if (await pending.exists()) await pending.delete();
        } on FileSystemException {
          /* 下次清理。 */
        }
      }
    }
  }

  Future<void> _commit(ReplicatedDocument document) async {
    validateEntities(document.visible);
    final projections = compatibilityFiles(document.visible, document);
    final pending = <File, File>{};
    try {
      // 镜像目标不可写时在唯一提交点之前失败，防止“失败却已改变余额”。
      for (final e in projections.entries) {
        final file = File('$directory/${e.key}');
        final kind = await FileSystemEntity.type(file.path, followLinks: false);
        if (kind != FileSystemEntityType.notFound &&
            kind != FileSystemEntityType.file) {
          throw FileSystemException(
            'Invalid compatibility destination',
            file.path,
          );
        }
        final temporary = File('${file.path}.${newStorageId()}.tmp');
        pending[temporary] = file;
        await temporary.writeAsString(jsonEncode(e.value), flush: true);
      }
      await _file.write(document.toJson());
      for (final e in pending.entries) {
        try {
          await e.key.rename(e.value.path);
        } on FileSystemException {
          // 唯一权威文件已提交；镜像可由下次读取重建，不倒退或误报提交失败。
        }
      }
    } finally {
      for (final file in pending.keys) {
        try {
          if (await file.exists()) await file.delete();
        } on FileSystemException {
          /* 提交结果不受临时文件清理影响。 */
        }
      }
    }
  }

  Future<ReplicatedDocument> _synchronize(ReplicatedDocument local) async {
    final cloud = cloudDirectory;
    if (cloud == null || StorageTransaction.importing) {
      if (local.records.keys.any(local.needsResolution)) {
        _report(conflictError?.call(local) ?? const SyncConflictException());
      } else if (_reportedCloudError is SyncConflictException) {
        _report(null);
      }
      return local;
    }
    var merged = local;
    var durable = local;
    Object? error;
    final unresolved = <String>{};
    try {
      final replicas = Directory('$cloud/$name.replicas');
      await replicas.create(recursive: true);
      await for (final entry in replicas.list()) {
        if (entry is! File ||
            (!entry.path.endsWith('.json') &&
                !entry.path.endsWith('.json.icloud'))) {
          continue;
        }
        try {
          final candidate = _merge(
            merged,
            _decodeReplica(await _readCloudFile(entry)),
          );
          _validate(candidate.toJson());
          merged = candidate;
        } catch (failure) {
          error = failure;
        }
      }
      // 备份恢复或时钟上下文回退也不能静默丢掉尚未提交的本机修改。
      for (final entry in local.pending.entries) {
        final winner = merged.winner(entry.key);
        if (winner == null) continue;
        for (final value in entry.value) {
          if (winner.deleted == value.deleted &&
              storageFingerprint(winner.value) ==
                  storageFingerprint(value.value)) {
            continue;
          }
          if (winner.dominates(value) &&
              supersededPendingIsResolved?.call(entry.key, winner, value) !=
                  true) {
            unresolved.add(entry.key);
            merged.conflicts.putIfAbsent(entry.key, () => {}).addAll({
              value.fingerprint: value,
              winner.fingerprint: winner,
            });
          }
        }
      }
      // 无版本的旧文件不能证明修改先后；迁移来源与远端结果不同时保留两份供恢复。
      for (final id in local.records.keys) {
        final before = local.winner(id), after = merged.winner(id);
        if (before == null ||
            after == null ||
            before.clock.length != 1 ||
            before.clock['legacy'] != 1) {
          continue;
        }
        if (before.deleted == after.deleted &&
            storageFingerprint(before.value) ==
                storageFingerprint(after.value)) {
          continue;
        }
        merged.conflicts.putIfAbsent(id, () => {}).addAll({
          before.fingerprint: before,
          after.fingerprint: after,
        });
        if (after.dominates(before)) {
          merged.pending[id] = [before];
          unresolved.add(id);
        }
      }
      if (storageFingerprint(local.toJson()) !=
          storageFingerprint(merged.toJson())) {
        await _commit(merged);
      }
      durable = merged;
      // 未完整读取已有副本时保留它们的原件，尤其不能覆盖同一身份的坏文件。
      if (error != null) {
        _report(error);
        return durable;
      }
      // 每台设备只写自己的快照，避免同时覆盖一个云文件而丢失离线操作。
      final device = await _deviceId();
      final file = File('${replicas.path}/$device.json');
      final pending = File('${file.path}.${newStorageId()}.tmp');
      try {
        final payload = merged.toJson(includePending: false);
        final content = jsonEncode({
          'format': 1,
          'payload': payload,
          'checksum': storageFingerprint(payload),
        });
        if (writeReplica != null) {
          await writeReplica!(name, device, content);
        } else {
          await pending.writeAsString(content, flush: true);
          await pending.rename(file.path);
        }
      } finally {
        try {
          if (await pending.exists()) await pending.delete();
        } on FileSystemException {
          /* 提交结果不受临时文件清理影响。 */
        }
      }
      if (merged.pending.keys.any((id) => !unresolved.contains(id))) {
        final cleared = ReplicatedDocument.fromJson(merged.toJson());
        cleared.pending.removeWhere((id, _) => !unresolved.contains(id));
        await _commit(cleared);
        durable = cleared;
      }
    } catch (failure) {
      error = failure;
    }
    final needsReview =
        unresolved.isNotEmpty ||
        durable.records.keys.any(durable.needsResolution);
    _report(
      error ??
          (needsReview
              ? (conflictError?.call(durable) ?? const SyncConflictException())
              : null),
    );
    return durable;
  }

  Future<ReplicatedState> read() => _locked(() async {
    final document = await _synchronize(await _local());
    _baseline = document;
    return (visible: document.visible, revision: document);
  });

  Future<ReplicatedState> update(
    Map<String, Object?> Function(Map<String, Object?>) change, {
    ReplicatedDocument? baseRevision,
  }) => _locked(() async {
    final latest = await _local();
    final base = baseRevision ?? _baseline ?? latest;
    final desired = change(base.visible);
    validateEntities(desired);
    beforeUpdate?.call(latest, base, desired);
    final device = await _deviceId();
    final candidate = base.apply(
      device,
      base.visible,
      desired,
      counterFloor: latest.counterFor(device),
    );
    final committed = _merge(latest, candidate);
    // 待同步标记属于本机提交队列，不能从过时页面快照重新引入已经确认的任务。
    committed.pending
      ..clear()
      ..addAll({
        for (final e in latest.pending.entries) e.key: List.of(e.value),
      });
    for (final id in {...base.visible.keys, ...desired.keys}) {
      if (base.visible.containsKey(id) != desired.containsKey(id) ||
          storageFingerprint(base.visible[id]) !=
              storageFingerprint(desired[id])) {
        committed.pending[id] = List.of(candidate.records[id]!);
      }
    }
    await _commit(committed);
    final synchronized = await _synchronize(committed);
    _baseline = synchronized;
    return (visible: synchronized.visible, revision: synchronized);
  });

  Future<bool> canRecover() => _locked(() async {
    try {
      await _file.read();
      return false;
    } catch (_) {
      try {
        _file.decode(await _file.previous.readAsString());
        return true;
      } catch (_) {
        return false;
      }
    }
  });

  Future<void> recover() => StorageTransaction.guard(directory, () async {
    await _file.restorePrevious();
    _baseline = null;
  });

  Future<Map<String, dynamic>> recoveryArchive() => _locked(() async {
    final document = await _local();
    return {
      for (final e in document.conflicts.entries)
        e.key: e.value.values.map((v) => v.toJson()).toList(),
    };
  });

  Future<void> importRecoveryArchive(Map<String, dynamic> archive) =>
      _locked(() async {
        final old = await _local();
        final incoming = ReplicatedDocument.fromJson({
          'schema': 1,
          'records': <String, dynamic>{},
          'conflicts': archive,
        });
        _validate(incoming.toJson());
        await _commit(_merge(old, incoming));
      });

  Future<Map<String, List<Map<String, dynamic>>>> conflicts({
    bool unresolvedOnly = false,
  }) => _locked(() async {
    final document = await _local();
    return {
      for (final e in document.conflicts.entries)
        if (!unresolvedOnly || document.needsResolution(e.key))
          e.key:
              (unresolvedOnly
                      ? document.resolutionVersions(e.key)
                      : e.value.values)
                  .map((v) => v.toJson())
                  .toList(),
    };
  });

  Future<ReplicatedState> resolve(String id, String fingerprint) =>
      _locked(() async {
        final document = await _local();
        final chosen = document.conflicts[id]?[fingerprint];
        if (chosen == null) {
          throw const FormatException('Conflict version unavailable');
        }
        final desired = {...document.visible};
        if (chosen.deleted) {
          desired.remove(id);
        } else {
          desired[id] = chosen.value;
        }
        final resolved = document.apply(
          await _deviceId(),
          document.visible,
          desired,
          force: {id},
        );
        resolved.pending[id] = List.of(resolved.records[id]!);
        await _commit(resolved);
        _baseline = await _synchronize(resolved);
        return (visible: _baseline!.visible, revision: _baseline!);
      });
}
