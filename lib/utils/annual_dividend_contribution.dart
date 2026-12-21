import '../models/stock_model.dart';
import 'annual_income.dart';
import 'dividend_groups.dart';

typedef AnnualDividendEntry = (StockModel, DividendRecord);

/// 年度卡片的金额、占比和同比共用显示币种及同期边界；不修改原始到账。
class AnnualDividendContribution {
  final DividendSecurity key;
  final List<AnnualDividendEntry> entries;
  final ConvertedTotal total;
  final ConvertedTotal previous;
  final double? share;
  AnnualDividendContribution._(
    this.key,
    this.entries,
    this.total,
    this.previous,
    this.share,
  );

  StockModel get stock => entries.first.$1.copyWith(institutionId: '');
  int get recordCount => entries.length;
  double? get changePercent =>
      previous.counted == 0 ||
          previous.missing > 0 ||
          total.missing > 0 ||
          previous.amount <= 0 ||
          !previous.amount.isFinite ||
          !total.amount.isFinite
      ? null
      : (total.amount / previous.amount - 1) * 100;

  List<int> get months =>
      (entries.map((e) => e.$2.date.month).toSet().toList()..sort());

  static List<AnnualDividendContribution> from({
    required List<AnnualDividendEntry> records,
    required AnnualIncome stats,
    required int? month,
    required ConvertedTotal denominator,
  }) {
    final current = <DividendSecurity, List<AnnualDividendEntry>>{};
    final prior = <DividendSecurity, List<AnnualDividendEntry>>{};
    for (final entry in records) {
      final date = entry.$2.date;
      if (!stats.inRange(date) || (month != null && date.month != month + 1)) {
        continue;
      }
      final target = date.year == stats.year
          ? current
          : date.year == stats.year - 1
          ? prior
          : null;
      if (target != null) {
        (target[DividendGroup.keyOf(entry.$1)] ??= []).add(entry);
      }
    }
    ConvertedTotal sum(List<AnnualDividendEntry> entries) => convertedTotal(
      entries.map((e) => (e.$2.afterTaxAmount, e.$2.currency)),
      stats.currency,
    );
    final result = <AnnualDividendContribution>[];
    for (final group in current.entries) {
      final total = sum(group.value);
      final share =
          denominator.missing == 0 &&
              total.missing == 0 &&
              denominator.amount > 0 &&
              denominator.amount.isFinite &&
              total.amount.isFinite
          ? total.amount / denominator.amount
          : null;
      result.add(
        AnnualDividendContribution._(
          group.key,
          group.value,
          total,
          sum(prior[group.key] ?? []),
          share,
        ),
      );
    }
    return result..sort((a, b) {
      final order = b.total.amount.compareTo(a.total.amount);
      return order != 0 ? order : a.key.toString().compareTo(b.key.toString());
    });
  }
}
