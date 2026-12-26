import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../config/stock_config.dart';
import '../models/corporate_action.dart';
import '../models/stock_model.dart';
import '../utils/stock_calculator.dart';
import 'asset_history.dart';
import 'exchange_rate_service.dart';
import 'historical_stock_closes.dart';
import 'icloud_storage.dart';
import 'serde/stock_snapshot.dart';
import 'serde/atomic_document.dart';

const stockCloseHistoryTask = 'stock-close-history';

class StockCloseBackfill {
  Future<bool>? _running;

  Future<bool> check({bool hourly = false}) {
    return _running ??= _check(hourly: hourly)
        .whenComplete(() => _running = null);
  }

  Future<bool> _check({required bool hourly}) async {
    final started = DateTime.now();
    final deadline = started.add(Duration(seconds: hourly ? 18 : 45));
    final day = closeCalendarDay(started);
    final client = http.Client();
    try {
      if (!await IcloudStorage.shouldCheckCloseBackfill(
        started,
        hourly: hourly,
      )) {
        return true;
      }
      final source = await IcloudStorage.closeBackfillSource();
      if (source == null) return false;
      final occupied = await IcloudStorage.closeBackfillOccupiedDays();
      final dates = missingDates(started, occupied);
      if (!await IcloudStorage.claimCloseBackfill(
        DateTime.now(),
        hourly: hourly,
      )) {
        return true;
      }
      if (dates.isEmpty) {
        if (!hourly) await IcloudStorage.setLastCloseBackfillDay(day);
        return true;
      }
      final provider = HistoricalStockCloses(client, deadline: deadline);
      final cache = await _CloseQuoteCache.open();
      final latestEligible = missingDates(started, {}).last;
      final rows = await reconstruct(
        source: source,
        dates: dates,
        loadCloses: (stock, days) => cache.load(
          stock,
          days,
          latestDay: closeCalendarDay(latestEligible),
          now: started,
          deadline: deadline,
          fetch: () => provider.load(
            stock,
            from: dates.first.subtract(const Duration(days: 7)),
            now: started.toUtc(),
            days: days,
          ),
        ),
        loadRates: () => provider.loadRates(dates.first, dates.last),
        savedRates: await IcloudStorage.portfolioDays(),
      );
      await cache.flush(started);
      if (!await IcloudStorage.writeCloseBackfills(
        source,
        rows,
        DateTime.now(),
      )) {
        return false;
      }
      if (!hourly) await IcloudStorage.setLastCloseBackfillDay(day);
      return true;
    } catch (error) {
      debugPrint('[CloseBackfill] ${error.runtimeType}');
      return false;
    } finally {
      client.close();
    }
  }

  // One portfolio valuation time after regular market closes, shared across
  // exchanges. The extra microsecond identifies reconstructed dates reliably.
  static List<DateTime> missingDates(DateTime now, Set<String> occupied) {
    final today = now.toUtc();
    final dates = <DateTime>[];
    for (var i = 29; i >= 0; i--) {
      final cutoff = DateTime.utc(
        today.year,
        today.month,
        today.day - i,
        22,
        0,
        0,
        0,
        1,
      );
      if (cutoff.weekday <= DateTime.friday &&
          cutoff.isBefore(now) &&
          !occupied.contains(closeCalendarDay(cutoff))) {
        dates.add(cutoff);
      }
    }
    return dates;
  }

