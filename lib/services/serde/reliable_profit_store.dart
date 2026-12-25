import 'dart:convert';
import 'dart:io';

import '../../config/app_config.dart';
import '../../models/stock_model.dart';
import '../../utils/trading_day_util.dart';
import 'storage_transaction.dart';
import 'file_io.dart';
import 'replicated_document.dart';
import 'replicated_file_store.dart';

const profitSyncStateFile = 'profit_sync_state.json';

/// A single read of the same trading day's baseline and absolute USD samples.
typedef TodayProfitSeries = ({
  String day,
  double? baseline,
  List<ProfitSnapshot> points,
});

/// 曲线点按 UTC 时刻标识，基线按交易日标识；不以文件修改时间覆盖整段历史。
class ReliableProfitStore {
  ReliableProfitStore(
    String directory, {
    String? cloudDirectory,
    void Function(Object?)? onCloudError,
    Future<String> Function()? deviceIdentity,
    Future<void> Function(String, String, String)? writeReplica,
    Future<String> Function(String, String)? readReplica,
    Future<String> Function(String)? readCloudLegacy,
  }) {
    _store = ReplicatedFileStore(
      directory,
      profitSyncStateFile,
      cloudDirectory: cloudDirectory,
      onCloudError: onCloudError,
      deviceIdentity: deviceIdentity,
      writeReplica: writeReplica,
      readReplica: readReplica,
      validateEntities: validateEntities,
      readLegacy: () async {
        final result = <String, Object?>{};
        for (final (kind, file) in [
          ('daily', dailyProfitFile),
          ('intraday', intradayProfitFile),
          ('baseline', todayBaselineFile),
        ]) {
          // 每个旧文件独立选择来源，不能因本机仅有另一种曲线而漏迁移云端数据。
          var source = File('$directory/$file');
          if (!await source.exists() && _store.cloudDirectory != null) {
            source = File('${_store.cloudDirectory}/$file');
          }
          if (!await source.exists()) continue;
          final content =
              source.path == '${_store.cloudDirectory}/$file' &&
                  readCloudLegacy != null
              ? await readCloudLegacy(file)
              : await source.readAsString();
          final raw = jsonDecode(content);
          if (kind == 'baseline') {
            if (raw is! Map) throw const FormatException('Invalid baseline');
            final value = raw.cast<String, dynamic>();
            if (value.isEmpty) continue;
            result['baseline/${value['day']}'] = value;
          } else {
            result.addAll(_encodeHistory(kind, _parseHistory(raw)));
          }
        }
        validateEntities(result);
        return result;
      },
      compatibilityFiles: (data, _) {
        final baselines = _baselines(data);
        return {
          dailyProfitFile: _history(
            data,
            'daily',
          ).map((s) => s.toJson()).toList(),
          intradayProfitFile: _history(
            data,
            'intraday',
          ).map((s) => s.toJson()).toList(),
          // 空对象是明确的“尚无基线”，不是损坏数据；权威状态仍在原子文档中。
          todayBaselineFile: baselines.isEmpty
              ? <String, Object?>{}
              : baselines.last,
        };
      },
    );
  }

  late final ReplicatedFileStore _store;
  final _revisions = Expando<ReplicatedDocument>();
  void resetDeviceIdentity() => _store.resetDeviceIdentity();
  set cloudDirectory(String? value) => _store.cloudDirectory = value;

  static List<ProfitSnapshot> _parseHistory(Object? raw) {
    if (raw is! List) throw const FormatException('Invalid profit history');
    final result = <ProfitSnapshot>[];
    for (final row in raw) {
      if (row is! Map) throw const FormatException('Invalid profit snapshot');
      final value = row.cast<String, dynamic>();
      if (value['time'] is! String || value['totalProfit'] is! num) {
        throw const FormatException('Invalid profit snapshot');
      }
      if (value['currency'] != null &&
          value['currency'] != AppConfig.defaultCurrency) {
        throw const FormatException('Invalid stored profit currency');
      }
      for (final key in ['totalProfit', 'holdingProfit', 'holdingDividends']) {
        final amount = value[key];
        if (amount != null && (amount is! num || !amount.isFinite)) {
          throw const FormatException('Invalid profit amount');
        }
      }
      result.add(ProfitSnapshot.fromJson(value));
    }
    return result;
  }

