import '../../utils/date_time_util.dart';
import '../../l10n/l10n.dart';
import '../common/app_borders.dart';
import 'package:flutter/material.dart';
import '../../models/calculator_models.dart';
import '../common/app_colors.dart';
import '../../config/app_config.dart';
import '../../utils/currency_util.dart';
import '../common/app_ui.dart';
import '../stock/market_badges.dart';
import 'dividend_record_list.dart';
import '../common/sensitive_text.dart';

/// 每只股票的股息聚合区块
class DividendStockSection extends StatelessWidget {
  final GlobalDividendStockItem item;
  final bool isExpanded;
  final VoidCallback onTap;

  const DividendStockSection({
    super.key,
    required this.item,
    required this.isExpanded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      // 首项前的组件间距由页面提供，卡片只在后方留下列表间距。
      padding: const EdgeInsets.fromLTRB(16, 0, 16, AppLayout.listItemGap),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppLayout.cardRadius),
            border: Border.all(
              color: AppColors.border,
              width: AppBorders.width,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),
              if (item.currentShares > 0) _buildYieldTiles(),
              _buildDetailRow(),
              const SizedBox(height: 8),
              const DashedDivider(),
              const SizedBox(height: 8),
              _buildFooter(),
              if (isExpanded)
                DividendRecordList(
                  records: item.records,
                  currency: item.currency,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.companyName,
                  style: TextStyles.subtitle.copyWith(height: 1.2),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  '${item.symbol} · ${item.currentShares > 0 ? "" : "${L10n.t('closedScope')} · "}${item.recordCount} ${L10n.counted('dividendRecordCount', item.recordCount)}',
                  style: TextStyles.bodySmall,
                ),
              ],
            ),
          ),
          MarketAndCurrencyBadges(
            market: item.marketType,
            currency: item.currency,
            fontSize: 11,
          ),
        ],
      ),
    );
  }

  Widget _buildYieldTiles() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Expanded(
            child: YieldTile(
              label: StockConfig.dividendCostYield,
              value: '${CurrencyUtil.formatDecimal(item.costDividendYield)}%',
              valueColor: AppColors.success,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: YieldTile(
              label: StockConfig.dividendMarketYield,
              value: '${CurrencyUtil.formatDecimal(item.marketDividendYield)}%',
              valueColor: AppColors.danger,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        children: [
          Expanded(
            child: _buildDetailCell(
              StockConfig.dividendTotalAfterTax,
              CurrencyUtil.formatMoney(
                item.totalAfterTaxDividends,
                item.currency,
                compact: true,
              ),
            ),
          ),
          if (item.currentShares > 0)
            Expanded(
              child: _buildDetailCell(
                StockConfig.dividendCurrentCost,
                CurrencyUtil.formatMoney(
                  item.currentCost,
                  item.currency,
                  compact: true,
                ),
              ),
            ),
          if (item.currentShares > 0)
            Expanded(
              child: _buildDetailCell(
                StockConfig.dividendCurrentValue,
                CurrencyUtil.formatMoney(
                  item.currentMarketValue,
                  item.currency,
                  compact: true,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDetailCell(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyles.label),
        const SizedBox(height: 2),
        SensitiveText(
          value,
          style: TextStyles.valueSmallMono,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _buildFooter() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${StockConfig.dividendLatestDate} ${item.latestDividendDate != null ? AppDateTime.date(item.latestDividendDate!) : '-'}',
              style: TextStyles.caption,
            ),
          ),
          Text(
            isExpanded
                ? StockConfig.dividendCollapseAll
                : StockConfig.dividendExpandAll,
            style: TextStyles.accentLink,
          ),
        ],
      ),
    );
  }
}
