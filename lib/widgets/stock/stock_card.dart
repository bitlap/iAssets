import 'stock_card_identity.dart';
import 'company_action_carousel.dart';
import '../../models/corporate_action.dart';
import '../../l10n/l10n.dart';
import '../common/app_borders.dart';

import 'package:material_ui/material_ui.dart';

import '../common/app_tap_surface.dart';
import '../common/app_button_style.dart';
import '../../models/stock_model.dart';
import '../../config/app_config.dart';
import '../common/app_colors.dart';
import '../../utils/currency_util.dart';
import '../../utils/stock_calculator.dart';
import '../../utils/profit_util.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';
import 'stock_columns.dart';

/// 股票卡片组件（仅负责界面展示）
class StockCard extends StatelessWidget {
  final bool showAccount;
  final StockModel stock;
  final bool isExpanded;
  final VoidCallback onExpandTap;
  final VoidCallback onRecordTap;
  final VoidCallback onMoreTap;
  final List<OperationRecord> operationRecords;
  final List<CompanyActionItem> companyActions;
  final CorporateAction? corporateAction;
  final VoidCallback? onCorporateActionTap;

  const StockCard({
    this.showAccount = true,
    super.key,
    required this.stock,
    required this.isExpanded,
    required this.onExpandTap,
    required this.onRecordTap,
    required this.onMoreTap,
    this.operationRecords = const [],
    this.companyActions = const [],
    this.corporateAction,
    this.onCorporateActionTap,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: AppButtonStyle.duration(context, 200),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: AppLayout.listCardPadding,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isExpanded
              ? AppColors.accent.withValues(alpha: AppColors.isDark ? .38 : .25)
              : AppColors.border,
          width: AppBorders.width,
        ),
      ),
      child: Column(
        children: [
          Semantics(
            button: true,
            expanded: isExpanded,
            label: '${stock.companyName} ${stock.symbol}',
            child: GestureDetector(
              onTap: onExpandTap,
              behavior: HitTestBehavior.opaque,
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: StockCardBadges(
                          stock: stock,
                          showAccount: showAccount,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Semantics(
                          label: StockConfig.stockTotalValue,
                          child: SensitiveText(
                            CurrencyUtil.formatMoney(
                              stock.totalValue,
                              stock.currency,
                              compact: true,
                            ),
                            textAlign: TextAlign.end,
                            fitWidth: true,
                            style: TextStyles.valueSmall.copyWith(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      AnimatedRotation(
                        turns: isExpanded ? 0.5 : 0,
                        duration: AppButtonStyle.duration(context, 200),
                        child: Icon(
                          Icons.keyboard_arrow_down,
                          size: 20,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  if (stock.hasTradeConflict) ...[
                    const SizedBox(height: AppLayout.listItemGap),
                    Text(
                      L10n.t('syncTradeConflict'),
                      style: TextStyles.bodySmall.copyWith(
                        color: AppColors.accent,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppLayout.listItemGap),
                  StockColumns(
                    name: StockCardIdentity(stock: stock),
                    holdings: _buildSharesAndPrice(),
                    profit: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: _buildProfitLoss(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          CompanyActionCarousel(
            key: ValueKey(
              'company-actions/${stock.marketType}/${stock.positionKey}/${stock.secid}',
            ),
            items: companyActions.isNotEmpty
                ? companyActions
                : [
                    if (corporateAction != null && onCorporateActionTap != null)
                      CompanyActionItem.forSplit(
                        corporateAction!,
                        onCorporateActionTap!,
                      ),
                  ],
          ),
          if (isExpanded) ...[
            const SizedBox(height: AppLayout.listItemGap),
            const AppDivider(),
            StockDetails(
              operationRecords: operationRecords,
              onRecordTap: onRecordTap,
              onMoreTap: onMoreTap,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSharesAndPrice() {
    final changeColor = ProfitUtil.colorOf(stock.changePercent);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 4),
            child: SensitiveText(
              CurrencyUtil.formatStockShares(stock.shares),
              fitWidth: true,
              style: TextStyles.smallBold.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: AppLayout.listItemGap),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SensitiveText(
                  CurrencyUtil.formatPrice(stock.currentPrice),
                  style: TextStyles.smallBold.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 4),
                SensitiveText(
                  ProfitUtil.percent(stock.changePercent),
                  style: TextStyles.label.copyWith(
                    color: changeColor,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 14),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfitLoss() {
    final profitColor = ProfitUtil.colorOf(stock.profitLossAmount);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerEnd,
          child: SensitiveText(
            ProfitUtil.amount(stock.profitLossAmount),
            style: TextStyles.smallBold.copyWith(color: profitColor),
          ),
        ),
        const SizedBox(height: AppLayout.listItemGap),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerEnd,
          child: SensitiveText(
            ProfitUtil.percent(stock.profitLossPercent),
            style: TextStyles.smallBold.copyWith(color: profitColor),
          ),
        ),
      ],
    );
  }
}

class StockDetails extends StatelessWidget {
  final List<OperationRecord> operationRecords;
  final VoidCallback onRecordTap;
  final VoidCallback onMoreTap;
  const StockDetails({
    super.key,
    required this.operationRecords,
    required this.onRecordTap,
    required this.onMoreTap,
  });

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ..._buildExpandedDetails(),
      const AppDivider(),
      const SizedBox(height: AppLayout.listItemGap),
      Row(
        children: [
          Expanded(child: _buildRecordButton()),
          const SizedBox(width: 8),
          Expanded(child: _buildMoreButton()),
        ],
      ),
    ],
  );

  Widget _buildRecordButton() {
    return AppTapSurface(
      onTap: onRecordTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: AppColors.accent.withValues(
            alpha: AppColors.isDark ? .18 : .08,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.list_alt, size: 14, color: AppColors.accent),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                StockConfig.stockRecord,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyles.smallBold.copyWith(color: AppColors.accent),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMoreButton() {
    return AppTapSurface(
      onTap: onMoreTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: AppColors.surfaceElevated,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.more_horiz, size: 14, color: AppColors.textSecondary),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                StockConfig.stockMore,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyles.whiteBold12.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 优先展示成本，买入价格和交易活动作为补充信息。
  List<Widget> _buildExpandedDetails() {
    final stats = StockCalculator.calculateRecordStats(operationRecords);
    final totalCost = stats.netCost;
    return [
      const SizedBox(height: AppLayout.listItemGap),
      _buildDetailPanel(
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: _buildDetailMetric(
                label: StockConfig.stockDetailTotalCost,
                value: CurrencyUtil.formatCompact(totalCost),
                prominent: true,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: _buildDetailMetric(
                label: StockConfig.stockDetailAvgPrice,
                value: CurrencyUtil.formatPrice(stats.avgBuyPrice),
                prominent: true,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: AppLayout.listItemGap),
      _buildDetailPanel(
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: _buildDetailMetric(
                label: StockConfig.stockDetailMinPrice,
                value: CurrencyUtil.formatPrice(stats.minBuyPrice),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: _buildDetailMetric(
                label: StockConfig.stockDetailMaxPrice,
                value: CurrencyUtil.formatPrice(stats.maxBuyPrice),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: AppLayout.listItemGap),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              StockConfig.stockDetailTradingActivity,
              style: TextStyles.caption,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              alignment: WrapAlignment.end,
              children: [
                _buildTradeCount(StockConfig.opBuy, stats.buyCount),
                _buildTradeCount(StockConfig.opSell, stats.sellCount),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: AppLayout.listItemGap),
    ];
  }

  Widget _buildDetailPanel(Widget child) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: AppLayout.sectionGap,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(10),
      ),
      child: child,
    );
  }

  Widget _buildDetailMetric({
    required String label,
    required String value,
    bool prominent = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyles.caption),
        const SizedBox(height: AppLayout.listItemGap),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: SensitiveText(
            value,
            style: TextStyles.valueMedium.copyWith(
              fontSize: prominent ? 16 : 14,
              fontWeight: prominent ? FontWeight.w600 : FontWeight.w500,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTradeCount(String label, int count) {
    return Text.rich(
      TextSpan(
        text: '$label ',
        children: [
          TextSpan(
            text: '$count',
            style: TextStyles.caption.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          TextSpan(text: ' ${AppConfig.suffixCount}'),
        ],
      ),
      style: TextStyles.caption,
    );
  }
}
