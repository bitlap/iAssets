import '../../utils/deposit_income.dart';
import 'deposit_income_sheet.dart';

import 'package:material_ui/material_ui.dart';

import '../../models/asset_account.dart';
import '../../utils/currency_util.dart';
import '../common/app_ui.dart';
import '../common/portfolio_summary_content.dart';
import '../../l10n/l10n.dart';
import 'asset_style.dart';

// 顶部资产汇总卡片

class AssetHeader extends StatelessWidget {
  final List<TimeDeposit> deposits;
  final double totalAssets;
  final bool usesExchangeRates;
  final String currency;
  const AssetHeader({
    super.key,
    this.deposits = const [],
    required this.totalAssets,
    this.usesExchangeRates = false,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final income = DepositIncomeSummary(deposits, currency, DateTime.now());
    return SummaryCardFrame(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      // 定期收益行自身已有上下留白和完整的触控高度。
      bottomPadding: income.deposits.isEmpty ? SummaryCardFrame.bottomInset : 0,
      gradient: AssetStyle.summaryGradient,
      borderColor: AssetStyle.summaryBorder,
      child: PortfolioSummaryContent(
        currency: currency,
        titleLabel: PortfolioSummaryContent.allAccountsTitle,
        usesExchangeRates: usesExchangeRates,
        amount: totalAssets.isFinite
            ? CurrencyUtil.formatMoney(totalAssets, currency, compact: true)
            : L10n.t('exchangeRateCannotValue'),
        fitAmount: totalAssets.isFinite,
        incomplete: !totalAssets.isFinite,
        footer: income.deposits.isEmpty
            ? null
            : DepositIncomeRow(summary: income),
      ),
    );
  }
}