  static Future<List<ProfitSnapshot>> reconstruct({
    required StockSnapshot source,
    required List<DateTime> dates,
    required Future<HistoricalCloses> Function(StockModel, Set<String>)
    loadCloses,
    required Future<Map<String, Map<String, double>>> Function() loadRates,
    required List<PortfolioDay> savedRates,
  }) async {
    if (dates.isEmpty) return [];
    if (source.stocks.any(
          (stock) =>
              stock.hasTradeConflict ||
              (stock.shares > 0 &&
                  (source.operations[stock.positionKey]?.isEmpty ?? true)),
        ) ||
        source.closed.any(
          (position) =>
              source.revision?.needsResolution('closed/${position.id}') == true,
        )) {
      return [];
    }
    final cycles = [
      for (final stock in source.stocks)
        _HoldingCycle(
          stock,
          source.operations[stock.positionKey] ?? [],
          source.dividends[stock.positionKey] ?? [],
        ),
      for (final position in source.closed)
        if (!position.sale.date.isBefore(
              dates.first.subtract(const Duration(days: 1)),
            ) ||
            (position.sale.executedAt?.isAfter(dates.first) ?? false))
          _HoldingCycle(
            position.stock,
            position.operations,
            position.dividends,
          ),
    ];
    if (cycles.isEmpty) return [];

    final states = <DateTime, List<_HistoricalPosition>>{};
    final needs = <String, (StockModel, Set<String>)>{};
    for (final date in dates) {
      final positions = <_HistoricalPosition>[];
      var uncertain = false;
      for (final cycle in cycles) {
        try {
          final position = cycle.positionAt(date);
          if (position != null) positions.add(position);
        } on FormatException {
          uncertain = true;
          break;
        }
      }
      if (uncertain || positions.isEmpty) continue;
      states[date] = positions;
      for (final position in positions) {
        final stock = position.cycle.stock;
        if (!stock.isCustom) {
          needs
              .putIfAbsent(stock.securityKey, () => (stock, {}))
              .$2
              .add(closeCalendarDay(date));
        }
      }
    }
    if (needs.isEmpty) return [];

    final queue = needs.values.toList();
    final quotes = <String, HistoricalCloses>{};
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final (stock, days) = queue.removeLast();
        quotes[stock.securityKey] = await loadCloses(stock, days);
      }
    }

    // Start FX and quote requests together, and observe failures from both.
    var rates = <String, Map<String, double>>{};
    await Future.wait([
      loadRates().then((value) => rates = value),
      ...List.generate(math.min(3, queue.length), (_) => worker()),
    ]);
    final saved = {
      for (final row in savedRates)
        if (row.rates.isNotEmpty) row.day: row.rates,
    };
    final result = <ProfitSnapshot>[];
    for (final entry in states.entries) {
      final date = entry.key;
      final day = closeCalendarDay(date);
      final fx = {'USD': 1.0, ...?rates[day], ...?saved[day]};
      double? usd(double value, String currency) {
        if (value == 0) return 0;
        final factor = ExchangeRateService.conversionRateFrom(
          fx,
          currency,
          'USD',
        );
        return factor == null ? null : value * factor;
      }

      var holding = 0.0;
      var adjusted = 0.0;
      var dividends = 0.0;
      var complete = true;
      for (final p in entry.value) {
        final stock = p.cycle.stock;
        final history = quotes[stock.securityKey];
        final close = history?.prices[day];
        if (close == null || !p.matchesSplits(history!.splits, date)) {
          complete = false;
          break;
        }
        // Match the existing holding curve: a confirmed full exit contributes
        // zero. The closing row still requires that day's market data.
        if (p.shares == 0) continue;
        final price = usd(close.price * p.shares, close.currency);
        final cost = usd(p.cost, stock.currency);
        final correction = usd(p.adjustment, stock.currency);
        if (price == null || cost == null || correction == null) {
          complete = false;
          break;
        }
        holding += price - cost;
        adjusted += price - cost - correction;
        for (final dividend in p.cycle.dividends) {
          if (closeCalendarDay(dividend.date).compareTo(day) > 0) continue;
          final converted = usd(dividend.afterTaxAmount, dividend.currency);
          if (converted == null) {
            complete = false;
            break;
          }
          dividends += converted;
        }
        if (!complete) break;
      }
      if (complete &&
          holding.isFinite &&
          adjusted.isFinite &&
          dividends.isFinite) {
        result.add(
          ProfitSnapshot(
            time: date,
            totalProfit: adjusted,
            holdingProfit: holding,
            holdingDividends: dividends,
            closingRates: Map.unmodifiable(fx),
          ),
        );
      }
    }
    return result;
  }
}

class _HoldingCycle {
  _HoldingCycle(this.stock, this.records, this.dividends);

  final StockModel stock;
  final List<OperationRecord> records;
  final List<DividendRecord> dividends;

  _HistoricalPosition? positionAt(DateTime cutoff) {
    final timed =
        [
          for (final (index, row) in records.indexed)
            (
              index,
              row,
              row.corporateAction?.event.effectiveAt ??
                  row.executedAt ??
                  row.date,
            ),
        ]..sort((a, b) {
          final order = b.$3.compareTo(a.$3);
          return order == 0 ? a.$1.compareTo(b.$1) : order;
        });
    final asOf = [
      for (final (_, row, time) in timed)
        if (!time.isAfter(cutoff))
          row.copyWith(date: time, operationTime: row.operationTime),
    ];
    if (asOf.isEmpty) {
      final first = records.reduceOrNullByDate();
      // A correction-only or sell-only history cannot prove the account held
      // zero before its first entry.
      if (first != null && first.type != StockConfig.opBuyType) {
        throw const FormatException('Missing opening trade');
      }
      return null;
    }
    final stats = StockCalculator.calculateRecordStats(asOf);
    if (stats.hasShareDeficit ||
        !stats.currentShares.isFinite ||
        !stats.netCost.isFinite) {
      throw const FormatException('Incomplete stock transactions');
    }
    if (stats.currentShares == 0 &&
        !asOf.any(
          (row) =>
              row.action == TradeAction.close &&
              closeCalendarDay(row.date.toUtc()) == closeCalendarDay(cutoff),
        )) {
      return null;
    }
    return _HistoricalPosition(
      this,
      stats.currentShares,
      stats.netCost,
      stats.profitAdjustment,
      asOf,
    );
  }
}

