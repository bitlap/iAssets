import 'package:flutter/material.dart';
import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../common/app_colors.dart';
import '../../utils/currency_util.dart';
import '../../utils/profit_util.dart';
import '../common/profit_chart.dart';
import '../common/dialog_utils.dart';
import '../common/currency_selector.dart';
import '../common/app_ui.dart';
import '../common/exchange_rate_notice.dart';
import '../common/sensitive_text.dart';
import '../../services/privacy_service.dart';
import 'stock_style.dart';
import '../common/summary_metric.dart';

class StockHeaderCard extends StatefulWidget {
  final String selectedCurrency;
  final double totalAssets;
  final double totalMarketValue;
  final double totalCost;
  final double totalProfit;
  final double totalRealizedPL;
  final double totalProfitPercent;
  final double todayProfit;
  final double todayProfitPercent;
  final double totalAfterTaxDividends;
  final double totalSellAmount;
  final ValueChanged<String> onCurrencyChanged;
  final VoidCallback? onCollapse;

  const StockHeaderCard({
    super.key,
    required this.selectedCurrency,
    required this.totalAssets,
    required this.totalMarketValue,
    required this.totalCost,
    required this.totalProfit,
    required this.totalRealizedPL,
    required this.totalProfitPercent,
    required this.todayProfit,
    required this.todayProfitPercent,
    required this.totalAfterTaxDividends,
    required this.totalSellAmount,
    required this.onCurrencyChanged,
    this.onCollapse,
  });

  @override
  State<StockHeaderCard> createState() => _StockHeaderCardState();
}

class _StockHeaderCardState extends State<StockHeaderCard> {
  void _toggleDropdown(BuildContext buttonContext) {
    CurrencySelector.show(
      context: buttonContext,
      selectedCurrency: widget.selectedCurrency,
      onCurrencyChanged: widget.onCurrencyChanged,
      onOpen: widget.onCollapse,
    );
  }

