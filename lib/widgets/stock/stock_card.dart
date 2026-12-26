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
  final VoidCallback onAdd;
  final VoidCallback onReduce;
  final VoidCallback onDividend;
  final ValueChanged<BuildContext> onRecordTap;
  final ValueChanged<BuildContext> onMoreTap;
  final List<CompanyActionItem> companyActions;
  final CorporateAction? corporateAction;
  final VoidCallback? onCorporateActionTap;

  const StockCard({
    this.showAccount = true,
    super.key,
    required this.stock,
    required this.isExpanded,
    required this.onExpandTap,
    required this.onAdd,
    required this.onReduce,
    required this.onDividend,
    required this.onRecordTap,
    required this.onMoreTap,
    this.companyActions = const [],
    this.corporateAction,
    this.onCorporateActionTap,
  });

  @override
  Widget build(BuildContext context) {
    final actions = companyActions.isNotEmpty
        ? companyActions
        : [
            if (corporateAction != null && onCorporateActionTap != null)
              CompanyActionItem.forSplit(
                corporateAction!,
                onCorporateActionTap!,
              ),
          ];
    final actionBottomGap = actions.length > 1
        ? CompanyActionCarousel.dotOuterGap
        : AppLayout.listItemGap;
    return AnimatedContainer(
      duration: AppButtonStyle.duration(context, 200),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: actions.isNotEmpty && !isExpanded
          ? AppLayout.listCardPadding.copyWith(bottom: actionBottomGap)
          : AppLayout.listCardPadding,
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
                  ),
                ],
              ),
            ),
          ),
          CompanyActionCarousel(
            key: ValueKey(
              'company-actions/${stock.marketType}/${stock.positionKey}/${stock.secid}',
            ),
            items: actions,
          ),
          if (isExpanded) ...[
            SizedBox(
              height: actions.isEmpty ? AppLayout.sectionGap : actionBottomGap,
            ),
            StockDetails(
              onAdd: onAdd,
              onReduce: onReduce,
              onDividend: onDividend,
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
      alignment: AlignmentDirectional.centerEnd,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          SensitiveText(
            CurrencyUtil.formatStockShares(stock.shares),
            fitWidth: true,
            textAlign: TextAlign.end,
            style: TextStyles.smallBold.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: AppLayout.listItemGap),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerEnd,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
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
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class StockDetails extends StatelessWidget {
  final VoidCallback onAdd;
  final VoidCallback onReduce;
  final VoidCallback onDividend;
  final ValueChanged<BuildContext> onRecordTap;
  final ValueChanged<BuildContext> onMoreTap;
  const StockDetails({
    super.key,
    required this.onAdd,
    required this.onReduce,
    required this.onDividend,
    required this.onRecordTap,
    required this.onMoreTap,
  });

  @override
  Widget build(BuildContext context) {
    final actions = [
      (Icons.add, StockConfig.opAddPosition, (BuildContext _) => onAdd()),
      (
        Icons.remove,
        StockConfig.opReducePosition,
        (BuildContext _) => onReduce(),
      ),
      (
        Icons.monetization_on_outlined,
        StockConfig.opDividend,
        (BuildContext _) => onDividend(),
      ),
      (Icons.receipt_long_outlined, StockConfig.stockRecord, onRecordTap),
      (Icons.more_horiz, StockConfig.stockMore, onMoreTap),
    ];
    final style = TextStyles.filterLabel.copyWith(color: AppColors.textPrimary);
    const gap = AppLayout.listItemGap;
    const radius = BorderRadius.all(Radius.circular(22));
    Widget row(int start, int end) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int i = start; i < end; i++) ...[
            if (i == 3 && start == 0)
              VerticalDivider(
                width: 1,
                thickness: .5,
                indent: AppLayout.sectionGap,
                endIndent: AppLayout.sectionGap,
                color: AppColors.border,
              ),
            Expanded(
              child: Builder(
                builder: (anchor) => AppTapSurface(
                  onTap: () => actions[i].$3(anchor),
                  borderRadius: radius,
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.all(gap),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: gap,
                      children: [
                        Icon(actions[i].$1, size: 18, color: AppColors.accent),
                        Text(
                          actions[i].$2,
                          textAlign: TextAlign.center,
                          style: style,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.accent.withValues(
          alpha: AppColors.isDark ? .10 : .055,
        ),
        borderRadius: radius,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          // 保留系统字号和完整文案。单排放不下时按交易、管理两组排列。
          final width = (box.maxWidth - 1) / actions.length;
          final measure = TextPainter(
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          );
          final split =
              width < 44 ||
              actions.any((action) {
                measure.text = TextSpan(text: action.$2, style: style);
                measure.layout();
                return measure.width + 2 * gap > width;
              });
          measure.dispose();
          if (!split) return row(0, actions.length);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              row(0, 3),
              const AppDivider(height: AppDivider.thickness),
              row(3, actions.length),
            ],
          );
        },
      ),
    );
  }
}
