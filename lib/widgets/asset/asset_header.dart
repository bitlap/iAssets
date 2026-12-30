import 'wallet_row.dart';
import '../../models/stock_model.dart';
import '../../utils/currency_exposure.dart';
import 'currency_distribution.dart';
import '../../utils/deposit_income.dart';
import 'deposit_income_sheet.dart';
import '../common/summary_metric.dart';

import 'package:material_ui/material_ui.dart';

import '../../models/asset_account.dart';
import '../../models/asset_category.dart';
import '../../utils/currency_util.dart';
import '../../config/app_config.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/action_sheet.dart';
import '../common/detail_panel.dart';
import '../common/portfolio_summary_content.dart';
import '../common/sensitive_text.dart';
import '../../l10n/l10n.dart';
import 'asset_style.dart';
import 'asset_category_sheet.dart';

// 顶部资产汇总卡片

class AssetHeader extends StatelessWidget {
  final bool wallet;
  final List<TimeDeposit> deposits;
  final List<StockModel> stocks;
  final List<AssetBase> assets;
  final ValueChanged<int>? onViewTab;
  final ValueChanged<AssetBase>? onViewAsset;
  final double totalAssets;
  final bool usesExchangeRates;
  final double stockTotalValue;
  final double cryptoTotalValue;
  final bool cryptoIncomplete;
  final DateTime? cryptoUpdatedAt;
  final String currency;
  final Map<AssetType, double> totalsByType;
  final List<AssetCategory> categories;
  final Map<String, double> totalsByCategory;

  const AssetHeader({
    super.key,
    this.wallet = false,
    this.deposits = const [],
    this.assets = const [],
    this.stocks = const [],
    this.onViewTab,
    this.onViewAsset,
    required this.totalAssets,
    this.usesExchangeRates = false,
    required this.stockTotalValue,
    this.cryptoTotalValue = 0,
    this.cryptoIncomplete = false,
    this.cryptoUpdatedAt,
    required this.currency,
    required this.totalsByType,
    this.categories = const [],
    this.totalsByCategory = const {},
  });

