import 'analysis_amount.dart';

import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../utils/currency_util.dart';
import '../../utils/monthly_stock_income.dart';
import '../../utils/profit_util.dart';
import 'annual_contribution_card.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';

class StockIncomeDetails extends StatelessWidget {
  const StockIncomeDetails({
    super.key,
    required this.months,
    this.showSectionTitle = true,
    required this.currency,
  });
  final List<StockMonth> months;
  final bool showSectionTitle;

  static Widget cutoff(DateTime day) => Text(
    L10n.t('incomeThrough')
        .replaceAll('{date}', DateFormat.yMMMd(L10n.intlLocale).format(day)),
    textAlign: TextAlign.end,
    style: TextStyles.caption,
  );
  final String currency;

  @override
  Widget build(BuildContext context) {
    final missing = months.where((m) => m.accounts == null);
    final groups = stockIncomeGroups(months);
    // Offsetting gains and losses can make several shares exceed 100%.
    var scale = 1.0;
    for (final group in groups) {
      final magnitude = group.share?.abs() ?? 0;
      if (magnitude > scale) scale = magnitude;
    }
    final date = DateFormat.yMMMd(L10n.intlLocale);
    return Column(
      key: const ValueKey('annual-stock-months'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppLayout.listItemGap,
      children: [
        if (showSectionTitle)
          Padding(
            padding: const EdgeInsets.only(bottom: AppLayout.listItemGap),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(L10n.t('incomeStock'), style: TextStyles.body13Bold),
                cutoff(months.first.through),
              ],
            ),
          ),
        for (final group in groups)
          _SecurityResult(
            key: ValueKey(group.stock.securityKey),
            group: group,
            scale: scale,
            currency: currency,
          ),
        if (missing.isNotEmpty) ...[
          Text(L10n.t('stockBreakdownMissing'), style: TextStyles.caption),
          for (final month in missing)
            Row(
              children: [
                Expanded(
                  child: Text(
                    date.format(month.through),
                    style: TextStyles.body13Grey,
                  ),
                ),
                Flexible(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: _amount(month.amount, currency),
                  ),
                ),
              ],
            ),
        ],
      ],
    );
  }
}

Widget _amount(double value, String currency) => SensitiveText(
  CurrencyUtil.formatMoney(
    visibleAmount(value),
    currency,
    showPositiveSign: true,
  ),
  fitWidth: true,
  textAlign: TextAlign.end,
  style: TextStyles.subtitle.copyWith(
    color: ProfitUtil.colorOf(visibleAmount(value)),
  ),
);

class _SecurityResult extends StatelessWidget {
  const _SecurityResult({
    super.key,
    required this.group,
    required this.scale,
    required this.currency,
  });
  final StockIncomeGroup group;
  final double scale;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final format = NumberFormat('0', L10n.intlLocale);
    String count(int n) =>
        L10n.t('stockTradeCount').replaceAll('{n}', format.format(n));
    String money(double value) => CurrencyUtil.formatMoney(
      visibleAmount(value),
      currency,
      showPositiveSign: true,
    );
    return AnnualContributionCard(
      stock: group.stock,
      toggleKey: ValueKey('stock-income-toggle-${group.stock.securityKey}'),
      amount: money(group.total),
      color: ProfitUtil.colorOf(visibleAmount(group.total)),
      change: group.changePercent,
      share: group.share,
      shareScale: scale,
      shareLabel: L10n.t('stockProfitShare'),
      count: count(group.tradeCount),
      previous: group.previous == null ? '—' : money(group.previous!),
      accounts: [
        for (final entry in group.accounts.entries)
          (
            id: entry.key,
            amount: money(entry.value),
            count: count(group.trades[entry.key] ?? 0),
          ),
      ],
      months: group.months.toList()..sort(),
    );
  }
}
