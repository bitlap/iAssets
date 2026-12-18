import 'storage_transaction.dart';
import '../../utils/corporate_action_policy.dart';
import '../../models/corporate_action.dart';
import '../../config/stock_config.dart';
import '../../utils/stock_calculator.dart';
import 'stock_snapshot.dart';
import 'replicated_document.dart';

/// 不按时间或设备偏好丢弃并发交易；超卖时保留原值并加入待选择的暂停版本。
class StockLedger {
  static Set<String> deficits(Map<String, Object?> entities) {
    final snapshot = StockSnapshot.fromEntities(entities);
    final identities = <(String, String?)>{};
    for (final stock in snapshot.stocks) {
      if (!identities.add((stock.symbol, stock.institutionId))) {
        throw const StockTradeConflictException();
      }
    }
    return {
      for (final stock in snapshot.stocks)
        if (StockCalculator.calculateRecordStats(
          snapshot.operations[stock.positionKey] ?? [],
        ).hasShareDeficit)
          stock.positionKey,
    };
  }

  static void validate(Map<String, Object?> entities) {
    if (deficits(entities).isNotEmpty) {
      throw const StockTradeConflictException();
    }
  }

  static ReplicatedDocument merge(ReplicatedDocument a, ReplicatedDocument b) {
    final merged = a.merge(b);
    final invalid = deficits(merged.visible);
    if (invalid.isEmpty) return merged;
    final left = a.visible, right = b.visible;
    for (final symbol in invalid) {
      final prefix = 'operation/${Uri.encodeComponent(symbol)}/';
      final candidates = <String>[];
      for (final e in merged.visible.entries) {
        if (!e.key.startsWith(prefix) ||
            storageFingerprint(left[e.key]) ==
                storageFingerprint(right[e.key])) {
          continue;
        }
        final data = (e.value as Map)['data'] as Map;
        final adjustment = data['adjustment'];
        final reducing =
            data['type'] == StockConfig.opSellType ||
            (data['corporateAction'] is Map &&
                (data['corporateAction'] as Map)['applied'] == true &&
                CorporateActionResolution.fromJson(
                      (data['corporateAction'] as Map).cast<String, dynamic>(),
                    ).event.factor <
                    1) ||
            (adjustment is Map &&
                (adjustment['shares'] as num) <
                    (adjustment['beforeShares'] as num));
        if (reducing) candidates.add(e.key);
      }
      if (candidates.isEmpty) throw const StockTradeConflictException();
      final episode = storageFingerprint({
        for (final key in merged.records.keys.where(
          (k) => k.startsWith(prefix),
        ))
          key: merged.records[key]!.map((v) => v.toJson()).toList(),
      });
      final pause = RecordVersion(
        {'trade_guard_$episode': 1},
        null,
        deleted: true,
      );
      for (final key in candidates) {
        final versions = [...merged.records[key]!, pause];
        merged.records[key] = versions;
        merged.conflicts.putIfAbsent(key, () => {}).addAll({
          for (final v in versions) v.fingerprint: v,
        });
      }
    }
    validate(merged.visible);
    return merged;
  }

  static void validateChange(
    ReplicatedDocument latest,
    ReplicatedDocument base,
    Map<String, Object?> desired,
  ) {
    final current = StockSnapshot.fromEntities(latest.visible).recalculated;
    if (!StorageTransaction.importing) {
      final previous = base.visible;
      final local = latest.visible;
      for (final key in {
        ...previous.keys,
        ...desired.keys,
      }.where((k) => k.startsWith('closed/'))) {
        if (storageFingerprint(previous[key]) ==
            storageFingerprint(desired[key])) {
          continue;
        }
        if (latest.needsResolution(key) ||
            storageFingerprint(previous[key]) !=
                storageFingerprint(local[key])) {
          throw const SyncConflictException();
        }
        if (previous.containsKey(key)) continue;
        // 归档依据打开交易表单时的账本。期间如有交易或股息写入，先重新加载。
        final stock = ((desired[key] as Map)['data'] as Map)['stock'] as Map;
        final symbol = Uri.encodeComponent(
          (stock['positionId'] ?? stock['symbol']) as String,
        );
        bool belongs(String id) =>
            id.startsWith('operation/$symbol/') ||
            id.startsWith('dividend/$symbol/');
        for (final id in {
          ...base.records.keys,
          ...latest.records.keys,
        }.where(belongs)) {
          if (latest.needsResolution(id) ||
              storageFingerprint(previous[id]) !=
                  storageFingerprint(local[id])) {
            throw const StockTradeConflictException();
          }
        }
      }
    }
    for (final entry in desired.entries) {
      // A confirmed full backup replaces complete history, rather than applying
      // one new action to the pre-import position. Final entity validation remains active.
      if (StorageTransaction.importing ||
          base.visible.containsKey(entry.key) ||
          entry.value is! Map) {
        continue;
      }
      final data = (entry.value as Map)['data'];
      if (data is! Map || data['corporateAction'] == null) continue;
      final resolution = CorporateActionResolution.fromJson(
        (data['corporateAction'] as Map).cast<String, dynamic>(),
      );
      final symbol = (entry.value as Map)['symbol'];
      final matches = current.stocks.where((s) => s.positionKey == symbol);
      if (matches.length != 1) throw const StockTradeConflictException();
      final stock = matches.single;
      final rows = current.operations[symbol] ?? [];
      if (stock.hasTradeConflict ||
          (resolution.applied &&
              CorporateActionPolicy.needsReview(
                stock,
                rows,
                resolution.event,
              ))) {
        throw const StockTradeConflictException();
      }
    }
    final symbols = {
      for (final id in latest.records.keys)
        if (id.startsWith('operation/') && latest.needsResolution(id))
          Uri.decodeComponent(id.split('/')[1]),
    };
    for (final symbol in symbols) {
      final prefix = 'operation/${Uri.encodeComponent(symbol)}/';
      Map<String, Object?> group(Map<String, Object?> data) => {
        for (final e in data.entries)
          if (e.key.startsWith(prefix)) e.key: e.value,
      };
      if (!desired.containsKey('stock/${Uri.encodeComponent(symbol)}') ||
          storageFingerprint(group(base.visible)) !=
              storageFingerprint(group(desired))) {
        throw const StockTradeConflictException();
      }
    }
  }
}
