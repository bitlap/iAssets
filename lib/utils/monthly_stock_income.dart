import '../config/stock_config.dart';
import '../models/stock_model.dart';
import 'annual_income.dart';
import 'exchange_session.dart';
import '../services/closed_profit.dart';
import '../services/serde/stock_snapshot.dart';
import '../services/serde/closed_position.dart';
import '../services/stock_close_backfill.dart';

typedef StockMonth = ({
  DateTime date,
  DateTime through,
  double amount,
  List<StockAccountResult>? accounts,
  List<StockAccountResult>? priorAccounts,
  Map<(String, String?), int> trades,
});
typedef StockAccountResult = ({StockModel stock, double amount});

class StockIncomeGroup {
  StockIncomeGroup(this.stock);
  final StockModel stock;
  final accounts = <String?, double>{};
  final trades = <String?, int>{};
  final months = <int>{};
  int get tradeCount => trades.values.fold(0, (a, b) => a + b);
  double? previous;
  double? share;
  double get total => accounts.values.fold(0.0, (sum, v) => sum + v);
  double? get changePercent {
    final base = previous;
    if (base == null || base.abs() < .005) return null;
    return (total - base) / base.abs() * 100;
  }
}

/// Aggregate only the selected adjacent month pairs, never bridge a gap.
List<StockIncomeGroup> stockIncomeGroups(Iterable<StockMonth> months) {
  final groups = <String, StockIncomeGroup>{};
  final prior = <String, double>{};
  var comparable = true, complete = true;
  var net = 0.0;
  for (final month in months) {
    net += month.amount;
    if (month.accounts == null) complete = false;
    if (month.priorAccounts == null) comparable = false;
    for (final item in month.priorAccounts ?? const <StockAccountResult>[]) {
      prior.update(
        item.stock.securityKey,
        (v) => v + item.amount,
        ifAbsent: () => item.amount,
      );
    }
    for (final item in month.accounts ?? const <StockAccountResult>[]) {
      final stock = item.stock;
      final group = groups.putIfAbsent(
        stock.securityKey,
        () => StockIncomeGroup(stock),
      );
      group.months.add(month.date.month);
      group.accounts.update(
        stock.institutionId,
        (v) => v + item.amount,
        ifAbsent: () => item.amount,
      );
    }
  }
  for (final group in groups.values) {
    final key = group.stock.securityKey;
    if (complete && comparable) group.previous = prior[key];
    if (complete && net.isFinite && net.abs() >= .005) {
      group.share = group.total / net;
    }
    for (final account in group.accounts.keys) {
      group.trades[account] = months
          .where((m) => m.accounts != null)
          .fold<int>(0, (n, m) => n + (m.trades[(key, account)] ?? 0));
    }
  }
  return groups.values.toList()..sort((a, b) {
    final order = b.total.compareTo(a.total);
    return order != 0
        ? order
        : a.stock.securityKey.compareTo(b.stock.securityKey);
  });
}

int _monthKey(DateTime date) => date.year * 12 + date.month - 1;

// The calendar, comparison periods and account detail must agree on the
// same close. Exclude conflicting dates even when input arrives out of order.
Map<int, ProfitSnapshot> _validCloses(
  Iterable<ProfitSnapshot> points,
  ClosedProfitTimeline closed,
  DateTime now,
  bool demo,
) {
  final byDay = <int, ProfitSnapshot>{};
  final seen = <int>{};
  for (final p in points) {
    if (p.verifiedIntraday ||
        p.time.isAfter(now) ||
        (!demo && !p.closeBackfilled)) {
      continue;
    }
    final d = demo ? p.time : p.time.toUtc();
    if (d.weekday > 5 || _monthKey(d) > _monthKey(now)) continue;
    final key = _monthKey(d) * 32 + d.day;
    if (!seen.add(key)) {
      byDay.remove(key);
    } else if (p.holdingProfit != null &&
        closed.dailyValue(p, false).isFinite) {
      byDay[key] = p;
    }
  }
  return byDay;
}

