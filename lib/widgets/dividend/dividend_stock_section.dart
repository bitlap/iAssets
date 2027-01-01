import '../common/app_press_motion.dart';
import '../stock/stock_card_identity.dart';
import '../stock/trading_account.dart';

import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../../utils/dividend_groups.dart';
import '../../utils/currency_util.dart';
import '../common/app_borders.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';

/// 股票列表只显示标识、所选时段的到账和笔数。
class DividendStockSection extends StatelessWidget {
  final DividendGroup item;
  final bool selected;
  final VoidCallback onTap;
  const DividendStockSection({
    super.key,
    required this.item,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final name = item.companyName.isEmpty ? item.symbol : item.companyName;
    final identity = StockCardIdentity(
      stock: item.stock,
      title: name,
      subtitle: [
        withAccount(item.symbol, item.labelStock),
        if (!item.hasHoldings) L10n.t('closedScope'),
      ].join(' · '),
    );
    final amount = dividendAccountAmount(
      item.totalAfterTaxDividends,
      item.currency,
      item.recordCount,
    );
    final radius = BorderRadius.circular(10);
    return Semantics(
      selected: selected,
      button: true,
      child: appPressTile(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? AppColors.accent.withValues(alpha: .09) : null,
            borderRadius: radius,
            border: Border.fromBorderSide(
              AppBorders.side(
                color: selected
                    ? AppColors.accent.withValues(alpha: .55)
                    : Colors.transparent,
              ),
            ),
          ),
          child: Row(
            spacing: AppLayout.sectionGap,
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, c) =>
                      c.maxWidth < MediaQuery.textScalerOf(context).scale(184)
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 4,
                          children: [identity, amount],
                        )
                      : Row(
                          spacing: 8,
                          children: [
                            Expanded(flex: 5, child: identity),
                            Expanded(flex: 4, child: amount),
                          ],
                        ),
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 16,
                color: AppColors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DividendStockDetails extends StatelessWidget {
  final DividendGroup item;
  final String contribution;
  final VoidCallback? onHoldings;
  const DividendStockDetails({
    super.key,
    required this.item,
    required this.contribution,
    this.onHoldings,
  });

  @override
  Widget build(BuildContext context) {
    final name = item.companyName.isEmpty ? item.symbol : item.companyName;
    Widget metric(String label, String value, Color color) => Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.fromBorderSide(AppBorders.side()),
        borderRadius: BorderRadius.circular(AppLayout.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 4,
        children: [
          Text(label, style: TextStyles.bodySmall),
          SensitiveText(
            value,
            style: TextStyles.headline.copyWith(color: color),
            fitWidth: true,
          ),
        ],
      ),
    );
    final metrics = [
      metric(
        StockConfig.dividendTotalAfterTax,
        CurrencyUtil.formatMoney(item.totalAfterTaxDividends, item.currency),
        AppColors.warningText,
      ),
      metric(
        L10n.t('analysisContribution'),
        contribution,
        AppColors.textPrimary,
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppLayout.sectionGap,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            spacing: 8,
            children: [
              Expanded(
                child: Text(
                  withAccount(name, item.labelStock),
                  style: TextStyles.sectionTitle,
                ),
              ),
              if (onHoldings != null)
                Flexible(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: appPressTile(
                      key: const ValueKey('dividend-holdings'),
                      onTap: onHoldings,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                L10n.t('dividendViewHoldings'),
                                style: TextStyles.body13Bold.copyWith(
                                  color: AppColors.accent,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.chevron_right,
                              size: 16,
                              color: AppColors.accent,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (!item.hasHoldings)
                Flexible(
                  child: Text(L10n.t('closedScope'), style: TextStyles.caption),
                ),
            ],
          ),
        ),
        if (MediaQuery.textScalerOf(context).scale(14) > 20)
          ...metrics
        else
          IntrinsicHeight(
            child: Row(
              spacing: 8,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final m in metrics) Expanded(child: m)],
            ),
          ),
      ],
    );
  }
}

Widget dividendAccountAmount(double value, String currency, int count) {
  final countLabel = L10n.t('incomeEntryCount');
  return Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    spacing: 2,
    children: [
      SensitiveText(
        CurrencyUtil.formatMoney(value, currency),
        style: TextStyles.subtitle,
        textAlign: TextAlign.end,
        fitWidth: true,
      ),
      Text(
        countLabel == '{n}'
            ? '$count ${L10n.counted('dividendRecordCount', count)}'
            : countLabel.replaceAll('{n}', '$count'),
        textAlign: TextAlign.end,
        style: TextStyles.caption,
      ),
    ],
  );
}