  static String _pointId(String kind, DateTime time) =>
      '$kind/${time.toUtc().toIso8601String()}';

  static Map<String, Object?> _encodeHistory(
    String kind,
    List<ProfitSnapshot> rows,
  ) {
    final result = <String, Object?>{};
    for (final row in rows) {
      final id = _pointId(kind, row.time);
      final value = {
        ...row.toJson(),
        'time': row.time.toUtc().toIso8601String(),
        'currency': AppConfig.defaultCurrency,
      };
      if (result.containsKey(id) &&
          storageFingerprint(result[id]) != storageFingerprint(value)) {
        throw const FormatException('Conflicting duplicate profit snapshot');
      }
      result[id] = value;
    }
    return result;
  }

  static void validateEntities(Map<String, Object?> data) {
    for (final e in data.entries) {
      if (e.value is! Map) throw const FormatException('Invalid profit entity');
      final value = (e.value as Map).cast<String, dynamic>();
      if (e.key.startsWith('baseline/')) {
        final day = value['day'];
        final amount = value['baseline'];
        if (day is! String ||
            !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day) ||
            DateTime.tryParse(day)?.toIso8601String().substring(0, 10) != day ||
            e.key != 'baseline/$day' ||
            amount is! num ||
            !amount.toDouble().isFinite) {
          throw const FormatException('Invalid baseline');
        }
      } else {
        final kind = e.key.split('/').first;
        if (kind != 'daily' && kind != 'intraday') {
          throw const FormatException('Invalid profit kind');
        }
        final row = _parseHistory([value]).single;
        if (e.key != _pointId(kind, row.time)) {
          throw const FormatException('Invalid profit identity');
        }
      }
      if (value['currency'] != null &&
          value['currency'] != AppConfig.defaultCurrency) {
        throw const FormatException('Invalid stored profit currency');
      }
    }
  }

  static List<ProfitSnapshot> _history(
    Map<String, Object?> data,
    String kind,
  ) => _parseHistory([
    for (final e in data.entries)
      if (e.key.startsWith('$kind/')) e.value,
  ])..sort((a, b) => a.time.compareTo(b.time));

  static List<Map<String, dynamic>> _baselines(Map<String, Object?> data) => [
    for (final e in data.entries)
      if (e.key.startsWith('baseline/'))
        (e.value as Map).cast<String, dynamic>(),
  ]..sort((a, b) => (a['day'] as String).compareTo(b['day'] as String));

  Future<void> synchronize() async => _store.read();

  // Rollover is committed by the next successful sample. Until then, the
  // previous session's last point is still in intraday, including on relaunch.
  // Read both from one revision without creating a quote or moving a baseline.
  static List<ProfitSnapshot> _dailyWithPending(
    Map<String, Object?> data, {
    required bool portable,
  }) {
    final daily = _history(data, 'daily');
    final latest = <String, ProfitSnapshot>{};
    final session = TradingDayUtil.tradingDayKey(DateTime.now());
    for (final point in _history(data, 'intraday')) {
      final key = TradingDayUtil.tradingDayKey(point.time);
      if (key.compareTo(session) <= 0) latest[key] = point;
    }
    // Legacy portable backups intentionally exclude intraday performance.
    latest.removeWhere(
      (key, point) =>
          point.holdingProfit == null && (portable || key == session),
    );
    final legacy = <ProfitSnapshot>[];
    for (final point in daily) {
      final key = TradingDayUtil.tradingDayKey(point.time);
      if (point.holdingProfit == null && !latest.containsKey(key)) {
        legacy.add(point);
        continue;
      }
      final other = latest[key];
      if (other == null || point.time.isAfter(other.time)) latest[key] = point;
    }
    return [...legacy, ...latest.values]
      ..sort((a, b) => a.time.compareTo(b.time));
  }

  Future<List<ProfitSnapshot>> readHistory(
    String kind, {
    bool includePending = false,
  }) async {
    final state = await _store.read();
    final result = kind == 'daily' && includePending
        ? _dailyWithPending(state.visible, portable: false)
        : _history(state.visible, kind);
    _revisions[result] = state.revision;
    return result;
  }

  void inheritRevision(
    List<ProfitSnapshot> target,
    List<ProfitSnapshot> source,
  ) {
    _revisions[target] = _revisions[source];
  }

  Future<void> saveHistory(String kind, List<ProfitSnapshot> rows) async {
    final desired = _encodeHistory(kind, rows);
    final base = _revisions[rows] ?? (await _store.read()).revision;
    final saved = await _store.update(
      (data) => {
        for (final e in data.entries)
          if (!e.key.startsWith('$kind/')) e.key: e.value,
        ...desired,
      },
      baseRevision: base,
    );
    _revisions[rows] = saved.revision;
  }

  static TodayProfitSeries _series(Map<String, Object?> data, String day) {
    final base = data['baseline/$day'] as Map?;
    return (
      day: day,
      baseline: (base?['baseline'] as num?)?.toDouble(),
      points: base == null
          ? <ProfitSnapshot>[]
          : _history(data, 'intraday')
                .where((s) => TradingDayUtil.tradingDayKey(s.time) == day)
                .toList(),
    );
  }

  Future<TodayProfitSeries> today() async {
    final state = await _store.read();
    return _series(state.visible, TradingDayUtil.tradingDayKey(DateTime.now()));
  }

  // Keep rollover, the initial baseline and the first sample in one commit.
  // The transaction gate also serializes foreground and background isolates.
  Future<TodayProfitSeries> record(
    double amount, {
    DateTime? startedAt,
    double? holdingProfit,
    double? holdingDividends,
    ({String day, double baseline})? reset,
  }) => StorageTransaction.guard(_store.directory, () async {
    if (!amount.isFinite) throw const FormatException('Invalid profit');
    final state = await _store.read();
    final now = DateTime.now();
    final day = TradingDayUtil.tradingDayKey(now);
    final data = state.visible;
    final series = _series(data, day);
    if (reset != null &&
        (day != reset.day || reset.baseline != series.baseline)) {
      throw StateError('Trading day or baseline changed');
    }
    // A slower request must not append an older quote after a reset or refresh.
    final last = series.points.lastOrNull;
    if (startedAt != null &&
        (TradingDayUtil.tradingDayKey(startedAt) != day ||
            (last != null && last.time.isAfter(startedAt)))) {
      return series;
    }
    final previous = <String, ProfitSnapshot>{};
    final remove = <String>{};
    for (final point in _history(data, 'intraday')) {
      final key = TradingDayUtil.tradingDayKey(point.time);
      if (key.compareTo(day) < 0) {
        previous[key] = point;
      } else if (key != day || (series.baseline != null && reset == null)) {
        continue;
      }
      remove.add(_pointId('intraday', point.time));
    }
    if (reset != null && last != null && last.totalProfit == amount) {
      holdingProfit = last.holdingProfit;
      holdingDividends = last.holdingDividends;
    }
    final skip =
        reset == null &&
        last != null &&
        (!now.isAfter(last.time) ||
            (last.totalProfit == amount &&
                now.difference(last.time) < const Duration(minutes: 10)));
    // Dividend-only changes must not insert a flat point into Today's chart.
    // Refresh only the holding breakdown on the deduplicated sample.
    final refreshBreakdown =
        skip &&
        now.isAfter(last.time) &&
        holdingProfit != null &&
        (last.holdingProfit != holdingProfit ||
            last.holdingDividends != holdingDividends);
    if (skip && !refreshBreakdown && previous.isEmpty) return series;
    final saved = await _store.update((current) {
      final next = Map.of(current)
        ..removeWhere((key, _) => remove.contains(key));
      if (previous.isNotEmpty) {
        next.addAll(_encodeHistory('daily', previous.values.toList()));
      }
      if (series.baseline == null || reset != null) {
        next['baseline/$day'] = {
          'day': day,
          'baseline': amount,
          'currency': AppConfig.defaultCurrency,
        };
      }
      if (!skip || refreshBreakdown) {
        next.addAll(
          _encodeHistory('intraday', [
            ProfitSnapshot(
              time: skip ? last.time : now,
              totalProfit: amount,
              holdingProfit: holdingProfit,
              holdingDividends: holdingDividends,
            ),
          ]),
        );
      }
      return next;
    }, baseRevision: state.revision);
    return _series(saved.visible, day);
  });

  /// A point's identity is its original UTC time, never its chart index.
  Future<TodayProfitSeries> removePoint(
    ProfitSnapshot point,
    double expectedBaseline,
  ) => StorageTransaction.guard(_store.directory, () async {
    final state = await _store.read();
    final day = TradingDayUtil.tradingDayKey(DateTime.now());
    final series = _series(state.visible, day);
    if (series.baseline != expectedBaseline ||
        !series.points.any(
          (s) =>
              s.time.isAtSameMomentAs(point.time) &&
              s.totalProfit == point.totalProfit,
        )) {
      throw StateError('The selected sample changed');
    }
    final saved = await _store.update(
      (data) => Map.of(data)..remove(_pointId('intraday', point.time)),
      baseRevision: state.revision,
    );
    return _series(saved.visible, day);
  });

  Future<(String, double)?> readBaseline() async {
    final rows = _baselines((await _store.read()).visible);
    if (rows.isEmpty) return null;
    return (
      rows.last['day'] as String,
      (rows.last['baseline'] as num).toDouble(),
    );
  }

  Future<void> saveBaseline(String day, double amount) async {
    await _store.update(
      (data) => {
        ...data,
        'baseline/$day': {
          'day': day,
          'baseline': amount,
          'currency': AppConfig.defaultCurrency,
        },
      },
    );
  }

  Future<Map<String, dynamic>> exportData({bool portable = false}) async {
    final data = (await _store.read()).visible;
    final daily = portable
        ? _dailyWithPending(data, portable: true)
        : _history(data, 'daily');
    return {
      'daily': daily.map((s) => s.toJson()).toList(),
      'intraday': portable
          ? const []
          : _history(data, 'intraday').map((s) => s.toJson()).toList(),
      'baselines': portable ? const [] : _baselines(data),
    };
  }

  static Map<String, Object?> parseBackup(Map<String, dynamic> data) {
    final baselines = data['baselines'];
    if (baselines is! List) throw const FormatException('Invalid baselines');
    final entities = <String, Object?>{
      ..._encodeHistory('daily', _parseHistory(data['daily'])),
      ..._encodeHistory('intraday', _parseHistory(data['intraday'])),
    };
    for (final value in baselines) {
      if (value is! Map) throw const FormatException('Invalid baseline');
      final id = 'baseline/${value['day']}';
      if (entities.containsKey(id)) {
        throw const FormatException('Duplicate baseline');
      }
      entities[id] = value.cast<String, dynamic>();
    }
    validateEntities(entities);
    return entities;
  }

  Future<void> importData(Map<String, dynamic> data) async {
    final entities = parseBackup(data);
    await _store.read();
    await _store.update((_) => entities);
  }

  Future<bool> canRecover() => _store.canRecover();
  Future<void> recover() => _store.recover();
  Future<Map<String, dynamic>> recoveryArchive() => _store.recoveryArchive();
  Future<void> importRecoveryArchive(Map<String, dynamic> archive) =>
      _store.importRecoveryArchive(archive);
  Future<Map<String, List<Map<String, dynamic>>>> conflicts({
    bool unresolvedOnly = false,
  }) => _store.conflicts(unresolvedOnly: unresolvedOnly);
  Future<void> resolve(String id, String fingerprint) async =>
      _store.resolve(id, fingerprint);
}
