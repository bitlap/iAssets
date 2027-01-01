import 'package:material_ui/material_ui.dart';

import '../../config/stock_config.dart';
import '../../l10n/l10n.dart';
import 'app_colors.dart';
import 'app_tap_surface.dart';
import 'app_ui.dart';
import 'exchange_rate_notice.dart';
import 'chart_period.dart';
import 'sensitive_text.dart';

/// 三个资产首页共用字号、标题、金额和汇总间距，股票可插入收益图，资产可附加定期收益入口。
class PortfolioSummaryContent extends StatelessWidget {
  static String get allStockAccountsTitle =>
      "${L10n.allStockAccounts} · ${StockConfig.assetTotalAssets}";
  static String get allAccountsTitle =>
      "${L10n.t('cryptoAll')} · ${StockConfig.assetTotalAssets}";

  final String currency;
  final Widget? trailing;
  final String? titleLabel;
  final String? actionLabel;
  final String amount;
  final bool fitAmount;
  final Widget? metrics;
  final Widget? chart;
  final Widget? footer;
  final VoidCallback? onHelp;
  final bool incomplete;
  final bool usesExchangeRates;

  const PortfolioSummaryContent({
    super.key,
    required this.currency,
    this.trailing,
    this.titleLabel,
    this.actionLabel,
    required this.amount,
    required this.fitAmount,
    this.metrics,
    this.chart,
    this.footer,
    this.onHelp,
    this.incomplete = false,
    required this.usesExchangeRates,
  });

  @override
  Widget build(BuildContext context) {
    final label = titleLabel ?? StockConfig.assetTotalAssets;
    final heading = Text(label, style: TextStyles.body13.copyWith(height: 1.1));
    // 为问号预留位置，长标题可换行，图标不单独占一行。
    final title = onHelp != null && actionLabel == null
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: heading),
              const SizedBox(width: 6),
              Icon(Icons.help_outline, size: 14, color: AppColors.warning),
            ],
          )
        : Wrap(
            runAlignment: WrapAlignment.center,
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              heading,
              if (onHelp != null && actionLabel != null)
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
                    Icon(
                      Icons.chevron_right,
                      size: 16,
                      color: AppColors.accent,
                    ),
                  ],
                ),
            ],
          );
    // 标题与金额共用点击区域，避免给短标题单独撑出一行按钮高度。
    final summary = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 16),
          child: SummaryHeading(title: title, currency: currency),
        ),
        const SizedBox(height: 4),
        SensitiveText(
          amount,
          style: TextStyles.amountLarge,
          fitWidth: fitAmount,
        ),
      ],
    );
    final balance = onHelp == null
        ? summary
        : Tooltip(
            message: actionLabel ?? label,
            child: AppTapSurface(
              effect: AppPress.icon,
              onTap: onHelp,
              child: summary,
            ),
          );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (trailing == null)
          balance
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(flex: 2, child: balance),
              const SizedBox(width: 8),
              Flexible(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: trailing,
                ),
              ),
            ],
          ),
        if (metrics != null) ...[
          const SizedBox(height: AppLayout.sectionGap),
          metrics!,
        ],
        if (chart != null) ...[
          const SizedBox(height: TrendLayout.plotGap),
          chart!,
        ],
        if (usesExchangeRates || incomplete)
          ExchangeRateNotice(
            incomplete: incomplete,
            usesExchangeRates: usesExchangeRates,
          ),
        if (footer != null) ...[
          const SizedBox(height: AppLayout.listItemGap),
          footer!,
        ],
      ],
    );
  }
}

/// The currency describes the total, even when the accounts use other currencies.
class SummaryHeading extends StatelessWidget {
  const SummaryHeading({
    super.key,
    required this.title,
    required this.currency,
  });
  final Widget title;
  final String currency;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: title),
      const SizedBox(width: 8),
      Text(
        currency,
        key: const ValueKey('summary-currency'),
        textDirection: TextDirection.ltr,
        style: TextStyles.body13.copyWith(
          height: 1.1,
          color: AppColors.textSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );
}
