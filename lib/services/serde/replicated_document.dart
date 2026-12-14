import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// 同步身份不依赖名称、设备时间或记录在列表中的位置。
String newStorageId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256),
  ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

Object? canonicalValue(Object? value) {
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
    return {for (final key in keys) key: canonicalValue(value[key])};
  }
  if (value is List) return value.map(canonicalValue).toList();
  return value;
}

String storageFingerprint(Object? value) =>
    sha256.convert(utf8.encode(jsonEncode(canonicalValue(value)))).toString();

/// 每个实体携带版本向量；并发版本完整保留，不按设备时钟覆盖。
class RecordVersion {
  final Map<String, int> clock;
  final Object? value;
  final bool deleted;

  RecordVersion(this.clock, this.value, {this.deleted = false});

  factory RecordVersion.fromJson(Map<String, dynamic> json) {
    final raw = json['clock'];
    if (raw is! Map || raw.isEmpty || json['deleted'] is! bool) {
      throw const FormatException('Invalid record version');
    }
    final clock = <String, int>{};
    for (final entry in raw.entries) {
      if (entry.key is! String ||
          (entry.key as String).isEmpty ||
          entry.value is! int ||
          (entry.value as int) <= 0) {
        throw const FormatException('Invalid version vector');
      }
      clock[entry.key as String] = entry.value as int;
    }
    final deleted = json['deleted'] as bool;
    if (!deleted && json['value'] == null) {
      throw const FormatException('Missing record value');
    }
    return RecordVersion(clock, json['value'], deleted: deleted);
  }

  Map<String, dynamic> toJson() => {
    'clock': clock,
    'deleted': deleted,
    if (!deleted) 'value': value,
  };

  String get fingerprint => storageFingerprint(toJson());

  bool dominates(RecordVersion other) {
    var greater = false;
    for (final key in {...clock.keys, ...other.clock.keys}) {
      final a = clock[key] ?? 0, b = other.clock[key] ?? 0;
      if (a < b) return false;
      if (a > b) greater = true;
    }
    return greater;
  }
}

class SyncConflictException implements Exception {
  const SyncConflictException();
}

class StockTradeConflictException extends SyncConflictException {
  const StockTradeConflictException();
}

class ReplicatedDocument {
  final Map<String, List<RecordVersion>> records;
  // 仅保存在本机；提交云端成功后清除，不能随副本传播。
  final Map<String, List<RecordVersion>> pending;
  // 保留曾出现的并发值，后续编辑不会抹掉恢复途径。
  final Map<String, Map<String, RecordVersion>> conflicts;

  ReplicatedDocument({
    Map<String, List<RecordVersion>>? records,
    Map<String, List<RecordVersion>>? pending,
    Map<String, Map<String, RecordVersion>>? conflicts,
  }) : records = records ?? {},
       pending = pending ?? {},
       conflicts = conflicts ?? {};

  factory ReplicatedDocument.fromJson(Map<String, dynamic> json) {
    if (json['schema'] != 1 ||
        json['records'] is! Map ||
        json['conflicts'] is! Map) {
      throw const FormatException('Invalid replicated document');
    }
    List<RecordVersion> versions(Object? raw) {
      if (raw is! List || raw.isEmpty) {
        throw const FormatException('Missing record versions');
      }
      return raw.map((e) {
        if (e is! Map) throw const FormatException('Invalid record');
        return RecordVersion.fromJson(e.cast<String, dynamic>());
      }).toList();
    }

    final records = <String, List<RecordVersion>>{};
    for (final e in (json['records'] as Map).entries) {
      if (e.key is! String || (e.key as String).isEmpty) {
        throw const FormatException('Invalid record identity');
      }
      records[e.key as String] = versions(e.value);
    }
    final conflicts = <String, Map<String, RecordVersion>>{};
    for (final e in (json['conflicts'] as Map).entries) {
      if (e.key is! String) throw const FormatException('Invalid conflict');
      conflicts[e.key as String] = {
        for (final v in versions(e.value)) v.fingerprint: v,
      };
    }
    final pending = <String, List<RecordVersion>>{};
    if (json.containsKey('pending')) {
      if (json['pending'] is! Map) {
        throw const FormatException('Invalid pending writes');
      }
      for (final e in (json['pending'] as Map).entries) {
        if (e.key is! String || (e.key as String).isEmpty) {
          throw const FormatException('Invalid pending identity');
        }
        pending[e.key as String] = versions(e.value);
      }
    }
    return ReplicatedDocument(
      records: records,
      conflicts: conflicts,
      pending: pending,
    );
  }