/// Separate the full calendar series from comparable, elapsed periods.
/// Null means no exposure, NaN means an expected close could not be verified.
class StockPeriods {
  const StockPeriods.empty()
    : months = const [],
      _daily = const {},
      _invested = const {},
      _byMonth = const {};
  final List<StockMonth> months;
  final Map<int, double> _daily;
  final Set<int> _invested;
  final Map<int, StockMonth> _byMonth;
  StockPeriods(
    this.months,
    List<ProfitSnapshot> points,
    StockSnapshot ledger,
    String currency,
    DateTime now, {
    bool demo = false,
  }) : _byMonth = {for (final m in months) _monthKey(m.date): m},
       _daily = {},
       _invested = {} {
    final closed = ClosedProfitTimeline(ledger, currency);
    final current = _monthKey(now);
    for (final e in _validCloses(points, closed, now, demo).entries) {
      _daily[e.key] = closed.dailyValue(e.value, false);
    }
    void mark(List<OperationRecord> rows, int last) {
      int? first;
      for (final row in rows) {
        final t = row.executedAt ?? row.date;
        final k = _monthKey(demo ? t : t.toUtc());
        if (first == null || k < first) first = k;
      }
      // Without a purchase date we can only establish exposure this month.
      for (var k = first ?? last; k <= last && k <= current; k++) {
        _invested.add(k);
      }
    }

    for (final st in ledger.stocks) {
      if (st.shares > 0) {
        mark(ledger.operations[st.positionKey] ?? const [], current);
      }
    }
    for (final p in ledger.closed) {
      final t = p.sale.executedAt ?? p.sale.date;
      mark(p.operations, _monthKey(demo ? t : t.toUtc()));
    }
    // Daily-only legacy imports may have no surviving transaction ledger.
    if (_daily.isNotEmpty && _invested.isEmpty) {
      final observed = _daily.keys.map((k) => k ~/ 32);
      final first = observed.reduce((a, b) => a < b ? a : b);
      final last = observed.reduce((a, b) => a > b ? a : b);
      for (var k = first + 1; k <= last; k++) {
        _invested.add(k);
      }
    }
  }
  DateTime? through(DateTime month) => _byMonth[_monthKey(month)]?.through;
  double? amount(DateTime month, {int? day}) {
    final key = _monthKey(month);
    final full = _byMonth[key];
    if (day == null) {
      return full?.amount ?? (_invested.contains(key) ? double.nan : null);
    }
    double? close(int k, int day) {
      for (var d = day > 31 ? 31 : day; d >= 1; d--) {
        final value = _daily[k * 32 + d];
        if (value != null) return value;
      }
      return null;
    }

    final from = close(key - 1, 31), to = close(key, day);
    if (from != null && to != null) return to - from;
    return full != null || _invested.contains(key) ? double.nan : null;
  }

  /// Never substitute a full prior month for a missing comparison close.
  void apply(
    AnnualIncome stats, {
    void Function(DateTime, double)? add,
    int? selected,
    void Function()? incomplete,
  }) {
    final cutoff = stats.current ? through(stats.today)?.day : null;
    final years = {
      stats.year,
      stats.year - 1,
      ...stats.history.keys,
      for (final m in months) m.date.year,
    };
    for (final year in years) {
      if (year > stats.year) continue;
      for (var m = 1; m <= stats.months; m++) {
        final date = DateTime(year, m);
        final partial =
            stats.current && year < stats.year && m == stats.today.month;
        final value = amount(
          date,
          day: partial ? cutoff ?? stats.today.day : null,
        );
        if (value == null) continue;
        if (!value.isFinite) {
          stats.markStockMissing(date);
          if (year >= stats.year - 1 &&
              (selected == null || selected == m - 1)) {
            incomplete?.call();
          }
        } else {
          stats.addStock(date, value);
          add?.call(date, value);
        }
      }
    }
  }
}

Future<List<StockMonth>> readStockIncome(
  List<ProfitSnapshot> points,
  StockSnapshot ledger,
  String currency,
  DateTime now, {
  bool demo = false,
  bool recover = true,
}) async {
  final missing = <ProfitSnapshot>{};
  final base = monthlyStockIncome(
    points,
    ledger,
    currency,
    now,
    demo: demo,
    missing: missing,
  );
  if (!recover || demo || missing.isEmpty) return base;
  try {
    final rebuilt = await StockCloseBackfill.cachedBreakdowns(
      ledger,
      missing.toList(),
      currency,
    );
    if (rebuilt.isNotEmpty) {
      return monthlyStockIncome(
        points,
        ledger,
        currency,
        now,
        recovered: rebuilt,
      );
    }
  } on Exception {
    // Offline price cache is optional. The original totals remain authoritative.
  }
  return base;
}

