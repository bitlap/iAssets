import 'package:flutter/material.dart';

import '../../config/stock_config.dart';
import 'app_colors.dart';
import 'app_tap_surface.dart';
import 'app_ui.dart';
import 'exchange_rate_notice.dart';
import 'sensitive_text.dart';

/// 三个资产首页共用字号、标题、金额和汇总间距，股票可插入收益图，资产可附加定期收益入口。
class PortfolioSummaryContent extends StatelessWidget {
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
    final title = Row(
      children: [
        Flexible(
          child: Text(
            StockConfig.assetTotalAssets,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyles.body13,
          ),
        ),
        if (onHelp != null) ...[
          const SizedBox(width: 4),
          Icon(Icons.help_outline, size: 13, color: AppColors.warning),
        ],
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: onHelp == null
                  ? title
                  : Tooltip(
                      message: StockConfig.assetTotalAssets,
                      child: AppTapSurface(
                        scaleOnPress: false,
                        onTap: onHelp,
                        child: title,
                      ),
                    ),
            ),
            const SizedBox(width: 8),
            currencyButton,
          ],
        ),
        const SizedBox(height: 4),
        SensitiveText(
          amount,
          style: TextStyles.amountLarge,
          fitWidth: fitAmount,
        ),
        const SizedBox(height: 8),
        metrics,
        if (chart != null) ...[const SizedBox(height: 4), chart!],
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
