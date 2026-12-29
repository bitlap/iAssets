import '../common/stock_trading_hours.dart';
import '../../services/closed_profit.dart';
import '../../services/serde/stock_snapshot.dart';
import '../common/data_load_status.dart';
import '../../models/stock_model.dart';
import '../../models/calculator_models.dart';
import '../../services/serde/reliable_profit_store.dart';

import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../common/app_colors.dart';
import '../../utils/currency_util.dart';
import '../../utils/profit_util.dart';
import '../common/chart_period.dart';
import '../common/profit_chart.dart';
import '../common/dialog_utils.dart';
import '../common/app_ui.dart';
import '../common/portfolio_summary_content.dart';
import '../common/sensitive_text.dart';
import '../../services/privacy_service.dart';
import 'holding_dividends_sheet.dart';
import 'holding_profit_sheet.dart';
import 'stock_style.dart';
import '../common/summary_metric.dart';

class StockHeaderCard extends StatefulWidget {
  final Widget? trailing;
  final bool wide;
  final StockSnapshot? ledger;
  final VoidCallback? onClosedHistory;
  final DataLoadPhase? dataPhase;
  final String selectedCurrency;
  final double totalAssets;
  final bool usesExchangeRates;
  final double totalMarketValue;
  final double totalCost;
  final double totalProfit;
  final double totalRealizedPL;
  final List<HoldingProfitItem> holdingProfits;
  final double holdingInvestment;
  final double totalProfitPercent;
  final TodayProfitSeries? todaySeries;
  final VoidCallback? onResetToday;
  final ValueChanged<ProfitSnapshot>? onRemovePoint;
  final double todayProfit;
  final bool todayProfitAvailable;
  final String? todayProfitNote;
  final double todayProfitPercent;
  final HoldingDividends holdingDividends;
  final double totalSellAmount;

  const StockHeaderCard({
    super.key,
    this.trailing,
    this.wide = false,
    this.ledger,
    this.onClosedHistory,
    this.dataPhase,
    required this.selectedCurrency,
    required this.totalAssets,
    this.usesExchangeRates = false,
    required this.totalMarketValue,
    required this.totalCost,
    required this.totalProfit,
    required this.totalRealizedPL,
    this.holdingProfits = const [],
    this.holdingInvestment = 0,
    required this.totalProfitPercent,
    this.todaySeries,
    this.onResetToday,
    this.onRemovePoint,
    required this.todayProfit,
    this.todayProfitAvailable = true,
    this.todayProfitNote,
    required this.todayProfitPercent,
    this.holdingDividends = const HoldingDividends(),
    required this.totalSellAmount,
  });

  @override
  State<StockHeaderCard> createState() => _StockHeaderCardState();
}

class _StockHeaderCardState extends State<StockHeaderCard> {
  bool _includeDividends = true;
  HoldingProfit get _profit => HoldingProfit(
    widget.totalProfit,
    widget.holdingInvestment,
    widget.holdingDividends.total,
  );

  @override
  Widget build(BuildContext context) {
    return SummaryCardFrame(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      bottomPadding: TrendLayout.toggleGap,
      gradient: StockStyle.summaryGradient,
      borderColor: StockStyle.summaryBorder,
      child: PortfolioSummaryContent(
        trailing: widget.trailing,
        titleLabel: PortfolioSummaryContent.allStockAccountsTitle,
        dataPhase: widget.dataPhase,
        usesExchangeRates:
            widget.usesExchangeRates ||
            widget.holdingDividends.usesExchangeRates,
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
                  wide: widget.wide,
                  todaySeries: widget.todaySeries,
                  ledger: widget.ledger,
                  onResetToday: widget.onResetToday,
                  onRemovePoint: widget.onRemovePoint,
                  totalProfit: widget.totalProfit,
                  includeDividends: _includeDividends,
                  // Actual portfolios use the last stored, verified point.
                  targetCurrency: widget.selectedCurrency,
                ),
        ),
      ),
    );
  }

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
      final profit = _profit;
      final amount = profit.amount(_includeDividends);
      final rate = _includeDividends && profit.dividends != 0
          ? profit.percent(true)
          : widget.totalProfitPercent;
      final percentage = dividends.percentOf(widget.totalMarketValue);
      return IntrinsicHeight(
        child: Row(
          spacing: 8,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _metric(
              label: profitLabel,
              icon: Icons.trending_up,
              color: ProfitUtil.colorOf(amount),
              amount: ProfitUtil.amount(amount),
              percent: ProfitUtil.percent(rate),
              onTap: _showHoldingProfit,
            ),
            _metric(
              label: StockConfig.assetTodayProfit,
              icon: Icons.today,
              color: ProfitUtil.colorOf(widget.todayProfit),
              amount: widget.todayProfitAvailable
                  ? ProfitUtil.amount(widget.todayProfit)
                  : '—',
              percent: widget.todayProfitAvailable
                  ? ProfitUtil.percent(widget.todayProfitPercent)
                  : '—',
              help: _todayProfitHelp,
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
                closedDividends: _closedTimeline().dividendsAt(DateTime.now()),
                onClosedHistory: widget.onClosedHistory,
                marketValue: widget.totalMarketValue,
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

  String get _todayProfitHelp => StockConfig.todayProfitHelp(
    widget.ledger?.stocks ?? const [],
    widget.selectedCurrency,
  );

  void _showTodayProfitHelpDialog() {
    _helpDialogFrame(
      title: StockConfig.assetTodayProfit,
      pinClose: true,
      icon: Icons.today,
      iconColor: ProfitUtil.colorOf(widget.todayProfit),
      children: [
        if (widget.todayProfitNote case final note?) ...[
          Text(
            note,
            key: const ValueKey('today-profit-note'),
            style: TextStyles.body13Bold,
          ),
          const SizedBox(height: 8),
        ],
        Text(
          _todayProfitHelp,
          style: TextStyles.body13.copyWith(color: AppColors.textSecondary),
        ),
        StockTradingHours(widget.ledger?.stocks ?? const []),
      ],
    );
  }

  void _showTotalAssetsHelpDialog() {
    _helpDialogFrame(
      title: PortfolioSummaryContent.allStockAccountsTitle,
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

  ClosedProfitTimeline _closedTimeline() => ClosedProfitTimeline(
    widget.ledger ?? const StockSnapshot([], {}, {}),
    widget.selectedCurrency,
  );
  void _showHoldingProfit() {
    final closed = _closedTimeline();
    final now = DateTime.now();
    showHoldingProfitSheet(
      context,
      closedProfit: closed.amount(now, false),
      closedWithDividends: closed.amount(now, true),
      onClosedHistory: widget.onClosedHistory,
      currency: widget.selectedCurrency,
      positions: widget.holdingProfits,
      total: _profit,
      included: _includeDividends,
      onChanged: (value) {
        if (mounted) setState(() => _includeDividends = value);
      },
    );
  }

  void _helpDialogFrame({
    required String title,
    required IconData icon,
    Color? iconColor,
    required List<Widget> children,
    bool pinClose = false,
  }) {
    showHelpDialog(
      context,
      title: title,
      pinClose: pinClose,
      icon: icon,
      iconColor: iconColor,
      content: Column(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}