/// The daily chart loader already converted each close with its own FX rates.
/// Group by valuation day (UTC), even when it is already tomorrow in Asia.
List<StockMonth> monthlyStockIncome(
  Iterable<ProfitSnapshot> points,
  StockSnapshot ledger,
  String currency,
  DateTime now, {
  bool demo = false,
  Set<ProfitSnapshot>? missing,
  Map<DateTime, Map<String, double>> recovered = const {},
}) {
  final sales =
      <
        ({StockModel stock, DateTime time, DateTime recognized, double value})
      >[];
  final closed = ClosedProfitTimeline(
    ledger,
    currency,
    onSale: (stock, time, value) => sales.add((
      stock: stock,
      time: time,
      recognized: ExchangeSession.recognizedAt(stock, time),
      value: value,
    )),
  );
  final ends = <int, ProfitSnapshot>{};
  final daily = _validCloses(points, closed, now, demo);
  for (final entry in daily.entries) {
    final month = entry.key ~/ 32;
    final previous = ends[month];
    if (previous == null || entry.value.time.isAfter(previous.time)) {
      ends[month] = entry.value;
    }
  }
  if (ends.length < 2) return const [];
  final byCycle = {
    for (final s in ledger.stocks)
      profitCycleKey(s, ledger.operations[s.positionKey] ?? const []): s,
    for (final p in ledger.closed)
      profitCycleKey(p.stock, p.operations): p.stock,
  };
  List<StockAccountResult>? split(
    ProfitSnapshot before,
    ProfitSnapshot after,
    double expected,
  ) {
    final rows = <StockAccountResult>[];
    var complete = true;
    for (final point in [before, after]) {
      final parts = point.cycleProfits ?? recovered[point.time.toUtc()];
      if (parts == null) {
        missing?.add(point);
        complete = false;
        continue;
      }
      var sum = 0.0;
      for (final entry in parts.entries) {
        final stock = byCycle[entry.key];
        if (stock == null || !entry.value.isFinite) return null;
        sum += entry.value;
        rows.add((
          stock: stock,
          amount: identical(point, before) ? -entry.value : entry.value,
        ));
      }
      if ((sum - point.holdingProfit!).abs() > .00001) return null;
    }
    if (!complete) return null;
    for (final sale in sales) {
      if ((before.marketCloseCutoff ? sale.recognized : sale.time).isAfter(
            before.time,
          ) &&
          !(after.marketCloseCutoff ? sale.recognized : sale.time).isAfter(
            after.time,
          )) {
        rows.add((stock: sale.stock, amount: sale.value));
      }
    }
    final sum = rows.fold<double>(0, (v, e) => v + e.amount);
    return sum.isFinite && (sum - expected).abs() < .00001 ? rows : null;
  }

  // Only actual executions count. Use the same two cutoffs as P&L, even
  // when a post-close trade belongs to the following month's valuation.
  final trades = <int, Map<(String, String?), int>>{};
  final seen = <(String, String)>{};
  void indexTrades(StockModel stock, List<OperationRecord> records) {
    for (final r in records) {
      if (r.isAdjustment ||
          r.corporateAction != null ||
          r.action == TradeAction.adjust ||
          (r.type != StockConfig.opBuyType &&
              r.type != StockConfig.opSellType) ||
          !seen.add((stock.positionKey, r.id))) {
        continue;
      }
      final time = r.executedAt ?? r.date;
      final recognized = ExchangeSession.recognizedAt(stock, time);
      final start = _monthKey(demo ? time : time.toUtc());
      final last = _monthKey(demo ? recognized : recognized.toUtc()) + 1;
      for (var k = start; k <= last; k++) {
        final from = ends[k - 1], to = ends[k];
        if (from == null || to == null) continue;
        bool included(ProfitSnapshot p) =>
            !(p.marketCloseCutoff ? recognized : time).isAfter(p.time);
        if (!included(from) && included(to)) {
          (trades[k] ??= {}).update(
            (stock.securityKey, stock.institutionId),
            (v) => v + 1,
            ifAbsent: () => 1,
          );
          break;
        }
      }
    }
  }

  for (final s in ledger.stocks) {
    indexTrades(s, ledger.operations[s.positionKey] ?? const []);
  }
  for (final p in ledger.closed) {
    indexTrades(p.stock, p.operations);
  }
  final breakdowns = <(DateTime, DateTime), List<StockAccountResult>?>{};
  List<StockAccountResult>? breakdown(ProfitSnapshot from, ProfitSnapshot to) {
    return breakdowns.putIfAbsent(
      (from.time, to.time),
      () => split(
        from,
        to,
        closed.dailyValue(to, false) - closed.dailyValue(from, false),
      ),
    );
  }

  final result = <StockMonth>[];
  for (final key in ends.keys.toList()..sort()) {
    final before = ends[key - 1], after = ends[key]!;
    if (before == null) continue;
    final delta =
        closed.dailyValue(after, false) - closed.dailyValue(before, false);
    if (!delta.isFinite) continue;
    final through = demo ? after.time : after.time.toUtc();
    final priorStart = ends[key - 13];
    var priorEnd = ends[key - 12];
    if (key == _monthKey(now)) {
      priorEnd = null;
      for (var d = through.day; d >= 1 && priorEnd == null; d--) {
        priorEnd = daily[(key - 12) * 32 + d];
      }
    }
    result.add((
      date: DateTime(key ~/ 12, key % 12 + 1),
      through: through,
      amount: delta,
      accounts: breakdown(before, after),
      priorAccounts: priorStart == null || priorEnd == null
          ? null
          : breakdown(priorStart, priorEnd),
      trades: trades[key] ?? const <(String, String?), int>{},
    ));
  }
  return result;
}
