import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../../models/asset_account.dart';
import '../../utils/currency_util.dart';
import '../../utils/deposit_income.dart';
import '../common/action_sheet.dart';
import '../common/detail_panel.dart';
import '../common/app_colors.dart';
import '../common/app_filter_dropdown.dart';
import '../common/app_tap_surface.dart';
import '../common/app_ui.dart';
import '../common/dialog_utils.dart';
import '../common/monthly_amount_chart.dart';
import '../common/sensitive_text.dart';
import 'asset_style.dart';

class DepositIncomeRow extends StatelessWidget {
  final DepositIncomeSummary summary;
  const DepositIncomeRow({super.key, required this.summary});

  // 两项摘要都沿用总资产的显示币种，逐笔明细再标出各自的原币。
  Widget _metric(String label, double amount) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    spacing: AppLayout.listItemGap,
    children: [
      Text(label, style: TextStyles.caption),
      SensitiveText(
        CurrencyUtil.formatDecimal(amount, grouped: true),
        fitWidth: true,
        style: TextStyles.valueMedium,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(border: Border(top: AppDivider.side)),
    child: AppTapSurface(
      onTap: () => showAppBottomSheet<void>(
        context: context,
        builder: (_) => DepositIncomeSheet(summary: summary),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppLayout.sectionGap),
        child: Row(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final metrics = [
                    _metric(L10n.t('depositMonthlySummary'), summary.monthly),
                    _metric(
                      L10n.t('depositUnmaturedInterest'),
                      summary.interest,
                    ),
                  ];
                  if (box.maxWidth <
                      MediaQuery.textScalerOf(context).scale(11) * 21) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppLayout.sectionGap,
                      children: metrics,
                    );
                  }
                  // 长译文换行时两个金额仍在同一行。
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppLayout.sectionGap,
                      children: [
                        for (final metric in metrics) Expanded(child: metric),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, size: 18, color: AppColors.textSecondary),
          ],
        ),
      ),
    ),
  );
}

class DepositIncomeSheet extends StatefulWidget {
  final DepositIncomeSummary summary;
  const DepositIncomeSheet({super.key, required this.summary});

  @override
  State<DepositIncomeSheet> createState() => _DepositIncomeSheetState();
}

class _DepositIncomeSheetState extends State<DepositIncomeSheet> {
  DepositIncomeSummary get summary => widget.summary;
  late int _year = summary.asOf.year;
  bool _atMaturity = false;
  String _money(double value) =>
      CurrencyUtil.formatMoney(value, summary.currency);

  void _help() => showAppBottomSheet<void>(
    context: context,
    builder: (ctx) => AppActionSheet(
      detail: true,
      title: L10n.t('depositIncome'),
      footer: confirmButton(
        onTap: () => Navigator.pop(ctx),
        text: AppConfig.btnClose,
        bgColor: AppColors.primaryButton,
      ),
      child: Text(
        L10n.t('depositIncomeHelp'),
        style: TextStyles.body13Grey.copyWith(height: 1.5),
      ),
    ),
  );

  Widget _metric(String label, double value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: AppLayout.listItemGap,
    children: [
      Text(label, style: TextStyles.body13Grey),
      SensitiveText(_money(value), fitWidth: true, style: TextStyles.subtitle),
    ],
  );

  Widget _pair(Widget left, Widget right) => LayoutBuilder(
    builder: (context, constraints) {
      final stack =
          constraints.maxWidth < MediaQuery.textScalerOf(context).scale(260);
      return stack
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppLayout.sectionGap,
              children: [left, right],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppLayout.sectionGap,
              children: [
                Expanded(child: left),
                Expanded(child: right),
              ],
            );
    },
  );

  Widget _deposit(TimeDeposit d) {
    final date = DateFormat.yMd(L10n.intlLocale).format(d.endDate);
    return _pair(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppLayout.listItemGap,
        children: [
          Text(
            d.name.isEmpty ? AssetConfig.defaultNameTD : d.name,
            style: TextStyles.subtitle,
          ),
          SensitiveText(
            '${CurrencyUtil.formatMoney(d.principal, d.currency)} · ${CurrencyUtil.formatDecimal(d.annualRate)}%',
            style: TextStyles.caption,
          ),
          Text(
            AssetConfig.depositMaturityDate.replaceAll('{date}', date),
            style: TextStyles.caption,
          ),
        ],
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: AppLayout.listItemGap,
        children: [
          SensitiveText(
            CurrencyUtil.formatMoney(DepositIncome.monthly(d), d.currency),
            fitWidth: true,
            style: TextStyles.subtitle,
          ),
          Text(
            L10n.t('depositMonthlyAverage'),
            style: TextStyles.caption,
            textAlign: TextAlign.end,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final values = summary.byMonth(_year, atMaturity: _atMaturity);
    return AppActionSheet(
      detail: true,
      title: L10n.t('depositIncome'),
      leading: IconButton(
        key: const ValueKey('deposit-income-help'),
        tooltip: L10n.t('depositIncome'),
        icon: Icon(Icons.help_outline, size: 20, color: AppColors.accent),
        onPressed: _help,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppLayout.sectionGap,
        children: [
          DetailPanel(
            children: [
              DetailAmount(
                L10n.t('depositMonthlyAverage'),
                _money(summary.monthly),
              ),
              const AppDivider(height: 1),
              _pair(
                _metric(AssetConfig.fieldPrincipal, summary.principal),
                _metric(L10n.t('depositTermInterest'), summary.interest),
              ),
              _pair(
                _metric(L10n.t('depositAccrued'), summary.accrued),
                _metric(L10n.t('depositMaturityAmount'), summary.maturity),
              ),
              if (!summary.maturity.isFinite)
                Text(
                  L10n.t('exchangeRateIncomplete'),
                  style: TextStyles.caption.copyWith(color: AppColors.warning),
                ),
            ],
          ),
          _pair(
            AppFilterDropdown<int>(
              value: _year,
              items: [
                for (final y in summary.years)
                  DropdownMenuItem(
                    value: y,
                    child: Text(
                      DateFormat.y(L10n.intlLocale).format(DateTime(y)),
                    ),
                  ),
              ],
              onChanged: (year) {
                if (year != null) setState(() => _year = year);
              },
            ),
            AppFilterDropdown<bool>(
              value: _atMaturity,
              items: [
                DropdownMenuItem(
                  value: false,
                  child: Text(L10n.t('depositMonthlyEstimate')),
                ),
                DropdownMenuItem(
                  value: true,
                  child: Text(L10n.t('depositAtMaturity')),
                ),
              ],
              onChanged: (mode) {
                if (mode != null) setState(() => _atMaturity = mode);
              },
            ),
          ),
          DetailPanel(
            children: [
              MonthlyAmountChart(
                key: ValueKey((_year, _atMaturity)),
                year: _year,
                values: values,
                amounts: values.map(_money).toList(),
                color: AssetStyle.deposit,
              ),
            ],
          ),
          Text(
            '${AssetConfig.timeDeposit} (${summary.deposits.length})',
            style: TextStyles.sectionTitle,
          ),
          DetailPanel(
            children: [
              for (final (index, deposit) in summary.deposits.indexed) ...[
                if (index > 0) const AppDivider(height: 1),
                _deposit(deposit),
              ],
            ],
          ),
          DetailNote(L10n.t('depositIncomeNote')),
        ],
      ),
    );
  }
}
