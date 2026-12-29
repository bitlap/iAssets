import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../config/stock_config.dart';
import '../models/corporate_action.dart';
import '../models/stock_model.dart';
import '../utils/exchange_session.dart';
import '../utils/stock_calculator.dart';
import '../utils/exchange_holidays.dart';
import 'asset_history.dart';
import 'exchange_rate_service.dart';
import 'historical_stock_closes.dart';
import 'icloud_storage.dart';
import 'serde/stock_snapshot.dart';
import 'serde/closed_position.dart';
import 'serde/atomic_document.dart';
import 'serde/storage_file_lock.dart';

const stockCloseHistoryTask = 'stock-close-history';

class BackfillThrottled implements Exception {
  const BackfillThrottled();
}

enum BackfillRange {
  quarter(3),
  halfYear(6),
  year(12);

  const BackfillRange(this.months);
  final int months;

  DateTime start(DateTime utc) {
    final last = DateTime.utc(utc.year, utc.month - months + 1, 0);
    return DateTime.utc(last.year, last.month, math.min(utc.day, last.day));
  }
}

enum BackfillIssue { closed, missingPrice, ledger, valuation }

/// Only collected for a manual check. Never persisted or sent to a provider.
class BackfillDetails {
  int existing = 0, noPosition = 0;
  final issues = <BackfillIssue, Map<DateTime, Set<String>>>{};

  void add(BackfillIssue issue, DateTime day, [StockModel? stock]) {
    final symbols = (issues[issue] ??= {})[day] ??= {};
    if (stock != null) symbols.add(stock.symbol);
  }
}

typedef BackfillResult = ({
  int added,
  int skipped,
  int failed,
  BackfillDetails? details,
});
typedef BackfillProgress = void Function(int done, int total);

class StockCloseBackfill {
  Future<bool>? _running;

  Future<bool> check({bool hourly = false}) {
    return _running ??= _run(hourly: hourly)
        .then((_) => true)
        .catchError((Object error) {
          debugPrint('[CloseBackfill] ${error.runtimeType}');
          return false;
        })
        .whenComplete(() => _running = null);
  }

  Future<BackfillResult> manual(
    BackfillRange range,
    BackfillProgress progress,
  ) => _run(hourly: false, range: range, progress: progress);

