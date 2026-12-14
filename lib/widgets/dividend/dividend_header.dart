import 'package:flutter/material.dart';
import '../common/app_colors.dart';
import '../../config/app_config.dart';
import '../../utils/currency_util.dart';
import '../../models/calculator_models.dart';
import '../common/app_ui.dart';

/// 全局股息页汇总指标卡片
class DividendHeader extends StatelessWidget {
  final GlobalDividendOverview overview;
  final String currency;

  const DividendHeader({
    super.key,
    required this.overview,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: StatMetricCard(
                  label: StockConfig.dividendTotalAfterTax,
                  value: CurrencyUtil.formatMoney(
                    overview.totalAfterTaxDividends,
                    currency,
                    compact: true,
                  ),
                  valueColor: AppColors.warning,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: StatMetricCard(
                  label: StockConfig.dividendTrailing12m,
                  value: CurrencyUtil.formatMoney(
                    overview.trailingAfterTaxDividends,
                    currency,
                    compact: true,
                  ),
                  valueColor: AppColors.accent,
                ),
              ),
            ],
          ),
          if (overview.items.isEmpty ||
              overview.items.any((item) => item.currentShares > 0)) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: StatMetricCard(
                    label: StockConfig.dividendCostYield,
                    value:
                        '${CurrencyUtil.formatDecimal(overview.costDividendYield)}%',
                    valueColor: AppColors.success,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StatMetricCard(
                    label: StockConfig.dividendMarketYield,
                    value:
                        '${CurrencyUtil.formatDecimal(overview.marketDividendYield)}%',
                    valueColor: AppColors.danger,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
