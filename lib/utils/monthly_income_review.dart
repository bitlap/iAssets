import 'annual_income.dart';
import 'currency_util.dart';

/// Cash receipts follow elapsed calendar days. Stock returns are one entry
/// per valid month, with the latest actual close shown for the open month.
class MonthlyIncomeReview {
  MonthlyIncomeReview({
    required this.year,
    required this.month,
    required this.today,
    required this.currency,
    this.complete = true,
    this.stockOnly = false,
    this.stockThrough,
  }) : assert(month >= 1 && month <= 12);

  final int year, month;
  final DateTime today;
  final DateTime? stockThrough;
  final String currency;
  final bool complete, stockOnly;
  final _totals = List.generate(
    3,
    (_) => (amount: 0.0, missing: 0, counted: 0),
  );
  final _groups = <Object, ({String name, List<double> amounts})>{};

  bool get current => year == today.year && month == today.month;
  bool get future =>
      DateTime(year, month).isAfter(DateTime(today.year, today.month));
  ConvertedTotal get total => _totals[0];
  ConvertedTotal get previous => _totals[1];
  ConvertedTotal get lastYear => _totals[2];
  double? _percent(ConvertedTotal baseline) =>
      !complete ||
          future ||
          total.missing > 0 ||
          total.counted == 0 ||
          baseline.missing > 0 ||
          baseline.amount <= 0
      ? null
      : (total.amount / baseline.amount - 1) * 100;
  double? get monthChange => _percent(previous);
  double? get yearChange => _percent(lastYear);

  void missingStock(DateTime date) {
    final offset = (year - date.year) * 12 + month - date.month;
    final i = switch (offset) {
      0 => 0,
      1 => 1,
      12 => 2,
      _ => -1,
    };
    if (i >= 0) {
      final old = _totals[i];
      _totals[i] = (
        amount: old.amount,
        missing: old.missing + 1,
        counted: old.counted,
      );
    }
  }

  void add(
    DateTime date,
    double amount,
    String source, {
    required Object group,
    required String name,
  }) {
    if (future ||
        DateTime(
          date.year,
          date.month,
          date.day,
        ).isAfter(DateTime(today.year, today.month, today.day))) {
      return;
    }
    final periods = [
      DateTime(year, month),
      DateTime(year, month - 1),
      DateTime(year - 1, month),
    ];
    for (var i = 0; i < periods.length; i++) {
      final period = periods[i];
      if (date.year != period.year || date.month != period.month) continue;
      final endDay = DateTime(period.year, period.month + 1, 0).day;
      final cutoff = current && today.day < endDay ? today.day : endDay;
      if (date.day > cutoff) continue;
      final converted = CurrencyUtil.tryConvertCurrency(
        amount,
        source,
        currency,
      );
      final value = converted != null && converted.isFinite ? converted : null;
      final old = _totals[i];
      _totals[i] = (
        amount: old.amount + (value ?? 0),
        missing: old.missing + (value == null ? 1 : 0),
        counted: old.counted + (value == null ? 0 : 1),
      );
      if (i < 2 && value != null) {
        final item = _groups.putIfAbsent(
          group,
          () => (name: name, amounts: [0, 0]),
        );
        item.amounts[i] += value;
      }
    }
  }

  ({String name, double amount})? get driver {
    if (monthChange == null) return null;
    final changes = _groups.values.toList()
      ..sort(
        (a, b) => (b.amounts[0] - b.amounts[1]).abs().compareTo(
          (a.amounts[0] - a.amounts[1]).abs(),
        ),
      );
    if (changes.isEmpty) return null;
    final first = changes.first;
    final delta = first.amounts[0] - first.amounts[1];
    return delta.abs() < .005 ? null : (name: first.name, amount: delta);
  }
}