  Map<String, dynamic> toJson({bool includePending = true}) => {
    'schema': 1,
    'records': {
      for (final e in records.entries)
        e.key: e.value.map((v) => v.toJson()).toList(),
    },
    'conflicts': {
      for (final e in conflicts.entries)
        e.key: e.value.values.map((v) => v.toJson()).toList(),
    },
    if (includePending && pending.isNotEmpty)
      'pending': {
        for (final e in pending.entries)
          e.key: e.value.map((v) => v.toJson()).toList(),
      },
  };

  /// 并发删除优先，避免离线编辑复活已删除记录；其余并发值按内容指纹
  /// 确定性选取，所有版本仍可从 conflicts 中恢复，不虚称“最后编辑”。
  RecordVersion? winner(String id) {
    final versions = records[id];
    if (versions == null || versions.isEmpty) return null;
    final sorted = [...versions]
      ..sort((a, b) {
        if (a.deleted != b.deleted) return a.deleted ? 1 : -1;
        return a.fingerprint.compareTo(b.fingerprint);
      });
    return sorted.last;
  }

  /// 待解决列表只显示当前并发版本，以及回退后被压过的本机待提交值。
  /// 旧的已解决归档仍保留，但不会混进下一次冲突的选择列表。
  List<RecordVersion> resolutionVersions(String id) {
    final active = records[id] ?? const <RecordVersion>[];
    final current = winner(id);
    final local = (pending[id] ?? const <RecordVersion>[]).where(
      (value) =>
          current != null &&
          current.dominates(value) &&
          (current.deleted != value.deleted ||
              storageFingerprint(current.value) !=
                  storageFingerprint(value.value)),
    );
    final all = [...active, ...local];
    final distinct = {
      for (final v in all)
        storageFingerprint({
          'deleted': v.deleted,
          if (!v.deleted) 'value': v.value,
        }),
    };
    if (distinct.length <= 1) return [];
    return {
      for (final value in [...active, ...local]) value.fingerprint: value,
    }.values.toList();
  }

  bool needsResolution(String id) => resolutionVersions(id).isNotEmpty;

  Map<String, Object?> get visible => {
    for (final id in records.keys)
      if (!winner(id)!.deleted) id: winner(id)!.value,
  };

  ReplicatedDocument merge(ReplicatedDocument other) {
    final result = ReplicatedDocument();
    for (final id in {...pending.keys, ...other.pending.keys}) {
      result.pending[id] = {
        for (final v in [...?pending[id], ...?other.pending[id]])
          v.fingerprint: v,
      }.values.toList();
    }
    for (final id in {...conflicts.keys, ...other.conflicts.keys}) {
      result.conflicts[id] = {...?conflicts[id], ...?other.conflicts[id]};
    }
    for (final id in {...records.keys, ...other.records.keys}) {
      final all = <String, RecordVersion>{
        for (final v in [...?records[id], ...?other.records[id]])
          v.fingerprint: v,
      }.values.toList();
      final maximal =
          all.where((v) => !all.any((other) => other.dominates(v))).toList()
            ..sort((a, b) => a.fingerprint.compareTo(b.fingerprint));
      // 相同向量不同内容亦为损坏/并发冲突，不能任意丢弃其中之一。
      if (maximal.length > 1) {
        result.conflicts.putIfAbsent(id, () => {}).addAll({
          for (final v in maximal) v.fingerprint: v,
        });
      }
      result.records[id] = maximal;
    }
    return result;
  }

  int counterFor(String device) {
    var counter = 0;
    for (final version in [
      ...records.values.expand((v) => v),
      ...pending.values.expand((v) => v),
      ...conflicts.values.expand((v) => v.values),
    ]) {
      counter = max(counter, version.clock[device] ?? 0);
    }
    return counter;
  }

  /// desired 是调用者读到的完整快照；base 用于识别本次真实改动，
  /// 不能把同步过程中出现的新记录当作用户删除。
  ReplicatedDocument apply(
    String device,
    Map<String, Object?> base,
    Map<String, Object?> desired, {
    Set<String> force = const {},
    int counterFloor = 0,
  }) {
    final result = merge(ReplicatedDocument());
    var counter = max(counterFloor, counterFor(device));
    for (final id in {...base.keys, ...desired.keys, ...force}) {
      if (!force.contains(id) &&
          base.containsKey(id) == desired.containsKey(id) &&
          storageFingerprint(base[id]) == storageFingerprint(desired[id])) {
        continue;
      }
      final clock = <String, int>{};
      for (final version in [
        ...?result.records[id],
        if (force.contains(id)) ...?result.conflicts[id]?.values,
      ]) {
        for (final e in version.clock.entries) {
          clock[e.key] = max(clock[e.key] ?? 0, e.value);
        }
      }
      counter = max(counter, clock[device] ?? 0);
      clock[device] = ++counter;
      result.records[id] = [
        RecordVersion(clock, desired[id], deleted: !desired.containsKey(id)),
      ];
    }
    return result;
  }
}