  Future<BackfillResult> _run({
    required bool hourly,
    BackfillRange? range,
    BackfillProgress? progress,
  }) async {
    // Serialize foreground and native workers without holding any ledger lock
    // during HTTP requests. The OS releases the lock on process termination.
    final dir = await getApplicationDocumentsDirectory();
    final gate = AtomicDocument(dir.path, 'stock_close_manual.json');
    final requested = DateTime.now();
    final details = range == null ? null : BackfillDetails();
    final empty = (added: 0, skipped: 0, failed: 0, details: details);
    final StorageFileLock lock;
    try {
      lock = await StorageFileLock.acquire(
        '${gate.file.path}.lock',
        waitLimit: range == null ? Duration.zero : const Duration(seconds: 50),
      );
    } on TimeoutException {
      if (range == null) return empty;
      rethrow;
    }
    try {
      final started = DateTime.now();
      final manual = range != null;
      final deadline = manual
          ? started.add(const Duration(minutes: 4))
          : requested.add(Duration(seconds: hourly ? 18 : 45));
      if (started.isAfter(deadline)) return empty;
      final day = closeCalendarDay(started);
      if (!manual &&
          !await IcloudStorage.shouldCheckCloseBackfill(
            started,
            hourly: hourly,
          )) {
        return empty;
      }
      final state = await gate.read() ?? <String, dynamic>{};
      final until = DateTime.tryParse(state['retryAt'] as String? ?? '');
      if (manual &&
          until != null &&
          started.isBefore(until) &&
          until.difference(started) <= const Duration(minutes: 1)) {
        throw const BackfillThrottled();
      }
      final source = await IcloudStorage.closeBackfillSource();
      if (source == null) throw StateError('Sync pending');
      final occupied = await IcloudStorage.closeBackfillOccupiedDays();
      final dates = missingDates(started, occupied, range: range);
      final saved = await IcloudStorage.portfolioDays();
      // Profit history can already be complete while the overview has gaps.
      // Share one quote batch. Never add extra dates to stock profit history.
      final requests = {
        ...dates,
        if (!manual &&
            saved.any(
              (row) =>
                  row.day == day &&
                  row.ledgerCoverage ==
                      PortfolioDay.ledgerScope(const [], source.stock.stocks),
            ))
          ...overviewCutoffs(started, saved).values,
      }.toList()..sort();
      if (details != null) {
        details.existing =
            missingDates(started, {}, range: range).length - dates.length;
      }
      if (!manual &&
          !await IcloudStorage.claimCloseBackfill(
            DateTime.now(),
            hourly: hourly,
          )) {
        return empty;
      }
      if (requests.isEmpty) {
        if (!manual && !hourly) {
          await IcloudStorage.setLastCloseBackfillDay(day);
        }
        return empty;
      }
      if (manual) {
        state['retryAt'] = started
            .add(const Duration(minutes: 1))
            .toUtc()
            .toIso8601String();
        await gate.write(state);
      }
      final cooldowns = <String, DateTime>{};
      for (final entry in (state['hosts'] as Map? ?? {}).entries) {
        final until = DateTime.tryParse(entry.value.toString());
        if (until != null && until.isAfter(started)) {
          cooldowns[entry.key as String] = until;
        }
      }
      final client = http.Client();
      final provider = HistoricalStockCloses(
        client,
        deadline: deadline,
        spacing: manual ? const Duration(milliseconds: 200) : Duration.zero,
        cooldowns: cooldowns,
      );
      try {
        final cache = await _CloseQuoteCache.open();
        final latestEligible = missingDates(started, {}).last;
        final failed = <String>{};
        var checked = 0;
        Iterable<DateTime> candidates = dates;
        final rows = await reconstruct(
          source: source.stock,
          dates: requests,
          progress: progress,
          details: details,
          onCandidates: (days) => candidates = days,
          loadCloses: (stock, days) async {
            final result = await cache.load(
              stock,
              days,
              latestDay: closeCalendarDay(latestEligible),
              now: started,
              deadline: deadline,
              manual: manual,
              fetch: () => provider.load(
                stock,
                from: DateTime.parse('${days.first}T00:00:00Z')
                    .subtract(const Duration(days: 40)),
                now: started.toUtc(),
                days: days,
              ),
            );
            if (manual) {
              if (HistoricalStockCloses.exchangeZone(stock) != null &&
                  (!DateTime.now().isBefore(deadline) ||
                      result.prices.isEmpty)) {
                failed.addAll(
                  days.where(
                    (day) =>
                        HistoricalStockCloses.resolve(stock, result, day) ==
                            null &&
                        !_marketClosed(stock, DateTime.parse(day)),
                  ),
                );
              }
              if (++checked % 12 == 0) await cache.flush(started);
            }
            return result;
          },
          loadRates: () async {
            final known = cache.historicalRates;
            if (!manual &&
                candidates.every(
                  (date) =>
                      known.containsKey(closeCalendarDay(date)) ||
                      date.weekday > DateTime.friday,
                ) &&
                cache.recentRates(started)) {
              return known;
            }
            final rates = await provider.loadRates(
              candidates.first,
              candidates.last,
            );
            cache.saveRates(rates, started);
            return {...known, ...rates};
          },
          savedRates: saved,
          loadCurrentRates: () async {
            final service = ExchangeRateService();
            final remaining = deadline.difference(DateTime.now());
            if (remaining > Duration.zero) {
              await service.fetchRates().timeout(
                remaining,
                onTimeout: () => null,
              );
            }
            return service.effectiveRates;
          },
        );
        await cache.flush(started);
        final count = await IcloudStorage.writeCloseBackfills(
          source,
          rows.where((row) => dates.contains(row.time)).toList(),
          DateTime.now(),
        );
        if (count == null) throw StateError('Source changed');
        if (!manual && !hourly) {
          await IcloudStorage.setLastCloseBackfillDay(day);
        }
        return (
          added: count,
          skipped: dates.length - count - failed.length,
          details: details,
          failed: failed.length,
        );
      } finally {
        client.close();
        if (!mapEquals(provider.cooldowns, cooldowns)) {
          state['hosts'] = provider.cooldowns.map(
            (host, until) => MapEntry(host, until.toIso8601String()),
          );
          await gate.write(state);
        }
      }
    } finally {
      lock.close();
    }
  }

