import '../models/asset_account.dart';
import 'currency_util.dart';

/// 只读估算当前存期。日期按本地日历比较，按整日分摊时不受夏令时影响。
abstract final class DepositIncome {
  static DateTime _day(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);

  static bool active(TimeDeposit deposit, DateTime asOf) {
    final today = _day(asOf);
    return deposit.durationMonths > 0 &&
        deposit.principal > 0 &&
        deposit.annualRate >= 0 &&
        deposit.totalValue.isFinite &&
        !_day(deposit.startDate).isAfter(today) &&
        today.isBefore(_day(deposit.endDate));
  }

  static double monthly(TimeDeposit deposit) =>
      deposit.interest / deposit.durationMonths;

  /// 从起存日到指定日期（不含）的利息。每满一个存月计一份月均利息，
  /// 未满的部分按该存月已过天数分摊。边界始终以原起存日为锚点。
  static double accrued(TimeDeposit deposit, DateTime until) {
    final start = _day(deposit.startDate);
    final limit = _day(until);
    if (!limit.isAfter(start)) return 0;
    if (!limit.isBefore(_day(deposit.endDate))) return deposit.interest;
    var months = (limit.year - start.year) * 12 + limit.month - start.month;
    DateTime boundary(int offset) => _day(deposit.dateAfterMonths(offset));
    if (boundary(months).isAfter(limit)) months--;
    final from = boundary(months);
    final days = boundary(months + 1).difference(from).inDays;
    return monthly(deposit) * (months + limit.difference(from).inDays / days);
  }
}

/// 汇总只使用在存记录，转存前的存期和未来续存均不推演。
class DepositIncomeSummary {
  final List<TimeDeposit> deposits;
  final String currency;
  final DateTime asOf;

  DepositIncomeSummary(Iterable<TimeDeposit> source, this.currency, this.asOf)
    : deposits = source.where((d) => DepositIncome.active(d, asOf)).toList()
        ..sort((a, b) => a.endDate.compareTo(b.endDate));

  double _sum(double Function(TimeDeposit) value) => deposits.fold<double>(
    0,
    (total, d) =>
        total + CurrencyUtil.convertCurrency(value(d), d.currency, currency),
  );

  double get monthly => _sum(DepositIncome.monthly);
  double get principal => _sum((d) => d.principal);
  double get interest => _sum((d) => d.interest);
  double get accrued => _sum((d) => DepositIncome.accrued(d, asOf));
  double get maturity => _sum((d) => d.totalValue);

  List<int> get years {
    final years = {asOf.year};
    for (final d in deposits) {
      for (int y = d.startDate.year; y <= d.endDate.year; y++) {
        years.add(y);
      }
    }
    return years.toList()..sort((a, b) => b.compareTo(a));
  }

  List<double> byMonth(int year, {required bool atMaturity}) => List.generate(
    12,
    (index) {
      final month = index + 1;
      final from = DateTime.utc(year, month);
      final until = DateTime.utc(year, month + 1);
      return _sum((d) {
        if (atMaturity) {
          return d.endDate.year == year && d.endDate.month == month
              ? d.interest
              : 0;
        }
        return DepositIncome.accrued(d, until) - DepositIncome.accrued(d, from);
      });
    },
  );
}
