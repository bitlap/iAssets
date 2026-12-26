import '../config/stock_config.dart';
import '../models/stock_model.dart';
import '../utils/exchange_session.dart';
import '../utils/stock_calculator.dart';
import 'asset_history.dart';
import 'exchange_rate_service.dart';
import 'serde/closed_position.dart';
import 'serde/stock_snapshot.dart';

/// Archived trades stay in their original currency. Convert realized returns
/// once per cycle, not at every later chart point's exchange rate.
double _convert(ClosedPosition p, double amount, String from, String to) {
  if (amount == 0 || from == to) return amount;
  final factor =
      ExchangeRateService.conversionRateFrom(p.saleRates, from, to) ??
      ExchangeRateService().cachedConversionRate(from, to);
  return factor == null ? double.nan : amount * factor;
}

double _legacyAmount(double amount, String from, String to) {
  if (amount == 0 || from == to) return amount;
  final rate = ExchangeRateService().cachedConversionRate(from, to);
  return rate == null ? double.nan : amount * rate;
}

double _profit(StockSnapshot source, ClosedPosition p) {
  if (source.revision?.needsResolution('closed/${p.id}') == true) {
    return double.nan;
  }
  return p.profit ?? double.nan;
}

typedef _Event = ({DateTime at, double profit, double dividends});

/// Prefix sums avoid replaying the whole archive for every daily point.
class ClosedProfitTimeline {
  final List<_Event> _sums = [];
  DateTime? _flatSince;
  final StockSnapshot _source;
  final String _currency;
  late final bySession = ClosedProfitTimeline(
    _source,
    _currency,
    marketSessions: true,
  );

  ClosedProfitTimeline(
    StockSnapshot source,
    String currency, {
    bool intraday = false,
    bool marketSessions = false,
    void Function(StockModel stock, DateTime time, double value)? onSale,
  }) : _source = source,
       _currency = currency {
    DateTime saleTime(StockModel stock, OperationRecord sale) {
      if (intraday) return sale.date;
      final t = sale.executedAt ?? sale.date;
      return marketSessions ? ExchangeSession.recognizedAt(stock, t) : t;
    }

    final events = <_Event>[];
    for (final p in source.closed) {
      // Live samples reflect when a trade entered the ledger. A backdated
      // sale must not change samples taken before the user recorded it.
      final at = saleTime(p.stock, p.sale);
      final amount =
          _profit(source, p) - (intraday ? p.stats.profitAdjustment : 0);
      final realized = _convert(p, amount, p.stock.currency, currency);
      onSale?.call(p.stock, at, realized);
      events.add((
        at: at,
        profit: realized,
        dividends:
            !intraday &&
                source.revision?.needsResolution('closed/${p.id}') == true
            ? double.nan
            : 0.0,
      ));
      if (intraday) continue;
      for (final d in p.dividends) {
        events.add((
          at: d.date.isAfter(at) ? d.date : at,
          profit: 0.0,
          dividends: _convert(p, d.afterTaxAmount, d.currency, currency),
        ));
      }
    }
    // Older versions kept completed cycles as zero-share stock rows.
    // Never add a second copy of a sale already in the archive.
    if (!intraday) {
      final archived = source.closed.map((p) => p.sale.id).toSet();
      for (final s in source.stocks.where((s) => s.shares == 0)) {
        final rows =
            source.operations[s.positionKey] ?? const <OperationRecord>[];
        final sale = rows
            .where((r) => r.type == StockConfig.opSellType)
            .firstOrNull;
        if (sale == null || archived.contains(sale.id)) continue;
        final stats = StockCalculator.calculateRecordStats(rows);
        final at = saleTime(s, sale);
        final amount =
            stats.hasShareDeficit ||
                s.hasTradeConflict ||
                stats.currentShares != 0
            ? double.nan
            : _legacyAmount(-stats.netCost, s.currency, currency);
        onSale?.call(s, at, amount);
        events.add((at: at, profit: amount, dividends: 0.0));
        for (final d
            in source.dividends[s.positionKey] ?? const <DividendRecord>[]) {
          events.add((
            at: d.date.isAfter(at) ? d.date : at,
            profit: 0.0,
            dividends: _legacyAmount(d.afterTaxAmount, d.currency, currency),
          ));
        }
      }
      if (source.closed.isNotEmpty && source.stocks.isEmpty) {
        _flatSince = source.closed
            .map((p) => saleTime(p.stock, p.sale))
            .reduce((a, b) => a.isAfter(b) ? a : b);
      }
    }
    events.sort((a, b) => a.at.compareTo(b.at));
    var value = 0.0, dividends = 0.0;
    for (final e in events) {
      value += e.profit;
      dividends += e.dividends;
      _sums.add((at: e.at, profit: value, dividends: dividends));
    }
  }

