import '../models/asset_account.dart';
import '../models/stock_model.dart';
import 'annual_income.dart';
import 'currency_util.dart';

/// Read-only estimates. Never adjust a receipt, the automatic renewal setting
/// or the balance used for valuation.
enum MaturityPlan {
  withdraw,
  principal,
  compound;

  ({double available, double renewed}) estimate(
    double capital,
    double interest,
  ) => switch (this) {
    withdraw => (available: capital + interest, renewed: 0.0),
    principal => (available: interest, renewed: capital),
    compound => (available: 0.0, renewed: capital + interest),
  };
}

class DividendScenario {
  final double baseline;
  final double selected;
  final int percent;
  const DividendScenario(this.baseline, this.selected, this.percent);
  double get change => selected * percent / 100;
  double get result => baseline + change;
  double get monthly => change / 12;
  double? get changePercent => baseline > 0 ? change / baseline * 100 : null;
}

typedef _Receipt = ({double net, double shares});
typedef _Period = ({List<_Receipt> before, List<_Receipt> after});
typedef _Security = (String, String, String);
typedef IncomeDelta = ({
  StockModel stock,
  String name,
  String symbol,
  double before,
  double after,
  double quantity,
  double perShare,
  double unmatched,
});

typedef InterestDelta = ({TimeDeposit deposit, double before, double after});

/// Compare actual receipts at the same conversion rates, never projections.
/// A per-share attribution requires one unambiguous receipt in both years
/// for the same security, calendar month and original currency.
class IncomeComparison {
  final AnnualIncome stats;
  final int? month; // zero based, null for the full selected period
  IncomeComparison(this.stats, this.month);
  final _groups =
      <
        _Security,
        ({StockModel stock, String name, Map<(int, String), _Period> periods})
      >{};
  final _interestGroups = <String, InterestDelta>{};
  double before = 0, after = 0, previousInterest = 0, interest = 0;
  bool missing = false, hasPrevious = false, hasCurrent = false;

  bool get comparable => !missing && hasPrevious && hasCurrent;
  double get change => after - before;

  double? _include(DateTime date, double amount, String currency) {
    if (!stats.inRange(date) ||
        date.year < stats.year - 1 ||
        (month != null && date.month != month! + 1)) {
      return null;
    }
    final value = CurrencyUtil.tryConvertCurrency(
      amount,
      currency,
      stats.currency,
    );
    if (value == null || !value.isFinite) {
      missing = true;
      return null;
    }
    if (date.year == stats.year) {
      after += value;
      hasCurrent = true;
    } else {
      before += value;
      hasPrevious = true;
    }
    return value;
  }

  double stockChange = 0;
  bool hasStock = false;
  void addStock(DateTime date, double amount) {
    final value = _include(date, amount, stats.currency);
    if (value == null) return;
    hasStock = true;
    stockChange += date.year == stats.year ? value : -value;
  }

  void addInterest(
    DateTime date,
    double amount,
    String currency, {
    TimeDeposit? deposit,
  }) {
    final value = _include(date, amount, currency);
    if (value == null) return;
    if (deposit != null) {
      // The asset ID survives rollovers; equal names never merge different deposits.
      final old = _interestGroups[deposit.id];
      final current = date.year == stats.year;
      _interestGroups[deposit.id] = (
        deposit: current || old == null ? deposit : old.deposit,
        before: (old?.before ?? 0) + (current ? 0 : value),
        after: (old?.after ?? 0) + (current ? value : 0),
      );
    }
    if (date.year == stats.year) {
      interest += value;
    } else {
      previousInterest += value;
    }
  }

  List<InterestDelta> get interestChanges => _interestGroups.values.toList()
    ..sort(
      (a, b) =>
          (b.after - b.before).abs().compareTo((a.after - a.before).abs()),
    );

  void addDividend(StockModel stock, DividendRecord record) {
    final date = record.date;
    final value = _include(date, record.afterTaxAmount, record.currency);
    if (value == null) return;
    final group = _groups.putIfAbsent((
      stock.marketType,
      stock.symbol,
      stock.secid,
    ), () => (stock: stock, name: stock.companyName, periods: {}));
    final period = group.periods.putIfAbsent((
      date.month,
      record.currency,
    ), () => (before: [], after: []));
    (date.year == stats.year ? period.after : period.before).add((
      net: value,
      shares: record.shares,
    ));
  }

  List<IncomeDelta> get changes {
    final result = <IncomeDelta>[];
    for (final entry in _groups.entries) {
      var old = 0.0, current = 0.0, quantity = 0.0, rate = 0.0, other = 0.0;
      for (final p in entry.value.periods.values) {
        final last = p.before.fold(0.0, (v, r) => v + r.net);
        final now = p.after.fold(0.0, (v, r) => v + r.net);
        old += last;
        current += now;
        if (p.before.length == 1 && p.after.length == 1) {
          final q0 = p.before.single.shares, q1 = p.after.single.shares;
          if (q0 > 0 && q1 > 0 && q0.isFinite && q1.isFinite) {
            // Apply the quantity change first, at last year's net unit amount.
            final effect = (q1 - q0) * (last / q0);
            if (effect.isFinite) {
              quantity += effect;
              rate += now - last - effect;
              continue;
            }
          }
        }
        other += now - last;
      }
      result.add((
        stock: entry.value.stock,
        name: entry.value.name,
        symbol: entry.key.$2,
        before: old,
        after: current,
        quantity: quantity,
        perShare: rate,
        unmatched: other,
      ));
    }
    return result..sort(
      (a, b) =>
          (b.after - b.before).abs().compareTo((a.after - a.before).abs()),
    );
  }
}
