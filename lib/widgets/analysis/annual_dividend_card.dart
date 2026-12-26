import 'annual_contribution_card.dart';

import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../../utils/annual_dividend_contribution.dart';
import '../../utils/annual_income.dart';
import '../../utils/currency_util.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../dividend/dividend_receipt_card.dart';

/// 年度展示贡献和账户汇总；逐笔到账留在股息记录，避免重复两份流水。
class AnnualDividendCard extends StatelessWidget {
  const AnnualDividendCard({
    super.key,
    required this.contribution,
    required this.currency,
    required this.onViewRecords,
  });
  final AnnualDividendContribution contribution;
  final String currency;
  final VoidCallback onViewRecords;

  StockModel get stock => contribution.stock;
  int get recordCount => contribution.recordCount;

  String total(ConvertedTotal value) => value.missing > 0 && value.counted == 0
      ? '—'
      : CurrencyUtil.formatMoney(value.amount, currency);
  String count(int n) {
    final label = L10n.t('incomeEntryCount');
    return label == '{n}'
        ? '$n ${L10n.counted('dividendRecordCount', n)}'
        : label.replaceAll('{n}', NumberFormat('0', L10n.intlLocale).format(n));
  }

  @override
  Widget build(BuildContext context) {
    final item = contribution;
    final accounts = dividendReceiptAccounts(
      item.entries,
      (rows) => total(
        convertedTotal(
          rows.map((r) => (r.afterTaxAmount, r.currency)),
          currency,
        ),
      ),
    );
    return AnnualContributionCard(
      stock: stock,
      toggleKey: ValueKey('annual-contribution-toggle-${item.key}'),
      amount: total(item.total),
      color: AppColors.warningText,
      change: item.changePercent,
      share: item.share,
      shareLabel: L10n.t('incomeShare'),
      count: count(item.recordCount),
      previous: item.previous.counted == 0 ? '—' : total(item.previous),
      accounts: [
        for (final a in accounts)
          (
            id: a.institutionId,
            amount: a.total,
            count: count(a.entries.length),
          ),
      ],
      months: item.months,
      action: TextButton(
        key: const ValueKey('annual-view-dividend-records'),
        onPressed: onViewRecords,
        style: TextButton.styleFrom(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 0),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: TextStyles.body13Bold,
        ),
        child: Text(L10n.t('dividendOverviewTitle')),
      ),
    );
  }
}