  @override
  Widget build(BuildContext context) {
    final income = DepositIncomeSummary(deposits, currency, DateTime.now());
    return SummaryCardFrame(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      // 定期收益行自身已有上下留白和完整的触控高度。
      bottomPadding: income.deposits.isEmpty ? 10 : 0,
      gradient: AssetStyle.summaryGradient,
      borderColor: AssetStyle.summaryBorder,
      child: PortfolioSummaryContent(
        titleLabel: wallet ? PortfolioSummaryContent.allAccountsTitle : null,
        usesExchangeRates: usesExchangeRates,
        actionLabel: StockConfig.assetPositionRatioLabel,
        onHelp: () => _showDistribution(context),
        amount: totalAssets.isFinite
            ? CurrencyUtil.formatMoney(totalAssets, currency, compact: true)
            : L10n.t('exchangeRateCannotValue'),
        fitAmount: totalAssets.isFinite,
        incomplete: !totalAssets.isFinite || cryptoIncomplete,
        footer: income.deposits.isEmpty
            ? null
            : DepositIncomeRow(summary: income),
        metrics: wallet
            ? null
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _summaryChip(
                    Icons.show_chart,
                    StockConfig.tabStock,
                    CurrencyUtil.formatCompact(stockTotalValue),
                    iconColor: AppColors.accent,
                  ),
                  const SizedBox(width: 8),
                  _summaryChip(
                    Icons.currency_bitcoin,
                    L10n.t('cryptoTitle'),
                    cryptoIncomplete && cryptoUpdatedAt == null
                        ? '—'
                        : CurrencyUtil.formatCompact(cryptoTotalValue),
                    iconColor: AssetStyle.crypto,
                  ),
                  const SizedBox(width: 8),
                  _summaryChip(
                    Icons.account_balance,
                    AssetConfig.depositWealthLabel,
                    CurrencyUtil.formatCompact(
                      totalAssets - stockTotalValue - cryptoTotalValue,
                    ),
                    iconColor: AssetStyle.deposit,
                  ),
                ],
              ),
      ),
    );
  }

  void _showDistribution(BuildContext context) {
    final entries = <(IconData, Color, String, double)>[
      if (!wallet) ...[
        (
          Icons.currency_bitcoin,
          AssetStyle.crypto,
          L10n.t('cryptoTitle'),
          cryptoTotalValue,
        ),
        (
          Icons.show_chart,
          AppColors.accent,
          StockConfig.tabStock,
          stockTotalValue,
        ),
      ],
    ];
    if (categories.isNotEmpty) {
      entries.addAll([
        for (final category in categories)
          if ((totalsByCategory[category.id] ?? 0) > 0)
            (
              assetCategoryIcon(category),
              assetCategoryColor(category),
              AssetConfig.labelForCategory(category),
              totalsByCategory[category.id]!,
            ),
      ]);
    } else {
      entries.addAll([
        for (final type in AssetType.values)
          if ((totalsByType[type] ?? 0) > 0)
            switch (type) {
              AssetType.cash => (
                Icons.payments,
                AssetStyle.cash,
                AssetConfig.cash,
                totalsByType[type]!,
              ),
              AssetType.timeDeposit => (
                Icons.savings,
                AssetStyle.deposit,
                AssetConfig.timeDeposit,
                totalsByType[type]!,
              ),
              AssetType.wealthProduct => (
                Icons.monetization_on,
                AssetStyle.wealth,
                AssetConfig.wealthProduct,
                totalsByType[type]!,
              ),
              AssetType.current => (
                Icons.account_balance,
                AssetStyle.current,
                AssetConfig.current,
                totalsByType[type]!,
              ),
              AssetType.providentFund => (
                Icons.home_work,
                AssetStyle.provident,
                AssetConfig.providentFund,
                totalsByType[type]!,
              ),
            },
      ]);
    }
    entries.sort((a, b) => b.$4.compareTo(a.$4));

    final groups = CurrencyExposure.group(
      assets,
      stocks,
      currency,
      cryptoTotalValue,
    );
    final labels = {
      for (final c in categories) c.id: AssetConfig.labelForCategory(c),
    };
    showAppBottomSheet<void>(
      context: context,
      builder: (_) => CurrencyDistribution(
        wallet: wallet,
        groups: groups,
        total: totalAssets,
        base: currency,
        incomplete: cryptoIncomplete,
        onViewTab: onViewTab,
        onViewAsset: onViewAsset,
        category: (a) =>
            labels[a.categoryKey] ?? AssetConfig.labelForType(a.type),
        types: wallet && entries.isNotEmpty
            ? Column(
                children: [
                  for (final (icon, color, label, value) in entries)
                    WalletRow(
                      title: label,
                      icon: icon,
                      color: color,
                      amount: CurrencyUtil.formatMoney(value, currency),
                      trailing: CurrencyUtil.formatRatio(value, totalAssets),
                      sensitiveTrailing: true,
                    ),
                ],
              )
            : DetailPanel(
                children: [
                  if (!wallet) ...[
                    DetailNote(StockConfig.assetOverallAssetsHelp),
                    const AppDivider(height: 1),
                  ] else if (entries.isEmpty)
                    DetailNote(AssetConfig.emptyTitle),
                  for (final (icon, color, label, value) in entries)
                    Row(
                      children: [
                        Icon(icon, size: 18, color: color),
                        const SizedBox(width: AppLayout.sectionGap),
                        Expanded(
                          child: DetailRow(
                            label,
                            CurrencyUtil.formatRatio(value, totalAssets),
                            sensitive: true,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
      ),
    );
  }
}

Widget _summaryChip(
  IconData icon,
  String label,
  String value, {
  Color? iconColor,
}) {
  iconColor ??= AppColors.textSecondary;
  return Expanded(
    child: SummaryMetric(
      icon: icon,
      iconColor: iconColor,
      label: label,
      value: SensitiveText(value, style: TextStyles.valueMedium),
    ),
  );
}