  // One portfolio valuation time after regular market closes, shared across
  // exchanges. The extra microsecond identifies reconstructed dates reliably.
  static List<DateTime> missingDates(
    DateTime now,
    Set<String> occupied, {
    BackfillRange? range,
  }) {
    final today = now.toUtc();
    final dates = <DateTime>[];
    final midnight = DateTime.utc(today.year, today.month, today.day);
    final first = range == null
        ? 29
        : midnight.difference(range.start(today)).inDays;
    for (var i = first; i >= 0; i--) {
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

  /// Read-only recovery for older endpoints. Never fetch quotes or replace
  /// the original daily point. A mismatch leaves the detail unavailable.
  static Future<Map<DateTime, Map<String, double>>> cachedBreakdowns(
    StockSnapshot ledger,
    List<ProfitSnapshot> points,
    String currency,
  ) async {
    if (points.isEmpty) return {};
    final cache = await _CloseQuoteCache.open();
    final originals = {for (final p in points) p.time.toUtc(): p};
    final dates = originals.keys.toList()..sort();
    final rebuilt = await reconstruct(
      source: ledger,
      dates: dates,
      legacyDates: {
        for (final p in points)
          if (!p.marketCloseCutoff) p.time.toUtc(),
      },
      savedRates: const [],
      loadRates: () async => {
        for (final d in dates) closeCalendarDay(d): originals[d]!.closingRates!,
      },
      loadCloses: (stock, days) async => cache.read(stock).data,
    );
    final result = <DateTime, Map<String, double>>{};
    for (final p in rebuilt) {
      final factor =
          ExchangeRateService.conversionRateFrom(
            p.closingRates,
            'USD',
            currency,
          ) ??
          ExchangeRateService().cachedConversionRate('USD', currency);
      if (factor == null) continue;
      final original = originals[p.time]!;
      if ((original.holdingProfit! - p.holdingProfit! * factor).abs() <
          .00001) {
        result[p.time] = p.cycleProfits!.map((k, v) => MapEntry(k, v * factor));
      }
    }
    return result;
  }

  static bool _marketClosed(StockModel stock, DateTime day) =>
      ExchangeHolidays.closed(HistoricalStockCloses.exchangeZone(stock), day);

  // For each missing local day use the latest completed global close batch
  // (22:00 UTC) available before local midnight, never a later close.
  static Map<DateTime, DateTime> overviewCutoffs(
    DateTime now,
    List<PortfolioDay> history,
  ) {
    final today = now.toLocal();
    final saved = {for (final row in history) row.day: row};
    final current = saved[localPortfolioDay(today)];
    if (current == null ||
        current.legacy != null ||
        current.hasConfiguredCrypto ||
        current.amounts.isEmpty ||
        current.amounts.keys.any((k) => k.kind != 'stock')) {
      return {};
    }
    final result = <DateTime, DateTime>{};
    for (int i = 1; i <= 29; i++) {
      final date = DateTime(today.year, today.month, today.day - i);
      final existing = saved[localPortfolioDay(date)];
      if (existing != null) {
        if (existing.legacy != null ||
            existing.hasConfiguredCrypto ||
            existing.amounts.keys.any((k) => k.kind != 'stock')) {
          break;
        }
        continue;
      }
      final end = DateTime(date.year, date.month, date.day + 1).toUtc();
      var cutoff = DateTime.utc(end.year, end.month, end.day, 22, 0, 0, 0, 1);
      if (!cutoff.isBefore(end)) {
        cutoff = cutoff.subtract(const Duration(days: 1));
      }
      result[date] = cutoff;
    }
    return result;
  }

  static Future<List<PortfolioDay>> withOverviewEstimates(
    List<PortfolioDay> history,
  ) async {
    final missing = overviewCutoffs(DateTime.now(), history);
    if (missing.isEmpty) return history;
    try {
      final source = await IcloudStorage.loadStockSnapshot();
      final current = history.firstWhere(
        (day) => day.day == localPortfolioDay(DateTime.now()),
      );
      if (current.ledgerCoverage !=
          PortfolioDay.ledgerScope(const [], source.stocks)) {
        return history;
      }
      final cache = await _CloseQuoteCache.open();
      final estimates = <PortfolioDay>[];
      final byCutoff = {for (final e in missing.entries) e.value: e.key};
      await reconstruct(
        source: source,
        dates: byCutoff.keys.toList()..sort(),
        loadCloses: (stock, _) async => cache.read(stock).data,
        loadRates: () async => cache.historicalRates,
        savedRates: const [],
        onValuation: (date, amounts, fx) {
          final estimate = PortfolioDay.stockEstimate(
            byCutoff[date]!,
            date,
            amounts,
            fx,
          );
          if (estimate != null) estimates.add(estimate);
        },
      );
      return [...history, ...estimates];
    } catch (error) {
      debugPrint('[Overview] close cache: ${error.runtimeType}');
      return history;
    }
  }

  static Future<List<ProfitSnapshot>> reconstruct({
    void Function(DateTime, Map<AssetBucket, double>, Map<String, double>)?
    onValuation,
    BackfillDetails? details,
    Set<DateTime> legacyDates = const {},
    required StockSnapshot source,
    required List<DateTime> dates,
    required Future<HistoricalCloses> Function(StockModel, Set<String>)
    loadCloses,
    required Future<Map<String, Map<String, double>>> Function() loadRates,
    required List<PortfolioDay> savedRates,
    Future<Map<String, double>> Function()? loadCurrentRates,
    void Function(Iterable<DateTime>)? onCandidates,
    BackfillProgress? progress,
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
      if (details != null) {
        for (final date in dates) {
          details.add(BackfillIssue.ledger, date);
        }
      }
      return [];
    }
    final cutoffs = <(String, DateTime), DateTime>{};
    DateTime cutoff(StockModel stock, DateTime date) {
      final zone = ExchangeSession.exchangeZone(stock);
      if (zone == null || legacyDates.contains(date)) return date;
      return cutoffs.putIfAbsent((
        zone,
        date,
      ), () => ExchangeSession.boundary(zone, date, forward: false));
    }

    final first = dates.reduce((a, b) => a.isBefore(b) ? a : b).toUtc();
    final start = DateTime.utc(first.year, first.month, first.day);
    final cycles = [
      for (final stock in source.stocks)
        _HoldingCycle(
          stock,
          source.operations[stock.positionKey] ?? [],
          source.dividends[stock.positionKey] ?? [],
        ),
      for (final position in source.closed)
        if (!ExchangeSession.recognizedAt(
          position.stock,
          position.sale.executedAt ?? position.sale.date,
        ).isBefore(start))
          _HoldingCycle(
            position.stock,
            position.operations,
            position.dividends,
          ),
    ];

    final states = <DateTime, List<_HistoricalPosition>>{};
    if (cycles.isEmpty) {
      details?.noPosition = dates.length;
      onCandidates?.call(const []);
      return [];
    }
    final needs = <String, (StockModel, Set<String>)>{};
    final budget = Stopwatch()..start();
    for (final date in dates) {
      if (budget.elapsedMilliseconds >= 8) {
        await Future<void>.delayed(Duration.zero);
        budget.reset();
      }
      final positions = <_HistoricalPosition>[];
      var uncertain = false;
      for (final cycle in cycles) {
        try {
          final position = cycle.positionAt(
            cutoff(cycle.stock, date),
            date,
            legacyDates.contains(date),
          );
          if (position != null) positions.add(position);
        } on FormatException {
          details?.add(BackfillIssue.ledger, date, cycle.stock);
          uncertain = true;
          break;
        }
      }
      if (uncertain) continue;
      if (positions.isEmpty) {
        details?.noPosition++;
        continue;
      }
      states[date] = positions;
      for (final position in positions) {
        final stock = position.cycle.stock;
        if (position.shares > 0 && !stock.isCustom) {
          needs
              .putIfAbsent(stock.securityKey, () => (stock, {}))
              .$2
              .add(closeCalendarDay(date));
        }
      }
    }
    onCandidates?.call(states.keys);
    if (states.isEmpty) return [];

    final queue = needs.values.toList();
    progress?.call(0, needs.length);
    final quotes = <String, HistoricalCloses>{};
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final (stock, days) = queue.removeLast();
        quotes[stock.securityKey] = await loadCloses(stock, days);
        progress?.call(quotes.length, needs.length);
      }
    }

    // Start FX and quote requests together, and observe failures from both.
    var rates = <String, Map<String, double>>{};
    await Future.wait([
      if (needs.isNotEmpty) loadRates().then((value) => rates = value),
      ...List.generate(math.min(3, queue.length), (_) => worker()),
    ]);
    final saved = {
      for (final row in savedRates)
        if (row.rates.isNotEmpty) row.day: row.rates,
    };
    // One shared fallback per run. Read-only reconstruction uses recorded rates only.
    Map<String, double>? current;
    final result = <ProfitSnapshot>[];
    for (final entry in states.entries) {
      if (budget.elapsedMilliseconds >= 8) {
        await Future<void>.delayed(Duration.zero);
        budget.reset();
      }
      final date = entry.key;
      final day = closeCalendarDay(date);
      final fx = {'USD': 1.0, ...?rates[day], ...?saved[day]};
      Future<void> fillMissing(String currency) async {
        if (loadCurrentRates == null ||
            ExchangeRateService.conversionRateFrom(fx, currency, 'USD') !=
                null) {
          return;
        }
        current ??= await loadCurrentRates();
        // Store the actual conversion used, never a synthetic penny currency.
        final code = currency == 'GBp' || currency == 'GBX' ? 'GBP' : currency;
        final rate = current![code];
        if (ExchangeRateService.supportedCurrencies.contains(code) &&
            rate != null &&
            rate.isFinite &&
            rate > 0) {
          fx[code] = rate;
        }
      }

      double? usd(double value, String currency) {
        if (value == 0) return 0;
        final factor = ExchangeRateService.conversionRateFrom(
          fx,
          currency,
          'USD',
        );
        return factor == null ? null : value * factor;
      }

      final amounts = <AssetBucket, double>{};
      final parts = <String, double>{};
      var holding = 0.0;
      var adjusted = 0.0;
      var dividends = 0.0;
      var complete = true;
      for (final p in entry.value) {
        final stock = p.cycle.stock;
        // A confirmed exit is zero in the holding series. Realized P&L
        // comes from the sale ledger, not an end-of-day quote.
        if (p.shares == 0) continue;
        final history = stock.isCustom ? null : quotes[stock.securityKey];
        final close = history == null
            ? null
            : HistoricalStockCloses.resolve(
                stock,
                history,
                day,
                ledgerSplits: p.splitDays,
              );
        if (close == null) {
          details?.add(
            _marketClosed(stock, date)
                ? BackfillIssue.closed
                : BackfillIssue.missingPrice,
            date,
            stock,
          );
          complete = false;
          continue;
        }
        if (!p.matchesSplits(history!.splits, cutoff(stock, date))) {
          details?.add(BackfillIssue.ledger, date, stock);
          complete = false;
          continue;
        }
        await fillMissing(close.currency);
        if (stock.currency != close.currency) await fillMissing(stock.currency);
        final price = usd(close.price * p.shares, close.currency);
        final cost = usd(p.cost, stock.currency);
        final correction = usd(p.adjustment, stock.currency);
        if (price == null || cost == null || correction == null) {
          details?.add(BackfillIssue.valuation, date, stock);
          complete = false;
          continue;
        }
        if (onValuation != null) {
          final key = (
            kind: 'stock',
            currency: close.currency,
            name: null,
            market: stock.marketType,
            account: stock.institutionId,
          );
          amounts[key] = (amounts[key] ?? 0) + close.price * p.shares;
        }
        parts[p.cycle.key] = price - cost;
        holding += price - cost;
        adjusted += price - cost - correction;
        for (final dividend in p.cycle.dividends) {
          if (closeCalendarDay(dividend.date).compareTo(day) > 0) continue;
          await fillMissing(dividend.currency);
          final converted = usd(dividend.afterTaxAmount, dividend.currency);
          if (converted == null) {
            details?.add(BackfillIssue.valuation, date, stock);
            complete = false;
            break;
          }
          dividends += converted;
        }
        if (!complete && details == null) break;
      }
      if (complete &&
          holding.isFinite &&
          adjusted.isFinite &&
          dividends.isFinite) {
        onValuation?.call(date, amounts, fx);
        result.add(
          ProfitSnapshot(
            time: date,
            totalProfit: adjusted,
            holdingProfit: holding,
            holdingDividends: dividends,
            closingRates: Map.unmodifiable(fx),
            marketCloseCutoff: !legacyDates.contains(date),
            cycleProfits: Map.unmodifiable(parts),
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

  late final key = profitCycleKey(stock, records);
  late final _timed =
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
  _HistoricalPosition? _lastPosition;
  _HistoricalPosition? positionAt(DateTime cutoff, DateTime date, bool legacy) {
    // Reuse cost and split history between trades. Keep checking zero-share
    // positions because the closing day is special.
    final previous = _lastPosition;
    if (previous != null &&
        previous.shares > 0 &&
        !previous.rows.first.date.isAfter(cutoff) &&
        (_timed.length == previous.rows.length ||
            _timed[_timed.length - previous.rows.length - 1].$3.isAfter(
              cutoff,
            ))) {
      return previous;
    }
    final asOf = [
      for (final (_, row, time) in _timed)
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
              closeCalendarDay(
                    (legacy
                            ? row.date
                            : ExchangeSession.recognizedAt(stock, row.date))
                        .toUtc(),
                  ) ==
                  closeCalendarDay(date.toUtc()),
        )) {
      return null;
    }
    return _lastPosition = _HistoricalPosition(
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

  late final splitDays = {
    for (final row in rows)
      if (row.corporateAction case final action?) action.event.day,
  };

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
    final file = AtomicDocument(dir.path, 'stock_close_verified_cache.json');
    try {
      final entries = await file.locked(file.read);
      return _CloseQuoteCache(file, entries ?? {});
    } catch (_) {
      return _CloseQuoteCache(null, {});
    }
  }

  ({HistoricalCloses data, Set<String> checked, DateTime? checkedAt}) read(
    StockModel stock,
  ) {
    final raw = _entries[stock.securityKey];
    final prices = <String, HistoricalClose>{};
    var splitEvents = <CorporateAction>[];
    final suspensions = <String>{};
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
        for (final day
            in (raw['suspensions'] as List? ?? const []).whereType<String>()) {
          if (DateTime.tryParse(day)?.toIso8601String().substring(0, 10) ==
              day) {
            suspensions.add(day);
          }
        }
        splitEvents = [
          for (final json in (raw['splits'] as List))
            CorporateAction.fromJson((json as Map).cast<String, dynamic>()),
        ];
      } catch (_) {
        prices.clear();
        suspensions.clear();
        splitEvents.clear();
        checkedAt = null;
      }
    }
    return (
      data: (prices: prices, splits: splitEvents, suspensions: suspensions),
      checked: checked,
      checkedAt: checkedAt,
    );
  }

  Future<HistoricalCloses> load(
    StockModel stock,
    Set<String> days, {
    required String latestDay,
    required DateTime now,
    required DateTime deadline,
    required Future<HistoricalCloses> Function() fetch,
    required bool manual,
  }) async {
    final key = stock.securityKey;
    final cached = read(stock);
    final prices = cached.data.prices;
    final splitEvents = cached.data.splits;
    final suspensions = cached.data.suspensions;
    final checked = cached.checked;
    final checkedAt = cached.checkedAt;
    final age = checkedAt == null ? null : now.difference(checkedAt);
    final hasRequests = days.any(
      (day) =>
          HistoricalStockCloses.resolve(stock, cached.data, day) == null &&
          (manual ||
              !checked.contains(day) ||
              age == null ||
              age.isNegative ||
              age >= Duration(hours: day == latestDay ? 1 : 6)),
    );
    if (!hasRequests || !DateTime.now().isBefore(deadline)) {
      return (prices: prices, splits: splitEvents, suspensions: suspensions);
    }
    final result = await fetch();
    // A range response may include today's still-trading candle.
    for (final entry in result.prices.entries) {
      if (entry.key.compareTo(latestDay) <= 0) prices[entry.key] = entry.value;
    }
    suspensions.addAll(
      result.suspensions.where((d) => d.compareTo(latestDay) <= 0),
    );
    suspensions.removeAll(prices.keys);
    final events = {
      for (final event in splitEvents) event.id: event,
      for (final event in result.splits) event.id: event,
    };
    if (DateTime.now().isBefore(deadline) || result.prices.isNotEmpty) {
      final earliest = closeCalendarDay(
        now.toUtc().subtract(const Duration(days: 410)),
      );
      _entries[key] = {
        'checkedAt': now.toUtc().toIso8601String(),
        'checked': days.toList(),
        'suspensions': suspensions
            .where((d) => d.compareTo(earliest) >= 0)
            .toList(),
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
    return (
      prices: prices,
      splits: events.values.toList(),
      suspensions: suspensions,
    );
  }

  Map<String, Map<String, double>> get historicalRates {
    final entry = _entries['@fx'];
    if (entry is! Map || entry['days'] is! Map) return {};
    final rows = entry['days'] as Map;
    return {
      for (final e in rows.entries)
        e.key as String: {
          for (final rate in (e.value as Map).entries)
            rate.key as String: (rate.value as num).toDouble(),
        },
    };
  }

  bool recentRates(DateTime now) {
    final last = DateTime.tryParse(
      _entries['@fx']?['checkedAt'] as String? ?? '',
    );
    return last != null &&
        !last.isAfter(now) &&
        now.difference(last) < const Duration(hours: 6);
  }

  void saveRates(Map<String, Map<String, double>> rates, DateTime now) {
    if (rates.isEmpty) return;
    final earliest = closeCalendarDay(
      now.toUtc().subtract(const Duration(days: 35)),
    );
    _entries['@fx'] = {
      'checkedAt': now.toUtc().toIso8601String(),
      'days': {...historicalRates, ...rates}
        ..removeWhere((d, _) => d.compareTo(earliest) < 0),
    };
    _dirty = true;
  }

  Future<void> flush(DateTime now) async {
    final document = _document;
    if (document == null || !_dirty) return;
    final earliest = now
        .subtract(const Duration(days: 410))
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
