import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../../models/deposit_term.dart';
import '../../services/icloud_storage.dart';
import '../../utils/center_toast.dart';
import '../../utils/currency_util.dart';
import '../common/action_sheet.dart';
import '../common/app_colors.dart';
import '../common/app_number_field.dart';
import '../common/app_ui.dart';
import '../common/demo_scope.dart';
import '../common/dialog_utils.dart';
import '../common/form_sheet.dart';
import '../common/sensitive_text.dart';
import 'reminder_page.dart';

String _date(DateTime d) => DateFormat.yMd(L10n.intlLocale).format(d);
Widget _line(String label, String value, {bool sensitive = false}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 7),
  child: Row(
    children: [
      Expanded(child: Text(label, style: TextStyles.body13Grey)),
      const SizedBox(width: 8),
      Expanded(
        child: sensitive
            ? SensitiveText(
                value,
                style: TextStyles.bodyMedium,
                textAlign: TextAlign.end,
              )
            : Text(
                value,
                style: TextStyles.bodyMedium,
                textAlign: TextAlign.end,
              ),
      ),
    ],
  ),
);

enum _Action { register, asset, reminder }

Future<bool> showTerm(
  BuildContext context,
  DepositTerm term,
  ValueChanged<String>? onDeposit,
) async {
  final deposit = term.deposit;
  final canRecord = !deposit.endDate.isAfter(DateTime.now());
  final demo = DemoScope.read(context);
  String money(double v) => CurrencyUtil.formatMoney(v, deposit.currency);
  final action = await showAppBottomSheet<_Action>(
    context: context,
    builder: (ctx) => AppActionSheet(
      title: L10n.t('depositIncome'),
      subtitle:
          '${deposit.name.isEmpty ? AssetConfig.timeDeposit : deposit.name} · ${deposit.currency}',
      footer: canRecord
          ? confirmButton(
              key: const ValueKey('term-register'),
              text: L10n.t(term.paid ? 'activityEdit' : 'incomeRegister'),
              bgColor: AppColors.primaryButton,
              onTap: () => Navigator.pop(ctx, _Action.register),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppLayout.cardRadius),
              border: Border.fromBorderSide(AppDivider.side),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  L10n.t(term.paid ? 'incomeActual' : 'depositTermInterest'),
                  style: TextStyles.body13Grey,
                ),
                const SizedBox(height: 6),
                SensitiveText(
                  money(term.amount),
                  style: TextStyles.headline.copyWith(
                    color: term.paid ? AppColors.warning : AppColors.accent,
                  ),
                ),
                const AppDivider(),
                if (term.paid) ...[
                  _line(L10n.t('incomeDate'), _date(term.date)),
                  _line(
                    L10n.t('incomeDestination'),
                    L10n.t(term.capitalized ? 'activityRenew' : 'cash'),
                  ),
                ],
                _line(
                  AssetConfig.fieldPrincipal,
                  money(deposit.principal),
                  sensitive: true,
                ),
                _line(
                  AssetConfig.fieldAnnualRate,
                  CurrencyUtil.formatDecimal(deposit.annualRate, digits: 4),
                  sensitive: true,
                ),
                _line(
                  AssetConfig.fieldDuration,
                  AssetConfig.monthDuration(deposit.durationMonths),
                ),
                _line(AssetConfig.fieldStartDate, _date(deposit.startDate)),
                _line(L10n.t('incomeMaturity'), _date(deposit.endDate)),
                _line(
                  L10n.t('depositMaturityAmount'),
                  money(deposit.principal + term.amount),
                  sensitive: true,
                ),
              ],
            ),
          ),
          if (term.current && demo == null)
            AppSheetAction(
              icon: Icons.notifications_outlined,
              title: L10n.t('reminderTitle'),
              onTap: () => Navigator.pop(ctx, _Action.reminder),
            ),
          if (term.current && onDeposit != null) ...[
            if (demo == null) const AppDivider(height: 1),
            AppSheetAction(
              icon: Icons.savings_outlined,
              title: L10n.t('incomeAsset'),
              onTap: () => Navigator.pop(ctx, _Action.asset),
            ),
          ],
          const SizedBox(height: 8),
          Text(L10n.t('incomeNote'), style: TextStyles.bodySmall),
        ],
      ),
    ),
  );
  if (!context.mounted) return false;
  if (action == _Action.reminder) await showDepositReminder(context, deposit);
  if (action == _Action.asset) onDeposit?.call(deposit.id);
  if (action != _Action.register || !context.mounted) return false;
  final saved = await showAppBottomSheet<bool>(
    context: context,
    builder: (_) => _ReceiptForm(term),
  );
  if (saved == true && context.mounted) CenterToast.saved(context);
  return saved == true;
}

class _ReceiptForm extends StatefulWidget {
  final DepositTerm term;
  const _ReceiptForm(this.term);
  @override
  State<_ReceiptForm> createState() => _ReceiptFormState();
}

class _ReceiptFormState extends State<_ReceiptForm> {
  DepositTerm get term => widget.term;
  late DateTime date = term.date;
  late bool capitalized = term.capitalized;
  late final amount = TextEditingController(
    text: term.paid
        ? term.amount.toString()
        : CurrencyUtil.formatInput(term.amount),
  )..addListener(_changed);
  void _changed() => setState(() {});
  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = CurrencyUtil.parseInput(amount.text);
    final dirty =
        !term.paid ||
        value != term.amount ||
        capitalized != term.capitalized ||
        !DateUtils.isSameDay(term.date, date);
    return AppSheetForm(
      title: L10n.t('incomeRegister'),
      confirmText: AppConfig.btnSave,
      confirmEnabled: dirty && value != null && value >= 0,
      onConfirm: () async {
        final write =
            DemoScope.read(context)?.recordInterest ??
            IcloudStorage.recordInterest;
        await write(term, value!, date, capitalized);
        if (context.mounted) Navigator.pop(context, true);
      },
      fields: [
        Text(L10n.t('incomeDate'), style: TextStyles.body13Grey),
        const SizedBox(height: AppFormSpacing.label),
        InkWell(
          onTap: () async {
            final picked = await showDatePickerDialog(
              context,
              initialDate: date,
              firstDate: term.deposit.startDate,
              lastDate: DateTime.now(),
            );
            if (picked != null && mounted) setState(() => date = picked);
          },
          child: InputDecorator(
            decoration: appInputDecoration(),
            child: Row(
              children: [
                Expanded(child: Text(_date(date), style: TextStyles.inputText)),
                Icon(
                  Icons.calendar_today_outlined,
                  color: AppColors.textSecondary,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppFormSpacing.field),
        AppNumberField(
          controller: amount,
          hintText: '0.00',
          label: '${L10n.t('incomeActual')} · ${term.deposit.currency}',
        ),
        const SizedBox(height: AppFormSpacing.field),
        Text(L10n.t('incomeDestination'), style: TextStyles.body13Grey),
        const SizedBox(height: AppFormSpacing.label),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final v in [false, true])
              FilterPill(
                label: L10n.t(v ? 'activityRenew' : 'cash'),
                selected: capitalized == v,
                onTap: () => setState(() => capitalized = v),
              ),
          ],
        ),
        const SizedBox(height: AppFormSpacing.field),
        Text(L10n.t('incomeNote'), style: TextStyles.bodySmall),
      ],
    );
  }
}
