import '../../utils/exchange_session.dart';
import '../../utils/market_hours.dart';
import '../closed_profit.dart';
import 'stock_snapshot.dart';

import 'dart:convert';
import 'dart:io';

import '../../config/app_config.dart';
import '../../models/stock_model.dart';
import '../../utils/trading_day_util.dart';
import '../../utils/us_equity_session.dart';
import '../sample_write_result.dart';
import '../asset_history.dart';
import '../exchange_rate_service.dart';
import 'storage_transaction.dart';
import 'file_io.dart';
import 'replicated_document.dart';
import 'replicated_file_store.dart';

const profitSyncStateFile = 'profit_sync_state.json';

/// A single read of the same trading day's baseline and absolute USD samples.
typedef TodayProfitSeries = ({
  String day,
  double? baseline,
  ProfitSnapshot? latest,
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
      mergeDocuments: _mergeProfit,
      supersededPendingIsResolved: (id, winner, pending) =>
          (_openingBaseline(id, pending) ||
              _backfilled(id, pending) ||
              _closingBaseline(id, winner)) &&
          !winner.deleted,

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
        final daily = _history(data, 'daily');
        final intraday = _history(data, 'intraday');
        return {
          dailyProfitFile: _dailyHistory(daily).map((s) => s.toJson()).toList(),
          intradayProfitFile: intraday.map((s) => s.toJson()).toList(),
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
      if ((value.containsKey('finalClose') && value['finalClose'] is! bool) ||
          (value['finalClose'] == true &&
              (value['holdingProfit'] != 0 ||
                  value['holdingDividends'] != 0))) {
        throw const FormatException('Invalid closing sample');
      }
      for (final key in [
        'awaitingClose',
        'regularSessionSample',
        'localDaySample',
        'chartHidden',
      ]) {
        if (value.containsKey(key) && value[key] is! bool) {
          throw const FormatException('Invalid intraday sample metadata');
        }
      }
      if (value.containsKey('marketCloseCutoff') &&
          (value['marketCloseCutoff'] is! bool ||
              value['closingRates'] == null)) {
        throw const FormatException('Invalid market cutoff metadata');
      }
      if (value.containsKey('cycleProfits')) {
        final parts = value['cycleProfits'];
        if (value['holdingProfit'] is! num ||
            value['closingRates'] == null ||
            parts is! Map ||
            parts.entries.any(
              (e) =>
                  e.key is! String ||
                  (e.key as String).isEmpty ||
                  e.value is! num ||
                  !(e.value as num).isFinite,
            ) ||
            (parts.values.cast<num>().fold<double>(0, (a, b) => a + b) -
                        (value['holdingProfit'] as num))
                    .abs() >
                .00001) {
          throw const FormatException('Invalid position breakdown');
        }
      }
      if (value.containsKey('closingRates')) {
        final rates = value['closingRates'];
        if (rates is! Map ||
            rates['USD'] != 1 ||
            rates.entries.any(
              (e) =>
                  !ExchangeRateService.supportedCurrencies.contains(e.key) ||
                  e.value is! num ||
                  !e.value.isFinite ||
                  e.value <= 0,
            ) ||
            value['holdingProfit'] == null ||
            value['holdingDividends'] == null) {
          throw const FormatException('Invalid close backfill');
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

  static bool _openingBaseline(String id, RecordVersion version) =>
      id.startsWith('baseline/') &&
      !version.deleted &&
      (version.value as Map)['openingAt'] != null;

  static bool _closingBaseline(String id, RecordVersion version) =>
      id.startsWith('baseline/') &&
      !version.deleted &&
      (version.value as Map)['referenceCloseAt'] != null;

  static bool _backfilled(String id, RecordVersion version) =>
      id.startsWith('daily/') &&
      !version.deleted &&
      (version.value as Map)['closingRates'] != null;

  static ReplicatedDocument _mergeProfit(
    ReplicatedDocument left,
    ReplicatedDocument right,
  ) {
    final merged = left.merge(right);
    for (final entry in merged.records.entries.toList()) {
      final id = entry.key;
      final versions = entry.value;
      if (versions.length < 2 || versions.any((version) => version.deleted)) {
        continue;
      }
      final baseline = id.startsWith('baseline/');
      final confirmed = versions.where((v) => _closingBaseline(id, v)).toList();
      final generated = confirmed.isNotEmpty
          ? (String id, RecordVersion v) => id.startsWith('baseline/')
          : baseline
          ? _openingBaseline
          : _backfilled;
      final automatic = versions.where((v) => generated(id, v)).toList();
      final explicit = versions.where((v) => !generated(id, v)).toList();
      if (automatic.isEmpty || explicit.length > 1) continue;
      automatic.sort((a, b) {
        if (confirmed.isNotEmpty) {
          final order = (_closingBaseline(id, a) ? 0 : 1).compareTo(
            _closingBaseline(id, b) ? 0 : 1,
          );
          if (order != 0) return order;
        } else if (baseline) {
          final aTime = DateTime.parse((a.value as Map)['openingAt'] as String);
          final bTime = DateTime.parse((b.value as Map)['openingAt'] as String);
          final order = aTime.compareTo(bTime);
          if (order != 0) return order;
        }
        return storageFingerprint(a.value)
            .compareTo(storageFingerprint(b.value));
      });
      final clock = <String, int>{};
      for (final version in versions) {
        for (final entry in version.clock.entries) {
          if (entry.value > (clock[entry.key] ?? 0)) {
            clock[entry.key] = entry.value;
          }
        }
      }
      merged.records[id] = [
        RecordVersion(clock, (explicit.firstOrNull ?? automatic.first).value),
      ];
      final archived = merged.conflicts[id];
      archived?.removeWhere((_, v) => generated(id, v));
      if (archived?.isEmpty == true) merged.conflicts.remove(id);
    }
    return merged;
  }

  static void validateEntities(Map<String, Object?> data) {
    for (final e in data.entries) {
      if (e.value is! Map) throw const FormatException('Invalid profit entity');
      final value = (e.value as Map).cast<String, dynamic>();
      if (e.key.startsWith('baseline/')) {
        final day = value['day'];
        final amount = value['baseline'];
        final openingAt = value['openingAt'];
        final opening = openingAt is String
            ? DateTime.tryParse(openingAt)
            : null;
        final reference = value['referenceCloseAt'];
        final close = reference is String ? DateTime.tryParse(reference) : null;
        if (day is! String ||
            !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day) ||
            DateTime.tryParse(day)?.toIso8601String().substring(0, 10) != day ||
            e.key != 'baseline/$day' ||
            amount is! num ||
            !amount.toDouble().isFinite ||
            (value.containsKey('referenceCloseAt') &&
                (close == null ||
                    !close.isUtc ||
                    close !=
                        UsEquitySession.forDate(DateTime.parse(day))
                            ?.previous
                            .close ||
                    value.containsKey('openingAt'))) ||
            (value.containsKey('openingAt') &&
                (opening == null ||
                    !opening.isUtc ||
                    TradingDayUtil.tradingDayKey(opening) != day))) {
          throw const FormatException('Invalid baseline');
        }
      } else {
        final kind = e.key.split('/').first;
        if (kind != 'daily' && kind != 'intraday') {
          throw const FormatException('Invalid profit kind');
        }
        final row = _parseHistory([value]).single;
        if (e.key != _pointId(kind, row.time) ||
            (row.awaitingClose &&
                (!row.localDaySample ||
                    !row.finalClose ||
                    row.session != null)) ||
            (row.session != null &&
                (!row.localDaySample || !row.session!.contains(row.time))) ||
            (row.closeBackfilled && kind != 'daily') ||
            (row.verifiedIntraday && kind != 'intraday') ||
            (row.chartHidden && !row.verifiedIntraday) ||
            (row.regularSessionSample &&
                (kind != 'intraday' ||
                    UsEquitySession.forInstant(row.time)?.contains(row.time) !=
                        true))) {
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

  static List<ProfitSnapshot> _dailyHistory(List<ProfitSnapshot> rows) {
    // Keep both sources in the replica. Only the display projection prefers
    // a close, including when an older client syncs a legacy point later.
    final closes = {
      for (final row in rows)
        if (row.closeBackfilled) TradingDayUtil.tradingDayKey(row.time): row,
    };
    return [
      for (final row in rows)
        if ((closes[TradingDayUtil.tradingDayKey(row.time)] ?? row) == row) row,
    ];
  }

  Future<List<ProfitSnapshot>> readHistory(String kind) async {
    final state = await _store.read();
    final rows = _history(state.visible, kind);
    final result = kind == 'daily' ? _dailyHistory(rows) : rows;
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
        // Saving the displayed list must not delete the hidden originals.
        if (kind == 'daily') ..._hiddenDaily(data),
        ...desired,
      },
      baseRevision: base,
    );
    _revisions[rows] = saved.revision;
  }

  static Map<String, Object?> _hiddenDaily(Map<String, Object?> data) {
    final rows = _history(data, 'daily');
    final shown = _dailyHistory(rows).toSet();
    return {
      for (final row in rows)
        if (!shown.contains(row))
          _pointId('daily', row.time): data[_pointId('daily', row.time)],
    };
  }

  static Set<String> _closeDays(Map<String, Object?> data) => {
    for (final point in _history(data, 'daily'))
      if (point.closeBackfilled) TradingDayUtil.tradingDayKey(point.time),
  };

  Future<Set<String>> occupiedDays() async =>
      _closeDays((await _store.read()).visible);

  Future<int> insertBackfills(
    List<ProfitSnapshot> samples, {
    required DateTime now,
    required bool Function() isCurrent,
  }) => StorageTransaction.guard(_store.directory, () async {
    if (samples.isEmpty) return 0;
    final state = await _store.read();
    if (!isCurrent()) return 0;
    final occupied = _closeDays(state.visible);
    final rows = <ProfitSnapshot>[];
    for (final sample in samples) {
      if (!sample.closeBackfilled ||
          !sample.time.isBefore(now) ||
          !occupied.add(TradingDayUtil.tradingDayKey(sample.time))) {
        continue;
      }
      // IDs are timestamps. Never replace a legacy record at the exact cutoff.
      var at = sample.time.toUtc();
      while (state.visible.containsKey(_pointId('daily', at))) {
        at = at.add(const Duration(microseconds: 1));
      }
      if (!at.isBefore(now)) continue;
      rows.add(
        at.isAtSameMomentAs(sample.time)
            ? sample
            : ProfitSnapshot.fromJson({
                ...sample.toJson(),
                'time': at.toIso8601String(),
              }),
      );
    }
    if (rows.isEmpty) return 0;
    await _store.update(
      (current) => {...current, ..._encodeHistory('daily', rows)},
      baseRevision: state.revision,
    );
    return rows.length;
  });

  static TodayProfitSeries _series(Map<String, Object?> data, String day) {
    final base = data['baseline/$day'] as Map?;
    final points = base == null
        ? <ProfitSnapshot>[]
        : _history(
            data,
            'intraday',
          ).where((s) => TradingDayUtil.tradingDayKey(s.time) == day).toList();
    return (
      day: day,
      baseline: (base?['baseline'] as num?)?.toDouble(),
      latest: points.lastOrNull,
      points: points,
    );
  }

  Future<TodayProfitSeries> today() async {
    final state = await _store.read();
    return _series(state.visible, TradingDayUtil.tradingDayKey(DateTime.now()));
  }

  static TodayProfitSeries _localSeries(
    List<ProfitSnapshot> history,
    DateTime now, [
    StockSnapshot? stocks,
  ]) {
    final day = localPortfolioDay(now);
    final recent = history.reversed.where(
      (p) => p.verifiedIntraday && !p.time.isAfter(now),
    );
    var last = recent.firstOrNull;
    // A synced cumulative valuation without session metadata must not
    // replace an exchange curve with a device-midnight delta.
    if (last != null &&
        last.session == null &&
        !last.finalClose &&
        !last.awaitingClose &&
        stocks != null) {
      final zones = stocks.stocks
          .where((s) => s.shares > 0)
          .map(ExchangeSession.exchangeZone)
          .toSet();
      if (zones.isNotEmpty && !zones.contains(null)) {
        final prior = recent
            .where((p) => p.session != null || p.finalClose || p.awaitingClose)
            .firstOrNull;
        if (prior?.session?.schedule ==
            MarketHours.signature(zones.cast<String>())) {
          last = prior;
        }
      }
    }
    if (last?.awaitingClose == true) {
      return (
        day: day,
        baseline: null,
        latest: last,
        points: [if (!last!.chartHidden) last],
      );
    }
    final active = last?.session;
    if (active != null) {
      if (!StockSession.isCurrent(active, now)) {
        return (
          day: day,
          baseline: null,
          latest: null,
          points: <ProfitSnapshot>[],
        );
      }
      ProfitSnapshot project(ProfitSnapshot p) => ProfitSnapshot(
        time: p.time,
        totalProfit: p.session!.amount,
        localDaySample: true,
        session: p.session,
        chartHidden: p.chartHidden,
        finalClose: p.finalClose,
      );
      return (
        day: active.start.toIso8601String(),
        baseline: 0.0,
        latest: project(last!),
        points: [
          for (final p in history)
            if (!p.chartHidden &&
                !p.time.isAfter(now) &&
                p.session?.schedule == active.schedule &&
                p.session?.start == active.start &&
                p.session?.end == active.end)
              project(p),
        ],
      );
    }
    final yesterday = previousLocalPortfolioDay(now);
    ProfitSnapshot? prior, latest;
    final points = <ProfitSnapshot>[];
    ClosedProfitTimeline? realized;
    bool unavailable = false;
    for (final point in history) {
      if (!point.verifiedIntraday || point.time.isAfter(now)) continue;
      final sampleDay = localPortfolioDay(point.time);
      if (sampleDay == yesterday) {
        prior = point;
      } else if (sampleDay == day) {
        var display = point;
        if (prior != null &&
            stocks != null &&
            (point.finalClose || stocks.closed.isNotEmpty)) {
          realized ??= ClosedProfitTimeline.since(stocks, prior.time);
          final delta = realized.amount(point.time, false);
          // iCloud can deliver a final-close sample before its archive.
          if (!delta.isFinite ||
              (point.finalClose && !realized.hasCloseBy(point.time))) {
            unavailable = true;
          } else if (point.finalClose || delta != 0) {
            // Projection only. Keep the stored sample and its UTC key intact.
            display = ProfitSnapshot(
              time: point.time,
              totalProfit: (point.finalClose ? 0.0 : point.totalProfit) + delta,
              holdingProfit: point.holdingProfit,
              holdingDividends: point.holdingDividends,
              localDaySample: point.localDaySample,
              regularSessionSample: point.regularSessionSample,
              chartHidden: point.chartHidden,
              finalClose: point.finalClose,
            );
          }
        }
        latest = display;
        if (!point.chartHidden) points.add(display);
      }
    }
    final baseline = unavailable
        ? null
        : prior?.finalClose == true
        ? 0.0
        : prior?.totalProfit;
    return (day: day, baseline: baseline, latest: latest, points: points);
  }

  Future<TodayProfitSeries> localToday({
    DateTime? now,
    StockSnapshot? stocks,
  }) async {
    final state = await _store.read();
    return _localSeries(
      _history(state.visible, 'intraday'),
      now ?? DateTime.now(),
      stocks,
    );
  }

  // Retire expired intraday points without turning them into closing prices.
  // The transaction gate also serializes foreground and background isolates.
  Future<TodayProfitSeries> record(
    double amount, {
    SessionProfit? session,
    bool awaitingClose = false,
    DateTime? startedAt,
    bool localDay = false,
    DateTime Function()? clock,
    double? holdingProfit,
    double? holdingDividends,
    bool finalClose = false,
    DateTime? lastCloseAt,
    ({String day, double baseline})? reset,
    void Function(SampleWriteResult)? onResult,
    bool Function()? isCurrent,
  }) => StorageTransaction.guard(_store.directory, () async {
    if (!amount.isFinite) throw const FormatException('Invalid profit');
    final state = await _store.read();
    final now = clock?.call() ?? DateTime.now();
    if (session != null && (!localDay || !session.contains(now))) {
      onResult?.call(SampleWriteResult.skippedIncomplete);
      return _localSeries(_history(state.visible, 'intraday'), now);
    }
    final day = localDay
        ? localPortfolioDay(now)
        : TradingDayUtil.tradingDayKey(now);
    final data = state.visible;
    final history = _history(data, 'intraday');
    final series = localDay ? _localSeries(history, now) : _series(data, day);
    if (reset != null &&
        (day != reset.day ||
            reset.baseline != series.baseline ||
            (data['baseline/$day'] as Map?)?['referenceCloseAt'] != null)) {
      throw StateError('Trading day or baseline changed');
    }
    // A slower request must not append an older quote after a reset or refresh.
    final last = series.points.lastOrNull;
    final latest = series.latest;
    if (isCurrent?.call() == false ||
        (startedAt != null &&
            (now.isBefore(startedAt) ||
                now.difference(startedAt) >=
                    const Duration(minutes: AppConfig.quoteCacheTTLMin) ||
                (session != null
                    ? !session.contains(startedAt)
                    : (localDay
                              ? localPortfolioDay(startedAt)
                              : TradingDayUtil.tradingDayKey(startedAt)) !=
                          day) ||
                (latest != null && latest.time.isAfter(startedAt))))) {
      onResult?.call(SampleWriteResult.skippedIncomplete);
      return series;
    }
    final sameSession =
        (latest?.awaitingClose ?? false) == awaitingClose &&
        latest?.session?.schedule == session?.schedule &&
        latest?.session?.start == session?.start &&
        latest?.session?.end == session?.end &&
        latest?.session?.amount == session?.amount &&
        latest?.session?.capital == session?.capital;
    if (finalClose) {
      // New local samples store an empty holding. The archive supplies the
      // realized return at read time. Older session-based clients carry forward.
      amount = localDay ? 0 : latest?.totalProfit ?? series.baseline ?? amount;
      holdingProfit = 0;
      holdingDividends = 0;
      if (sameSession &&
          latest?.finalClose == true &&
          latest?.chartHidden != true &&
          (lastCloseAt == null || !lastCloseAt.isAfter(latest!.time))) {
        onResult?.call(SampleWriteResult.deduplicated);
        return series;
      }
    }
    final remove = <String>{};
    for (final point in history) {
      if (localDay || point.verifiedIntraday) {
        // UTC identities keep the same points usable in different time zones.
        // Retain enough days for yesterday after a time-zone change.
        // Preserve the entire active chart through a long exchange closure.
        if (point.session?.contains(now) != true &&
            !(point.session != null &&
                point.session!.start == series.latest?.session?.start) &&
            point.time.isBefore(now.subtract(const Duration(days: 4)))) {
          remove.add(_pointId('intraday', point.time));
        }
        continue;
      }
      final key = TradingDayUtil.tradingDayKey(point.time);
      if (key.compareTo(day) < 0 ||
          (key == day && (series.baseline == null || reset != null))) {
        remove.add(_pointId('intraday', point.time));
      }
    }
    if (reset != null && last != null && last.totalProfit == amount) {
      holdingProfit = last.holdingProfit;
      holdingDividends = last.holdingDividends;
      finalClose = last.finalClose;
    }
    final skip =
        !finalClose &&
        reset == null &&
        last != null &&
        !last.finalClose &&
        sameSession &&
        (lastCloseAt == null || !lastCloseAt.isAfter(last.time)) &&
        (!now.isAfter(last.time) ||
            ((session != null || last.totalProfit == amount) &&
                now.difference(last.time) < const Duration(minutes: 10)) ||
            (session != null &&
                StockSession.allClosedAt(session.schedule, last.time)));
    // Dividend-only changes must not insert a flat point into Today's chart.
    // Refresh only the holding breakdown on the deduplicated sample.
    final refreshBreakdown =
        skip &&
        now.isAfter(last.time) &&
        holdingProfit != null &&
        (last.holdingProfit != holdingProfit ||
            last.holdingDividends != holdingDividends);
    if (skip && !refreshBreakdown && remove.isEmpty) {
      onResult?.call(SampleWriteResult.deduplicated);
      return series;
    }
    final saved = await _store.update((current) {
      final next = Map.of(current)
        ..removeWhere((key, _) => remove.contains(key));
      if (!localDay && (series.baseline == null || reset != null)) {
        next['baseline/$day'] = {
          'day': day,
          'baseline': amount,
          if (reset == null) 'openingAt': now.toUtc().toIso8601String(),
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
              finalClose: finalClose,
              localDaySample: localDay,
              session: session,
              awaitingClose: awaitingClose,
            ),
          ]),
        );
      }
      return next;
    }, baseRevision: state.revision);
    onResult?.call(SampleWriteResult.written);
    return localDay
        ? _localSeries(_history(saved.visible, 'intraday'), now)
        : _series(saved.visible, day);
  });

  Future<TodayProfitSeries> clearLocalToday(
    String day,
    double expectedBaseline, {
    DateTime? at,
    StockSnapshot? stocks,
  }) => StorageTransaction.guard(_store.directory, () async {
    final state = await _store.read();
    final now = at ?? DateTime.now();
    final series = _localSeries(
      _history(state.visible, 'intraday'),
      now,
      stocks,
    );
    if (series.day != day || series.baseline != expectedBaseline) {
      throw StateError('Trading day or baseline changed');
    }
    final hidden = {
      for (final p in series.points) _pointId('intraday', p.time),
    };
    final saved = await _store.update(
      (data) => {
        for (final entry in data.entries)
          entry.key: hidden.contains(entry.key)
              ? {
                  ...(entry.value as Map).cast<String, dynamic>(),
                  'chartHidden': true,
                }
              : entry.value,
      },
      baseRevision: state.revision,
    );
    return _localSeries(_history(saved.visible, 'intraday'), now, stocks);
  });

  /// A point's identity is its original UTC time, never its chart index.
  Future<TodayProfitSeries> removePoint(
    ProfitSnapshot point,
    double expectedBaseline, {
    bool localDay = false,
    DateTime? at,
    StockSnapshot? stocks,
  }) => StorageTransaction.guard(_store.directory, () async {
    final state = await _store.read();
    final now = at ?? DateTime.now();
    final day = TradingDayUtil.tradingDayKey(now);
    final series = localDay
        ? _localSeries(_history(state.visible, 'intraday'), now, stocks)
        : _series(state.visible, day);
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
    return localDay
        ? _localSeries(_history(saved.visible, 'intraday'), now, stocks)
        : _series(saved.visible, day);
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
        if ((data['baseline/$day'] as Map?)?['referenceCloseAt'] == null)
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
    final daily = _history(data, 'daily');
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