class _HistoricalPosition {
  _HistoricalPosition(
    this.cycle,
    this.shares,
    this.cost,
    this.adjustment,
    this.rows,
  );

  final _HoldingCycle cycle;
  final double shares, cost, adjustment;
  final List<OperationRecord> rows;

  bool matchesSplits(List<CorporateAction> events, DateTime cutoff) {
    final opened = rows.last.date;
    return events.every(
      (event) =>
          !event.isDue(cutoff) ||
          !event.effectiveAt.isAfter(opened) ||
          rows.any(
            (record) =>
                record.corporateAction?.event.id == event.id &&
                record.corporateAction?.event.factor == event.factor,
          ),
    );
  }
}

extension on List<OperationRecord> {
  OperationRecord? reduceOrNullByDate() => isEmpty
      ? null
      : reduce(
          (a, b) =>
              (a.executedAt ?? a.date).isBefore(b.executedAt ?? b.date) ? a : b,
        );
}

/// Keep verified raw closes between runs so large portfolios can finish across
/// several background slots. Only public quote data is cached locally.
class _CloseQuoteCache {
  _CloseQuoteCache(this._document, this._entries);

  final AtomicDocument? _document;
  final Map<String, dynamic> _entries;
  bool _dirty = false;

  static Future<_CloseQuoteCache> open() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = AtomicDocument(dir.path, 'stock_close_quote_cache.json');
    try {
      final entries = await file.locked(file.read);
      return _CloseQuoteCache(file, entries ?? {});
    } catch (_) {
      return _CloseQuoteCache(null, {});
    }
  }

  Future<HistoricalCloses> load(
    StockModel stock,
    Set<String> days, {
    required String latestDay,
    required DateTime now,
    required DateTime deadline,
    required Future<HistoricalCloses> Function() fetch,
  }) async {
    final key = stock.securityKey;
    final raw = _entries[key];
    final prices = <String, HistoricalClose>{};
    var splitEvents = <CorporateAction>[];
    DateTime? checkedAt;
    Set<String> checked = {};
    if (raw is Map) {
      try {
        checkedAt = DateTime.parse(raw['checkedAt'] as String);
        checked = (raw['checked'] as List).cast<String>().toSet();
        for (final e in (raw['prices'] as Map).entries) {
          final row = e.value as List;
          final price = (row[0] as num).toDouble();
          final currency = row[1] as String;
          if (price.isFinite && price > 0) {
            prices[e.key as String] = (price: price, currency: currency);
          }
        }
        splitEvents = [
          for (final json in (raw['splits'] as List))
            CorporateAction.fromJson((json as Map).cast<String, dynamic>()),
        ];
      } catch (_) {
        prices.clear();
        splitEvents.clear();
        checkedAt = null;
      }
    }
    final age = checkedAt == null ? null : now.difference(checkedAt);
    final hasRequests = days.any(
      (day) =>
          !prices.containsKey(day) &&
          (!checked.contains(day) ||
              age == null ||
              age.isNegative ||
              age >= Duration(hours: day == latestDay ? 1 : 6)),
    );
    if (!hasRequests || !DateTime.now().isBefore(deadline)) {
      return (prices: prices, splits: splitEvents);
    }
    final result = await fetch();
    prices.addAll(result.prices);
    final events = {
      for (final event in splitEvents) event.id: event,
      for (final event in result.splits) event.id: event,
    };
    if (DateTime.now().isBefore(deadline) || result.prices.isNotEmpty) {
      final earliest = closeCalendarDay(
        now.toUtc().subtract(const Duration(days: 38)),
      );
      _entries[key] = {
        'checkedAt': now.toUtc().toIso8601String(),
        'checked': days.toList(),
        'prices': {
          for (final e in prices.entries)
            if (e.key.compareTo(earliest) >= 0)
              e.key: [e.value.price, e.value.currency],
        },
        'splits': [
          for (final event in events.values)
            if (event.day.compareTo(earliest) >= 0) event.toJson(),
        ],
      };
      _dirty = true;
    }
    return (prices: prices, splits: events.values.toList());
  }

  Future<void> flush(DateTime now) async {
    final document = _document;
    if (document == null || !_dirty) return;
    final earliest = now
        .subtract(const Duration(days: 38))
        .toUtc()
        .toIso8601String();
    try {
      await document.locked(
        () => document.write({
          for (final e in _entries.entries)
            if (e.value is Map &&
                (e.value['checkedAt'] is String) &&
                (e.value['checkedAt'] as String).compareTo(earliest) >= 0)
              e.key: e.value,
        }),
      );
    } catch (error) {
      debugPrint('[CloseBackfill] quote cache: ${error.runtimeType}');
    }
  }
}
