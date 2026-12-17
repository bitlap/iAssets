import '../../models/stock_model.dart';
import '../../models/calculator_models.dart';
import '../../services/serde/reliable_profit_store.dart';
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
import '../common/portfolio_summary_content.dart';
import '../common/sensitive_text.dart';
import '../../services/privacy_service.dart';
import 'holding_dividends_sheet.dart';
import 'stock_style.dart';
import '../common/summary_metric.dart';

class StockHeaderCard extends StatefulWidget {
  final String selectedCurrency;
  final double totalAssets;
  final bool usesExchangeRates;
  final double totalMarketValue;
  final double totalCost;
  final double totalProfit;
  final double totalRealizedPL;
  final double totalProfitPercent;
  final TodayProfitSeries? todaySeries;
  final VoidCallback? onResetToday;
  final ValueChanged<ProfitSnapshot>? onRemovePoint;
  final double todayProfit;
  final double todayProfitPercent;
  final HoldingDividends holdingDividends;
  final double totalSellAmount;
  final ValueChanged<String> onCurrencyChanged;
  final VoidCallback? onCollapse;

  const StockHeaderCard({
    super.key,
    required this.selectedCurrency,
    required this.totalAssets,
    this.usesExchangeRates = false,
    required this.totalMarketValue,
    required this.totalCost,
    required this.totalProfit,
    required this.totalRealizedPL,
    required this.totalProfitPercent,
    this.todaySeries,
    this.onResetToday,
    this.onRemovePoint,
    required this.todayProfit,
    required this.todayProfitPercent,
    this.holdingDividends = const HoldingDividends(),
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
      child: PortfolioSummaryContent(
        titleLabel: StockConfig.assetTotalCost,
        usesExchangeRates:
            widget.usesExchangeRates ||
            widget.holdingDividends.usesExchangeRates,
        currencyButton: _buildCurrencyButton(),
        onHelp: _showTotalAssetsHelpDialog,
        amount: widget.totalAssets.isFinite
            ? CurrencyUtil.formatMoney(
                widget.totalAssets,
                widget.selectedCurrency,
                compact: true,
              )
            : L10n.t('exchangeRateCannotValue'),
        fitAmount: widget.totalAssets.isFinite,
        incomplete:
            !widget.totalAssets.isFinite ||
            !widget.holdingDividends.total.isFinite,
        metrics: _metrics(),
        chart: ValueListenableBuilder<bool>(
          valueListenable: PrivacyService.instance.hideAmounts,
          builder: (context, hidden, _) => hidden
              ? const SizedBox(
                  height: 44,
                  child: Center(child: Icon(Icons.shield_outlined)),
                )
              : ProfitChartWidget(
                  todaySeries: widget.todaySeries,
                  onResetToday: widget.onResetToday,
                  onRemovePoint: widget.onRemovePoint,
                  totalProfit: widget.totalProfit,
                  targetCurrency: widget.selectedCurrency,
                ),
        ),
      ),
    );
  }

  Widget _buildCurrencyButton() => CurrencySelectorButton(
    currency: widget.selectedCurrency,
    onTap: _toggleDropdown,
  );

  Widget _metrics() => LayoutBuilder(
    builder: (context, constraints) {
      // 每列扣除图标和帮助入口。长译文仅在两行放不下时尝试较短的持仓盈亏名称。
      final labelWidth = (constraints.maxWidth - 16) / 3 - 31;
      bool fits(String text) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: TextStyles.caption),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 2,
        )..layout(maxWidth: labelWidth.clamp(1.0, double.infinity));
        final result = !painter.didExceedMaxLines;
        painter.dispose();
        return result;
      }

      final fullLabel = StockConfig.assetTotalProfit;
      final shortLabel = L10n.t('cycleProfit');
      final profitLabel = !fits(fullLabel) && fits(shortLabel)
          ? shortLabel
          : fullLabel;
      final dividends = widget.holdingDividends;
      final percentage = dividends.percentOf(widget.totalMarketValue);
      return IntrinsicHeight(
        child: Row(
          spacing: 8,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _metric(
              label: profitLabel,
              icon: Icons.trending_up,
              color: ProfitUtil.colorOf(widget.totalProfit),
              amount: ProfitUtil.amount(widget.totalProfit),
              percent: ProfitUtil.percent(widget.totalProfitPercent),
              help: StockConfig.assetTotalProfitHelp,
              onTap: _showProfitHelpDialog,
            ),
            _metric(
              label: StockConfig.assetTodayProfit,
              icon: Icons.today,
              color: ProfitUtil.colorOf(widget.todayProfit),
              amount: ProfitUtil.amount(widget.todayProfit),
              percent: ProfitUtil.percent(widget.todayProfitPercent),
              help: StockConfig.assetTodayProfitHelp,
              onTap: _showTodayProfitHelpDialog,
            ),
            _metric(
              label: StockConfig.assetTotalDividends,
              icon: Icons.payments_outlined,
              color: AppColors.warningText,
              amount: CurrencyUtil.formatCompact(dividends.total),
              percent: percentage.isFinite
                  ? '${CurrencyUtil.formatDecimal(percentage)}%'
                  : '—',
              onTap: () => showHoldingDividendsSheet(
                context,
                dividends: dividends,
                currency: widget.selectedCurrency,
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _metric({
    required String label,
    required IconData icon,
    required Color color,
    required String amount,
    required String percent,
    String? help,
    required VoidCallback onTap,
  }) {
    // 缩小过长的金额时保留原行高，三列的金额与占比各自对齐。
    Widget line(String text, TextStyle style) => SizedBox(
      height:
          MediaQuery.textScalerOf(context).scale(style.fontSize!) *
          style.height!,
      child: SensitiveText(
        text,
        fitWidth: true,
        style: style.copyWith(color: color),
      ),
    );
    return Expanded(
      child: SummaryMetric(
        alignValues: true,
        icon: icon,
        iconColor: color,
        label: label,
        helpText: help,
        onHelp: help == null ? null : onTap,
        onDetails: help == null ? onTap : null,
        value: line(amount, TextStyles.valueMedium),
        secondary: line(
          percent,
          TextStyles.caption.copyWith(fontWeight: FontWeight.w600),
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
    _helpDialogFrame(
      title: StockConfig.assetTotalCost,
      icon: Icons.account_balance_wallet,
      iconColor: AppColors.warning,
      children: [
        Text(
          StockConfig.assetTotalAssetsHelp,
          style: TextStyles.body13.copyWith(color: AppColors.textSecondary),
        ),
      ],
    );
  }

  void _showProfitHelpDialog() {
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
      ],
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
            fitWidth: true,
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
      content: Column(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}
