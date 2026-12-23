import 'dart:convert';

import 'asset_account.dart';
import '../services/serde/replicated_document.dart' show storageFingerprint;

/// 保存操作前后的不可变快照，资产删除后仍可查看当时信息。
class AssetActivity {
  final String id, assetId, action;
  final String note;
  final DateTime time;
  final Map<String, dynamic>? before, after;
  final Map<String, dynamic>? destinationBefore, destinationAfter;
  final String? movementAmount;

  String? get destinationId =>
      (destinationAfter ?? destinationBefore)?['id'] as String?;
  AssetActivity({
    required this.id,
    required this.assetId,
    required this.action,
    required this.time,
    this.note = '',
    Map<String, dynamic>? before,
    Map<String, dynamic>? after,
    Map<String, dynamic>? destinationBefore,
    Map<String, dynamic>? destinationAfter,
    this.movementAmount,
  }) : before = before == null ? null : Map.unmodifiable(before),
       after = after == null ? null : Map.unmodifiable(after),
       destinationBefore = destinationBefore == null
           ? null
           : Map.unmodifiable(destinationBefore),
       destinationAfter = destinationAfter == null
           ? null
           : Map.unmodifiable(destinationAfter);
  Map<String, dynamic> toJson() => {
    'id': id,
    'assetId': assetId,
    'action': action,
    'note': note,
    'time': time.toIso8601String(),
    'before': before,
    // 旧版会重写日志顶层字段，但原样保留资产快照中的扩展字段。
    'after': movementAmount == null
        ? after
        : {
            ...?after,
            '_movement': {
              'amount': movementAmount,
              'destinationBefore': ?destinationBefore,
              'destinationAfter': ?destinationAfter,
            },
          },
  };

  factory AssetActivity.fromJson(Map<String, dynamic> json) {
    final before = (json['before'] as Map?)?.cast<String, dynamic>();
    final storedAfter = (json['after'] as Map?)?.cast<String, dynamic>();
    final movement = storedAfter?['_movement'] as Map?;
    final after = movement == null
        ? storedAfter
        : (Map<String, dynamic>.of(storedAfter!)..remove('_movement'));
    return AssetActivity(
      id: json['id'] as String,
      assetId: json['assetId'] as String,
      action: json['action'] as String,
      note: json['note'] as String? ?? '',
      time: DateTime.parse(json['time'] as String),
      before: before,
      after: after,
      destinationBefore: (movement?['destinationBefore'] as Map?)
          ?.cast<String, dynamic>(),
      destinationAfter: (movement?['destinationAfter'] as Map?)
          ?.cast<String, dynamic>(),
      movementAmount: movement?['amount'] as String?,
    );
  }

  AssetActivity withNote(String value) => AssetActivity(
    id: id,
    assetId: assetId,
    action: action,
    time: time,
    before: before,
    after: after,
    destinationBefore: destinationBefore,
    destinationAfter: destinationAfter,
    movementAmount: movementAmount,
    note: value,
  );

  static List<AssetActivity> changes(
    List<AssetBase> before,
    List<AssetBase> after, {
    DateTime? time,
    Map<String, String> beforeCategoryNames = const {},
    Map<String, String> afterCategoryNames = const {},
  }) {
    final now = time ?? DateTime.now();
    Map<String, dynamic> snapshot(AssetBase asset, Map<String, String> names) =>
        {
          ...asset.toJson(),
          if (names[asset.categoryKey] != null)
            '_categoryName': names[asset.categoryKey],
        };
    final old = {
      for (final asset in before)
        asset.id: snapshot(asset, beforeCategoryNames),
    };
    final current = {
      for (final asset in after) asset.id: snapshot(asset, afterCategoryNames),
    };
    Map<String, dynamic>? comparable(Map<String, dynamic>? item) => item == null
        ? null
        : (Map<String, dynamic>.of(item)
            ..remove('sortOrder')
            ..remove('updatedAt')
            ..remove('createdAt'));
    final result = <AssetActivity>[];
    for (final id in {...old.keys, ...current.keys}) {
      final a = old[id], b = current[id];
      if (jsonEncode(comparable(a)) == jsonEncode(comparable(b))) continue;
      final action = a == null
          ? 'create'
          : b == null
          ? 'delete'
          : (a['categoryId'] ?? a['type']) != (b['categoryId'] ?? b['type'])
          ? 'move'
          : a['type'] == 'timeDeposit' && a['startDate'] != b['startDate']
          ? 'renew'
          : 'edit';
      // 同一到期事件在不同离线设备上具有相同标识和快照，不按读取时间重复记账。
      var automatic = false;
      if (action == 'renew' && a!['autoRenew'] == true) {
        final previous = TimeDeposit.fromJson(a);
        final next = TimeDeposit.fromJson(b!);
        final expected = previous.renewedThrough(next.startDate).toJson();
        final actual = Map<String, dynamic>.of(b)..remove('_categoryName');
        automatic =
            storageFingerprint(comparable(expected)) ==
            storageFingerprint(comparable(actual));
      }
      result.add(
        AssetActivity(
          id: automatic
              ? 'renew:$id:${storageFingerprint({'start': a!['startDate'], 'end': b!['startDate']})}'
              : '${now.microsecondsSinceEpoch}:${result.length}:$id',
          assetId: id,
          action: action,
          time: automatic ? DateTime.parse(b!['startDate'] as String) : now,
          before: a,
          after: b,
        ),
      );
    }
    return result;
  }
}