  @override
  Widget build(BuildContext context) {
    return SummaryCardFrame(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      gradient: StockStyle.summaryGradient,
      borderColor: StockStyle.summaryBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // 标题高度不随今日盈亏的数值变化。
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        StockConfig.assetTotalAssets,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyles.body13,
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: StockConfig.assetTotalAssets,
                      padding: EdgeInsets.zero,
                      alignment: AlignmentDirectional.centerStart,
                      onPressed: _showTotalAssetsHelpDialog,
                      icon: Icon(
                        Icons.help_outline,
                        size: 13,
                        color: AppColors.warning,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _buildCurrencyButton(),
            ],
          ),
          const SizedBox(height: 4),
          // 总金额（已经是目标币种，直接格式化）
          SensitiveText(
            widget.totalAssets.isFinite
                ? '${CurrencyUtil.getSymbol(widget.selectedCurrency)}${CurrencyUtil.formatCompact(widget.totalAssets)}'
                : L10n.t('exchangeRateCannotValue'),
            style: TextStyles.amountLarge,
            fitWidth: widget.totalAssets.isFinite,
          ),
          const SizedBox(height: 8),
          // 资产金额已等于当前股票持仓市值；保留今日和累计盈亏，
          // 其余汇总统计移至帮助说明。
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _buildProfitSummaryCard()),
                const SizedBox(width: 12),
                Expanded(child: _buildTodayProfitSummaryCard()),
              ],
            ),
          ),
          const SizedBox(height: 8),
          ValueListenableBuilder<bool>(
            valueListenable: PrivacyService.instance.hideAmounts,
            builder: (context, hidden, _) => hidden
                ? const SizedBox(
                    height: 44,
                    child: Center(child: Icon(Icons.shield_outlined)),
                  )
                : ProfitChartWidget(
                    totalProfit: widget.totalProfit,
                    targetCurrency: widget.selectedCurrency,
                  ),
          ),
          ExchangeRateNotice(incomplete: !widget.totalAssets.isFinite),
        ],
      ),
    );
  }

  Widget _buildCurrencyButton() => CurrencySelectorButton(
    currency: widget.selectedCurrency,
    onTap: _toggleDropdown,
  );

  Widget _buildTodayProfitSummaryCard() {
    final color = ProfitUtil.colorOf(widget.todayProfit);
    return SummaryMetric(
      icon: Icons.today,
      iconColor: color,
      label: StockConfig.assetTodayProfit,
      helpText: StockConfig.assetTodayProfitHelp,
      onHelp: _showTodayProfitHelpDialog,
      value: SensitiveText(
        ProfitUtil.amount(widget.todayProfit),
        style: TextStyles.valueMedium.copyWith(color: color),
      ),
      secondary: SensitiveText(
        ProfitUtil.percent(widget.todayProfitPercent),
        style: TextStyles.caption.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  void _showTodayProfitHelpDialog() {
    _helpDialogFrame(
      title: StockConfig.assetTodayProfit,
      icon: Icons.today,
      iconColor: ProfitUtil.colorOf(widget.todayProfit),
      children: [
        Text(
          StockConfig.assetTodayProfitHelp,
          style: TextStyles.body13.copyWith(color: AppColors.textSecondary),
        ),
      ],
    );
  }

  void _showTotalAssetsHelpDialog() {
    final sellText = CurrencyUtil.formatCompact(widget.totalSellAmount);
    _helpDialogFrame(
      title: StockConfig.assetTotalAssets,
      icon: Icons.account_balance_wallet,
      iconColor: AppColors.warning,
      children: [
        Text(
          StockConfig.assetTotalAssetsHelp,
          style: TextStyles.body13.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 8),
        _helpLine(
          StockConfig.assetTotalCost,
          CurrencyUtil.formatCompact(widget.totalMarketValue),
        ),
        const SizedBox(height: 6),
        _helpLine(
          StockConfig.assetTotalDividends,
          CurrencyUtil.formatCompact(widget.totalAfterTaxDividends),
        ),
        const SizedBox(height: 6),
        _helpLine(
          StockConfig.assetTotalSellAmount,
          sellText,
          AppColors.textPrimary,
        ),
      ],
    );
  }

  Widget _buildProfitSummaryCard() {
    return SummaryMetric(
      icon: Icons.trending_up,
      iconColor: ProfitUtil.colorOf(widget.totalProfit),
      label: StockConfig.assetTotalProfit,
      helpText: StockConfig.assetTotalProfitHelp,
      onHelp: _showProfitHelpDialog,
      value: _buildProfitText(),
      secondary: _buildProfitPercent(),
    );
  }

  void _showProfitHelpDialog() {
    final realizedText = ProfitUtil.amount(widget.totalRealizedPL);
    final openPL = widget.totalMarketValue - widget.totalCost;
    _helpDialogFrame(
      title: StockConfig.assetTotalProfit,
      icon: Icons.trending_up,
      iconColor: ProfitUtil.colorOf(widget.totalProfit),
      children: [
        Text(
          StockConfig.assetTotalProfitHelp,
          style: TextStyles.body13.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 8),
        _helpLine(
          StockConfig.assetCostDetailLabel,
          CurrencyUtil.formatCompact(widget.totalCost),
        ),
        const SizedBox(height: 6),
        _helpLine(
          StockConfig.assetFloatProfitLabel,
          ProfitUtil.amount(openPL),
          ProfitUtil.colorOf(openPL),
        ),
        const SizedBox(height: 6),
        _helpLine(
          StockConfig.assetTotalRealizedPL,
          realizedText,
          ProfitUtil.colorOf(widget.totalRealizedPL),
        ),
      ],
    );
  }

  Widget _buildProfitText() {
    return SensitiveText(
      ProfitUtil.amount(widget.totalProfit),
      style: TextStyles.valueMedium.copyWith(
        color: ProfitUtil.colorOf(widget.totalProfit),
      ),
    );
  }

  Widget _buildProfitPercent() {
    return SensitiveText(
      ProfitUtil.percent(widget.totalProfitPercent),
      style: TextStyles.caption.copyWith(
        fontWeight: FontWeight.w600,
        color: ProfitUtil.colorOf(widget.totalProfit),
      ),
    );
  }

  Widget _helpLine(String label, String value, [Color? valueColor]) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            style: TextStyles.body13.copyWith(color: AppColors.textSecondary),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: SensitiveText(
            value,
            textAlign: TextAlign.end,
            style: TextStyles.valueMedium.copyWith(
              color: valueColor ?? AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  void _helpDialogFrame({
    required String title,
    required IconData icon,
    Color? iconColor,
    required List<Widget> children,
  }) {
    showHelpDialog(
      context,
      title: title,
      icon: icon,
      iconColor: iconColor,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [const AppDivider(), const SizedBox(height: 12), ...children],
      ),
    );
  }
}
