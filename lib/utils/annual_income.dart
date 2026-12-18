import 'currency_util.dart';

typedef ConvertedTotal = ({double amount, int missing, int counted});
const _zero = (amount: 0.0, missing: 0, counted: 0);

extension on ConvertedTotal {
  ConvertedTotal add(double? value) => value == null
      ? (amount: amount, missing: missing + 1, counted: counted)
      : (amount: amount + value, missing: missing, counted: counted + 1);
}

ConvertedTotal convertedTotal(
  Iterable<(double?, String?)> values,
  String target,
) {
  var total = _zero;
  for (final (amount, currency) in values) {
    total = total.add(
      amount == null || currency == null
          ? null
          : CurrencyUtil.tryConvertCurrency(amount, currency, target),
    );
  }
  return total;
}

/// 只接收实际到账。同比按自然日截断，2 月 29 日在非闰年截至 2 月 28 日。
class AnnualIncome {
  final int year;
  final DateTime today;
  final String currency;
  final monthly = List.filled(12, _zero);
  final dividendsByMonth = List.filled(12, _zero);
  final interestByMonth = List.filled(12, _zero);
  final history = <int, ConvertedTotal>{};
  ConvertedTotal interest = _zero;
  ConvertedTotal dividends = _zero;

  AnnualIncome({
    required this.year,
    required this.today,
    required this.currency,
  });

  bool get current => year == today.year;
  int get months => current ? today.month : 12;
  ConvertedTotal get total => history[year] ?? _zero;
  ConvertedTotal get average => (
    amount: total.amount / months,
    missing: total.missing,
    counted: total.counted,
  );

  double? get changePercent {
    final previous = history[year - 1];
    if (previous == null ||
        previous.amount <= 0 ||
        previous.missing > 0 ||
        total.missing > 0 ||
        total.counted == 0) {
      return null;
    }
    return (total.amount / previous.amount - 1) * 100;
  }

  bool inRange(DateTime date) =>
      date.year <= year &&
      date.year <= today.year &&
      (!current ||
          date.month < today.month ||
          (date.month == today.month && date.day <= today.day));

  void add(
    DateTime date,
    double amount,
    String source, {
    required bool isInterest,
  }) {
    if (!inRange(date)) return;
    final value = CurrencyUtil.tryConvertCurrency(amount, source, currency);
    history[date.year] = (history[date.year] ?? _zero).add(value);
    if (date.year != year) return;
    final index = date.month - 1;
    monthly[index] = monthly[index].add(value);
    if (isInterest) {
      interest = interest.add(value);
      interestByMonth[index] = interestByMonth[index].add(value);
    } else {
      dividends = dividends.add(value);
      dividendsByMonth[index] = dividendsByMonth[index].add(value);
    }
  }
}