  bool hasCloseBy(DateTime at) =>
      _sums.isNotEmpty && !_sums.first.at.isAfter(at);

  _Event? _through(DateTime at) {
    var lo = 0, hi = _sums.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (_sums[mid].at.isAfter(at)) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo == 0 ? null : _sums[lo - 1];
  }

  // A missing historical purchase cost does not invalidate actual payments.
  double dividendsAt(DateTime at) => _through(at)?.dividends ?? 0;

  double dailyValue(ProfitSnapshot point, bool included) =>
      point.holdingAmount(included) +
      (point.marketCloseCutoff ? bySession : this).amount(point.time, included);

  double amount(DateTime at, bool included) {
    final e = _through(at);
    if (e == null) return 0;
    return e.profit + (included ? e.dividends : 0);
  }

  /// With no remaining securities, realized proceeds need no further quotes.
  /// These boundaries are for display only, never persisted as daily samples.
  Iterable<DateTime> flatBoundaries(
    DateTime? since,
    DateTime now,
    bool included,
  ) sync* {
    final flat = _flatSince?.toUtc();
    if (flat == null || flat.isAfter(now)) return;
    final utc = now.toUtc();
    var end = DateTime.utc(utc.year, utc.month, utc.day, 22);
    while (end.isAfter(now) || end.weekday > DateTime.friday) {
      end = end.subtract(const Duration(days: 1));
    }
    if (flat.isAfter(end)) return;
    final start = since != null && since.isAfter(flat) ? since.toUtc() : flat;
    final times = <DateTime>{
      start,
      if (included)
        for (final e in _sums)
          if (e.at.isAfter(start)) e.at.toUtc(),
      end,
    };
    final seen = <DateTime>{};
    for (final at in times) {
      var close = DateTime.utc(at.year, at.month, at.day, 22);
      if (close.isBefore(at)) close = close.add(const Duration(days: 1));
      while (close.weekday > DateTime.friday) {
        close = close.add(const Duration(days: 1));
      }
      if (!close.isAfter(end) && seen.add(close)) yield close;
    }
  }

  // Only closes after the baseline matter. A missing cost years ago must
  // not disable today's change.
  static ClosedProfitTimeline since(StockSnapshot source, DateTime baseline) =>
      ClosedProfitTimeline(
        StockSnapshot(
          const [],
          const {},
          const {},
          revision: source.revision,
          closed: source.closed
              .where((p) => p.sale.date.isAfter(baseline))
              .toList(),
        ),
        'USD',
        intraday: true,
      );

  static double todayNet(StockSnapshot? source, DateTime now, String currency) {
    if (source == null) return 0;
    final day = localPortfolioDay(now);
    return source.closed
        .where(
          (p) =>
              localPortfolioDay(p.sale.date) == day &&
              !p.sale.date.isAfter(now),
        )
        .fold<double>(0, (v, p) {
          // Include partial exits made earlier on the same local day.
          final proceeds = p.operations
              .where(
                (r) =>
                    r.type == StockConfig.opSellType &&
                    localPortfolioDay(r.date) == day &&
                    !r.date.isAfter(now),
              )
              .fold<double>(0, (sum, r) => sum + r.amount * r.shares - r.fee);
          return v + _convert(p, proceeds, p.stock.currency, currency);
        });
  }
}
