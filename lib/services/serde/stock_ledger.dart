import '../../config/stock_config.dart';
import '../../utils/stock_calculator.dart';
import 'stock_snapshot.dart';
import 'replicated_document.dart';

/// 不按时间或设备偏好丢弃并发交易；超卖时保留原值并加入待选择的暂停版本。
class StockLedger {
  static Set<String> deficits(Map<String, Object?> entities) {
    final snapshot = StockSnapshot.fromEntities(entities);
    return {
      for (final stock in snapshot.stocks)
        if (StockCalculator.calculateRecordStats(
          snapshot.operations[stock.symbol] ?? [],
        ).hasShareDeficit)
          stock.symbol,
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
