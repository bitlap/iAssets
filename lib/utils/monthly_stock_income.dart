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
});
typedef StockAccountResult = ({StockModel stock, double amount});

class StockIncomeGroup {
  StockIncomeGroup(this.stock);
  final StockModel stock;
  final accounts = <String?, double>{};
  double get total => accounts.values.fold(0.0, (sum, v) => sum + v);
}

/// Aggregate only the selected adjacent month pairs, never bridge a gap.
List<StockIncomeGroup> stockIncomeGroups(Iterable<StockMonth> months) {
  final groups = <String, StockIncomeGroup>{};
  for (final month in months) {
    for (final item in month.accounts ?? const <StockAccountResult>[]) {
      final stock = item.stock;
      final group = groups.putIfAbsent(
        stock.securityKey,
        () => StockIncomeGroup(stock),
      );
      group.accounts.update(
        stock.institutionId,
        (v) => v + item.amount,
        ifAbsent: () => item.amount,
      );
    }
  }
  return groups.values.toList()..sort((a, b) {
    final order = b.total.compareTo(a.total);
    return order != 0
        ? order
        : a.stock.securityKey.compareTo(b.stock.securityKey);
  });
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
  static int _key(DateTime d) => d.year * 12 + d.month - 1;
  StockPeriods(
    this.months,
    List<ProfitSnapshot> points,
    StockSnapshot ledger,
    String currency,
    DateTime now, {
    bool demo = false,
  }) : _byMonth = {for (final m in months) _key(m.date): m},
       _daily = {},
       _invested = {} {
    final closed = ClosedProfitTimeline(ledger, currency);
    final current = _key(now);
    for (final p in points) {
      if (p.verifiedIntraday ||
          p.time.isAfter(now) ||
          (!demo && !p.closeBackfilled)) {
        continue;
      }
      final d = demo ? p.time : p.time.toUtc();
      if (d.weekday > 5) continue;
      final key = _key(d) * 32 + d.day;
      _daily[key] = _daily.containsKey(key) || p.holdingProfit == null
          ? double.nan
          : closed.dailyValue(p, false);
    }
    void mark(List<OperationRecord> rows, int last) {
      int? first;
      for (final row in rows) {
        final t = row.executedAt ?? row.date;
        final k = _key(demo ? t : t.toUtc());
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
      mark(p.operations, _key(demo ? t : t.toUtc()));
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
  DateTime? through(DateTime month) => _byMonth[_key(month)]?.through;
  double? amount(DateTime month, {int? day}) {
    final key = _key(month);
    final full = _byMonth[key];
    if (day == null) {
      return full?.amount ?? (_invested.contains(key) ? double.nan : null);
    }
    double? close(int k, int day) {
      final end = DateTime.utc(k ~/ 12, k % 12 + 2, 0);
      var d = DateTime.utc(end.year, end.month, day > end.day ? end.day : day);
      while (d.weekday > 5) {
        d = d.subtract(const Duration(days: 1));
      }
      if (_key(d) != k) return null;
      return _daily[k * 32 + d.day];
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
  final ends = <int, ProfitSnapshot>{};
  final duplicates = <int>{};
  final current = now.year * 12 + now.month - 1;
  for (final p in points) {
    if (p.verifiedIntraday ||
        p.time.isAfter(now) ||
        (!demo && !p.closeBackfilled)) {
      continue;
    }
    final at = demo ? p.time : p.time.toUtc();
    final key = at.year * 12 + at.month - 1;
    if (key > current || at.weekday > DateTime.friday) continue;
    if (key != current) {
      var end = DateTime.utc(at.year, at.month + 1, 0);
      while (end.weekday > DateTime.friday) {
        end = end.subtract(const Duration(days: 1));
      }
      if (at.day != end.day) continue;
    }
    final previous = ends[key];
    if (previous != null) {
      final last = demo ? previous.time : previous.time.toUtc();
      if (last.day == at.day) duplicates.add(key);
      if (last.day >= at.day) continue;
      duplicates.remove(key);
    }
    ends[key] = p;
  }
  if (ends.length < 2) return const [];
  final byCycle = {
    for (final s in ledger.stocks)
      profitCycleKey(s, ledger.operations[s.positionKey] ?? const []): s,
    for (final p in ledger.closed)
      profitCycleKey(p.stock, p.operations): p.stock,
  };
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

  final values = {
    for (final e in ends.entries)
      if (!duplicates.contains(e.key) && e.value.holdingProfit != null)
        e.key: closed.dailyValue(e.value, false),
  };
  final result = <StockMonth>[];
  for (final key in values.keys.toList()..sort()) {
    final delta = values[key]! - (values[key - 1] ?? double.nan);
    if (!delta.isFinite) continue;
    final time = ends[key]!.time;
    result.add((
      date: DateTime(key ~/ 12, key % 12 + 1),
      through: demo ? time : time.toUtc(),
      amount: delta,
      accounts: split(ends[key - 1]!, ends[key]!, delta),
    ));
  }
  return result;
}
