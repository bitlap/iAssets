import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../config/asset_config.dart';
import '../../l10n/l10n.dart';
import '../../models/asset_account.dart';
import '../../utils/currency_util.dart';
import '../../utils/deposit_income.dart';
import '../common/action_sheet.dart';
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
            Icon(Icons.savings_outlined, size: 16, color: AssetStyle.deposit),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                L10n.t('depositMonthlySummary'),
                style: TextStyles.body13,
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .38,
              ),
              child: SensitiveText(
                CurrencyUtil.formatMoney(summary.monthly, summary.currency),
                fitWidth: true,
                style: TextStyles.subtitle,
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

  void _help() => InfoDialog.show(
    context,
    title: Text(
      L10n.t('depositIncome'),
      textAlign: TextAlign.center,
      style: TextStyles.sectionTitle,
    ),
    content: Text(
      L10n.t('depositIncomeHelp'),
      style: TextStyles.body13Grey.copyWith(height: 1.5),
    ),
  );

  Widget _panel(List<Widget> children) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.surface,
      border: Border.fromBorderSide(AppDivider.side),
      borderRadius: BorderRadius.circular(AppLayout.cardRadius),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppLayout.sectionGap,
      children: children,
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
            '${CurrencyUtil.formatMoney(d.principal, d.currency)} ${d.currency} · ${CurrencyUtil.formatCompact(d.annualRate)}%',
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
          _panel([
            Row(
              children: [
                Expanded(
                  child: Text(
                    L10n.t('depositMonthlyAverage'),
                    style: TextStyles.body13Grey,
                  ),
                ),
                Text(summary.currency, style: TextStyles.caption),
              ],
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: SensitiveText(
                _money(summary.monthly),
                fitWidth: true,
                style: TextStyles.headline.copyWith(fontSize: 28),
              ),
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
          ]),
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
          _panel([
            MonthlyAmountChart(
              key: ValueKey((_year, _atMaturity)),
              year: _year,
              values: values,
              amounts: values.map(_money).toList(),
              color: AssetStyle.deposit,
            ),
          ]),
          Text(L10n.t('depositIncomeNote'), style: TextStyles.caption),
          Text(
            '${AssetConfig.timeDeposit} (${summary.deposits.length})',
            style: TextStyles.sectionTitle,
          ),
          _panel([
            for (final (index, deposit) in summary.deposits.indexed) ...[
              if (index > 0) const AppDivider(height: 1),
              _deposit(deposit),
            ],
          ]),
        ],
      ),
    );
  }
}
