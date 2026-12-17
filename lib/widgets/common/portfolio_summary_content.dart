import 'package:flutter/material.dart';

import '../../config/stock_config.dart';
import 'app_colors.dart';
import 'app_tap_surface.dart';
import 'app_ui.dart';
import 'exchange_rate_notice.dart';
import 'sensitive_text.dart';

/// 三个资产首页共用字号、标题、金额和汇总间距，股票可插入收益图，资产可附加定期收益入口。
class PortfolioSummaryContent extends StatelessWidget {
  final String? titleLabel;
  final String? actionLabel;
  final Widget currencyButton;
  final String amount;
  final bool fitAmount;
  final Widget metrics;
  final Widget? chart;
  final Widget? footer;
  final VoidCallback? onHelp;
  final bool incomplete;
  final bool usesExchangeRates;

  const PortfolioSummaryContent({
    super.key,
    this.titleLabel,
    this.actionLabel,
    required this.currencyButton,
    required this.amount,
    required this.fitAmount,
    required this.metrics,
    this.chart,
    this.footer,
    this.onHelp,
    this.incomplete = false,
    required this.usesExchangeRates,
  });

  @override
  Widget build(BuildContext context) {
    final label = titleLabel ?? StockConfig.assetTotalAssets;
    final title = Wrap(
      runAlignment: WrapAlignment.center,
      spacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(label, style: TextStyles.body13.copyWith(height: 1.1)),
        if (onHelp != null)
          if (actionLabel != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    actionLabel!,
                    style: TextStyles.body13Bold.copyWith(
                      height: 1.1,
                      color: AppColors.accent,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right, size: 16, color: AppColors.accent),
              ],
            )
          else
            Icon(Icons.help_outline, size: 14, color: AppColors.warning),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final heading = onHelp == null
                ? title
                : Tooltip(
                    message: actionLabel ?? label,
                    child: AppTapSurface(
                      scaleOnPress: false,
                      onTap: onHelp,
                      child: title,
                    ),
                  );
            if (box.maxWidth < MediaQuery.textScalerOf(context).scale(130)) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: currencyButton,
                  ),
                  heading,
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: heading),
                const SizedBox(width: 8),
                currencyButton,
              ],
            );
          },
        ),
        const SizedBox(height: 4),
        SensitiveText(
          amount,
          style: TextStyles.amountLarge,
          fitWidth: fitAmount,
        ),
        const SizedBox(height: 8),
        metrics,
        if (chart != null) ...[
          const SizedBox(height: AppLayout.listItemGap),
          chart!,
        ],
        if (usesExchangeRates || incomplete)
          ExchangeRateNotice(
            incomplete: incomplete,
            usesExchangeRates: usesExchangeRates,
          ),
        if (footer != null) ...[const SizedBox(height: 4), footer!],
      ],
    );
  }
}
