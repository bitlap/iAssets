import '../common/form_sheet.dart';
import 'package:flutter/material.dart';
import '../../models/asset_account.dart';
import '../../utils/currency_util.dart';
import '../common/currency_selector.dart';
import '../../utils/center_toast.dart';
import '../../config/app_config.dart';
import '../common/app_colors.dart';
import '../common/app_number_field.dart';
import '../common/dialog_utils.dart';
import '../common/app_ui.dart';
import 'asset_style.dart';

// 添加资产表单弹窗

class _AssetOption {
  final IconData icon;
  final Color color;
  final String label;
  final AssetType type;

  const _AssetOption(this.icon, this.color, this.label, this.type);
}

List<_AssetOption> get _assetOptions => [
  _AssetOption(
    Icons.payments,
    AppColors.success,
    AssetConfig.cash,
    AssetType.cash,
  ),
  _AssetOption(
    Icons.account_balance,
    AssetStyle.cyan,
    AssetConfig.current,
    AssetType.current,
  ),
  _AssetOption(
    Icons.savings,
    AppColors.warning,
    AssetConfig.timeDeposit,
    AssetType.timeDeposit,
  ),
  _AssetOption(
    Icons.monetization_on,
    AppColors.accent,
    AssetConfig.wealthProduct,
    AssetType.wealthProduct,
  ),
  _AssetOption(
    Icons.home_work,
    AppColors.purple,
    AssetConfig.providentFund,
    AssetType.providentFund,
  ),
];

Future<AssetType?> showAddAssetSheet(BuildContext context) {
  return showModalBottomSheet<AssetType>(
    context: context,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: AppColors.border, width: 0.5)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.separator,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 14),
              Text(AssetConfig.titleAddAsset, style: TextStyles.sectionTitle),
              const SizedBox(height: 12),
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.border, width: 0.5),
                  borderRadius: BorderRadius.circular(14),
                ),
                clipBehavior: Clip.antiAlias,
                child: Material(
                  color: Colors.transparent,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < _assetOptions.length; i++) ...[
                        if (i > 0)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              start: 62,
                            ),
                            child: Divider(
                              thickness: 0.5,
                              height: 1,
                              color: AppColors.border,
                            ),
                          ),
                        _addOption(
                          _assetOptions[i].icon,
                          _assetOptions[i].color,
                          _assetOptions[i].label,
                          onTap: () =>
                              Navigator.pop(ctx, _assetOptions[i].type),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _addOption(
  IconData icon,
  Color color,
  String label, {
  required VoidCallback onTap,
}) {
  return ListTile(
    leading: Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 18, color: color),
    ),
    title: Text(label, style: TextStyles.bodyRegular),
    trailing: Icon(Icons.chevron_right, color: AppColors.textSecondary),
    onTap: onTap,
  );
}

// 余额弹窗（现金、活期存款和公积金共用）

class _BalanceDialog extends StatefulWidget {
  final AssetType assetType;
  final String titleEdit;
  final String titleAdd;
  final String hintName;
  final String defaultCurrency;
  final int assetCount;
  final AssetBase? asset;

  const _BalanceDialog({
    required this.assetType,
    required this.titleEdit,
    required this.titleAdd,
    required this.hintName,
    required this.defaultCurrency,
    required this.assetCount,
    this.asset,
  });

  @override
  State<_BalanceDialog> createState() => _BalanceDialogState();
}

class _BalanceDialogState extends State<_BalanceDialog> {
  late TextEditingController nameCtrl;
  late TextEditingController balanceCtrl;
  late String currency;

  bool get isEdit => widget.asset != null;

  @override
  void initState() {
    super.initState();
    final a = widget.asset;
    nameCtrl = TextEditingController(text: a?.name ?? '');
    balanceCtrl = TextEditingController(
      text: a != null
          ? CurrencyUtil.formatInput((a as dynamic).balance ?? 0)
          : '',
    );
    currency = a?.currency ?? widget.defaultCurrency;
  }

  @override
  void dispose() {
    nameCtrl.dispose();
    balanceCtrl.dispose();
    super.dispose();
  }

  AssetBase _buildResult(double balance) {
    final id =
        widget.asset?.id ?? DateTime.now().millisecondsSinceEpoch.toString();
    switch (widget.assetType) {
      case AssetType.cash:
        return CashAccount(
          id: id,
          sortOrder: widget.asset?.sortOrder ?? widget.assetCount,
          currency: currency,
          name: nameCtrl.text.trim(),
          balance: balance,
          createdAt: widget.asset?.createdAt ?? DateTime.now(),
          updatedAt: DateTime.now(),
        );
      case AssetType.current:
        return CurrentAccount(
          id: id,
          sortOrder: widget.asset?.sortOrder ?? widget.assetCount,
          currency: currency,
          name: nameCtrl.text.trim(),
          balance: balance,
          createdAt: widget.asset?.createdAt ?? DateTime.now(),
          updatedAt: DateTime.now(),
        );
      case AssetType.providentFund:
        return ProvidentFundAccount(
          id: id,
          sortOrder: widget.asset?.sortOrder ?? widget.assetCount,
          currency: currency,
          name: nameCtrl.text.trim(),
          balance: balance,
          createdAt: widget.asset?.createdAt ?? DateTime.now(),
          updatedAt: DateTime.now(),
        );
      default:
        throw ArgumentError('Unsupported asset type: ${widget.assetType}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return dialogFrame(
      context: context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Text(
              isEdit ? widget.titleEdit : widget.titleAdd,
              style: TextStyles.dialogTitle,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            AssetConfig.fieldName,
            style: TextStyles.body13.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: AppFormSpacing.label),
          _dialogTextField(nameCtrl, widget.hintName),
          const SizedBox(height: AppFormSpacing.field),
          Text(
            AssetConfig.fieldBalance,
            style: TextStyles.body13.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: AppFormSpacing.label),
          Row(
            children: [
              Expanded(
                child: AppNumberField(
                  controller: balanceCtrl,
                  hintText: '0.00',
                ),
              ),
              const SizedBox(width: 8),
              _currencySelector(
                context,
                currency,
                (c) => setState(() => currency = c),
              ),
            ],
          ),
          const SizedBox(height: AppFormSpacing.section),
          actionButtonRow(
            onCancel: () => Navigator.pop(context),
            onConfirm: () {
              final balance = CurrencyUtil.parseInput(balanceCtrl.text);
              if (balance == null || balance < 0) {
                CenterToast.error(context, AssetConfig.toastInvalidBalance);
                return;
              }
              Navigator.pop(context, _buildResult(balance));
            },
            confirmText: isEdit ? AppConfig.btnClose : AppConfig.btnAdd,
            confirmGradient: const LinearGradient(
              colors: [AppColors.blueDark, AppColors.blueAccent],
            ),
          ),
        ],
      ),
    );
  }
}

Future<CashAccount?> showCashAssetDialog(
  BuildContext context, {
  CashAccount? cash,
  required String defaultCurrency,
  required int assetCount,
}) {
  return showDialog<CashAccount>(
    context: context,
    builder: (_) => _BalanceDialog(
      assetType: AssetType.cash,
      titleEdit: AssetConfig.titleEditCash,
      titleAdd: AssetConfig.titleAddCash,
      hintName: AssetConfig.hintCashName,
      defaultCurrency: defaultCurrency,
      assetCount: assetCount,
      asset: cash,
    ),
  );
}

Future<CurrentAccount?> showCurrentAssetDialog(
  BuildContext context, {
  CurrentAccount? account,
  required String defaultCurrency,
  required int assetCount,
}) {
  return showDialog<CurrentAccount>(
    context: context,
    builder: (_) => _BalanceDialog(
      assetType: AssetType.current,
      titleEdit: AssetConfig.titleEditCurrent,
      titleAdd: AssetConfig.titleAddCurrent,
      hintName: AssetConfig.hintCurrentName,
      defaultCurrency: defaultCurrency,
      assetCount: assetCount,
      asset: account,
    ),
  );
}

Future<ProvidentFundAccount?> showProvidentFundAssetDialog(
  BuildContext context, {
  ProvidentFundAccount? account,
  required String defaultCurrency,
  required int assetCount,
}) {
  return showDialog<ProvidentFundAccount>(
    context: context,
    builder: (_) => _BalanceDialog(
      assetType: AssetType.providentFund,
      titleEdit: AssetConfig.titleEditProvidentFund,
      titleAdd: AssetConfig.titleAddProvidentFund,
      hintName: AssetConfig.hintProvidentFundName,
      defaultCurrency: defaultCurrency,
      assetCount: assetCount,
      asset: account,
    ),
  );
}

// 定期存款弹窗

class _TimeDepositDialog extends StatefulWidget {
  final TimeDeposit? td;
  final bool rollover;
  final String defaultCurrency;
  final int assetCount;

  const _TimeDepositDialog({
    this.td,
    this.rollover = false,
    required this.defaultCurrency,
    required this.assetCount,
  });

  @override
  State<_TimeDepositDialog> createState() => _TimeDepositDialogState();
}

class _TimeDepositDialogState extends State<_TimeDepositDialog> {
  late TextEditingController nameCtrl;
  late TextEditingController principalCtrl;
  late TextEditingController rateCtrl;
  late DateTime startDate;
  late int durationMonths;
  late String currency;
  late bool autoRenew;

  @override
  void initState() {
    super.initState();
    final td = widget.td;
    nameCtrl = TextEditingController(text: td?.name ?? '');
    principalCtrl = TextEditingController(
      text: td != null
          ? CurrencyUtil.formatInput(
              widget.rollover ? td.totalValue : td.principal,
            )
          : '',
    );
    rateCtrl = TextEditingController(
      text: td != null ? td.annualRate.toString() : '',
    );
    startDate = widget.rollover ? td!.endDate : td?.startDate ?? DateTime.now();
    durationMonths = td?.durationMonths ?? 12;
    autoRenew = td?.autoRenew ?? false;
    currency = td?.currency ?? widget.defaultCurrency;
  }

  @override
  void dispose() {
    nameCtrl.dispose();
    principalCtrl.dispose();
    rateCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.td != null;
    return dialogFrame(
      context: context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Text(
              widget.rollover
                  ? AssetConfig.depositRollover
                  : isEdit
                  ? AssetConfig.titleEditTD
                  : AssetConfig.titleAddTD,
              style: TextStyles.dialogTitle,
            ),
          ),
          const SizedBox(height: 16),
          if (widget.rollover) ...[
            Text(AssetConfig.depositRolloverHint, style: TextStyles.body13),
            const SizedBox(height: AppFormSpacing.field),
          ],
          _label(AssetConfig.fieldName),
          const SizedBox(height: AppFormSpacing.label),
          _dialogTextField(nameCtrl, AssetConfig.hintTDName),
          const SizedBox(height: AppFormSpacing.field),
          Text(
            AssetConfig.fieldPrincipal,
            style: TextStyles.body13.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: AppFormSpacing.label),
          Row(
            children: [
              Expanded(
                child: AppNumberField(
                  controller: principalCtrl,
                  hintText: '0.00',
                ),
              ),
              const SizedBox(width: 8),
              if (widget.rollover)
                Text(currency, style: TextStyles.body13)
              else
                _currencySelector(
                  context,
                  currency,
                  (c) => setState(() => currency = c),
                ),
            ],
          ),
          const SizedBox(height: AppFormSpacing.field),
          LayoutBuilder(
            builder: (context, constraints) {
              final rateField = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _label(AssetConfig.fieldAnnualRate),
                  const SizedBox(height: AppFormSpacing.label),
                  AppNumberField(controller: rateCtrl, hintText: '2.5'),
                ],
              );
              final durationField = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _label(AssetConfig.fieldDuration),
                  const SizedBox(height: AppFormSpacing.label),
                  _durationSelector(
                    durationMonths,
                    (v) => setState(() => durationMonths = v),
                  ),
                ],
              );
              if (constraints.maxWidth < 180 ||
                  MediaQuery.textScalerOf(context).scale(1) > 1.2) {
                return Column(
                  children: [
                    rateField,
                    const SizedBox(height: AppFormSpacing.field),
                    durationField,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: rateField),
                  const SizedBox(width: 12),
                  Expanded(child: durationField),
                ],
              );
            },
          ),
          const SizedBox(height: AppFormSpacing.field),
          _label(AssetConfig.fieldStartDate),
          const SizedBox(height: AppFormSpacing.label),
          _dateButton(startDate, () async {
            final picked = await showDatePickerDialog(
              context,
              initialDate: startDate,
            );
            if (picked != null && mounted) setState(() => startDate = picked);
          }),
          const SizedBox(height: AppFormSpacing.field),
          SwitchListTile(
            activeTrackColor: AppColors.accent.withValues(alpha: .6),
            activeThumbColor: AppColors.accent,
            inactiveThumbColor: AppColors.switchInactiveThumb,
            inactiveTrackColor: AppColors.switchInactiveTrack,
            contentPadding: EdgeInsets.zero,
            title: Text(AssetConfig.depositAutoRenew, style: TextStyles.body13),
            subtitle: Text(
              AssetConfig.depositAutoRenewHint,
              style: TextStyles.caption,
            ),
            value: autoRenew,
            onChanged: (value) => setState(() => autoRenew = value),
          ),
          const SizedBox(height: 16),
          actionButtonRow(
            onCancel: () => Navigator.pop(context),
            onConfirm: () {
              final principal = CurrencyUtil.parseInput(principalCtrl.text);
              final rate = CurrencyUtil.parseInput(rateCtrl.text);
              if (principal == null || principal <= 0) {
                CenterToast.error(context, AssetConfig.toastInvalidPrincipal);
                return;
              }
              if (rate == null || rate < 0) {
                CenterToast.error(context, AssetConfig.toastInvalidRate);
                return;
              }
              final updated = TimeDeposit(
                id:
                    widget.td?.id ??
                    DateTime.now().millisecondsSinceEpoch.toString(),
                sortOrder: widget.td?.sortOrder ?? widget.assetCount,
                categoryId: widget.td?.categoryId,
                currency: currency,
                name: nameCtrl.text.trim(),
                principal: principal,
                annualRate: rate,
                startDate: startDate,
                durationMonths: durationMonths,
                autoRenew: autoRenew,
                createdAt: widget.td?.createdAt ?? DateTime.now(),
                updatedAt: DateTime.now(),
              );
              Navigator.pop(context, updated);
            },
            confirmText: widget.rollover
                ? AssetConfig.depositRollover
                : isEdit
                ? AppConfig.btnClose
                : AppConfig.btnAdd,
            confirmGradient: const LinearGradient(
              colors: [AppColors.blueDark, AppColors.blueAccent],
            ),
          ),
        ],
      ),
    );
  }
}

Future<TimeDeposit?> showTimeDepositDialog(
  BuildContext context, {
  TimeDeposit? td,
  bool rollover = false,
  required String defaultCurrency,
  required int assetCount,
}) {
  assert(!rollover || td != null);
  return showDialog<TimeDeposit>(
    context: context,
    builder: (_) => _TimeDepositDialog(
      td: td,
      rollover: rollover,
      defaultCurrency: defaultCurrency,
      assetCount: assetCount,
    ),
  );
}

// 理财产品弹窗

class _WealthProductDialog extends StatefulWidget {
  final WealthProduct? wp;
  final String defaultCurrency;
  final int assetCount;

  const _WealthProductDialog({
    this.wp,
    required this.defaultCurrency,
    required this.assetCount,
  });

  @override
  State<_WealthProductDialog> createState() => _WealthProductDialogState();
}

class _WealthProductDialogState extends State<_WealthProductDialog> {
  late TextEditingController nameCtrl;
  late TextEditingController sharesCtrl;
  late TextEditingController navCtrl;
  late String currency;

  @override
  void initState() {
    super.initState();
    final wp = widget.wp;
    nameCtrl = TextEditingController(text: wp?.name ?? '');
    sharesCtrl = TextEditingController(
      text: wp != null ? CurrencyUtil.formatInput(wp.shares) : '',
    );
    navCtrl = TextEditingController(
      text: wp != null ? CurrencyUtil.formatInput(wp.nav) : '',
    );
    currency = wp?.currency ?? widget.defaultCurrency;
  }

  @override
  void dispose() {
    nameCtrl.dispose();
    sharesCtrl.dispose();
    navCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.wp != null;
    return dialogFrame(
      context: context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Text(
              isEdit ? AssetConfig.titleEditWP : AssetConfig.titleAddWP,
              style: TextStyles.dialogTitle,
            ),
          ),
          const SizedBox(height: 16),
          _label(AssetConfig.fieldName),
          const SizedBox(height: AppFormSpacing.label),
          _dialogTextField(nameCtrl, AssetConfig.hintWPName),
          const SizedBox(height: AppFormSpacing.field),
          Text(
            AssetConfig.fieldShares,
            style: TextStyles.body13.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: AppFormSpacing.label),
          AppNumberField(controller: sharesCtrl, hintText: '0.00'),
          const SizedBox(height: AppFormSpacing.field),
          Text(
            AssetConfig.fieldNav,
            style: TextStyles.body13.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: AppFormSpacing.label),
          Row(
            children: [
              Expanded(
                child: AppNumberField(controller: navCtrl, hintText: '1.0000'),
              ),
              const SizedBox(width: 8),
              _currencySelector(
                context,
                currency,
                (c) => setState(() => currency = c),
              ),
            ],
          ),
          const SizedBox(height: AppFormSpacing.section),
          actionButtonRow(
            onCancel: () => Navigator.pop(context),
            onConfirm: () {
              final shares = CurrencyUtil.parseInput(sharesCtrl.text);
              final nav = CurrencyUtil.parseInput(navCtrl.text);
              if (shares == null || shares <= 0) {
                CenterToast.error(context, AssetConfig.toastInvalidShares);
                return;
              }
              if (nav == null || nav <= 0) {
                CenterToast.error(context, AssetConfig.toastInvalidNav);
                return;
              }
              final updated = WealthProduct(
                id:
                    widget.wp?.id ??
                    DateTime.now().millisecondsSinceEpoch.toString(),
                sortOrder: widget.wp?.sortOrder ?? widget.assetCount,
                currency: currency,
                name: nameCtrl.text.trim(),
                shares: shares,
                nav: nav,
                createdAt: widget.wp?.createdAt ?? DateTime.now(),
                updatedAt: DateTime.now(),
              );
              Navigator.pop(context, updated);
            },
            confirmText: isEdit ? AppConfig.btnClose : AppConfig.btnAdd,
            confirmGradient: const LinearGradient(
              colors: [AppColors.blueDark, AppColors.blueAccent],
            ),
          ),
        ],
      ),
    );
  }
}

Future<WealthProduct?> showWealthProductDialog(
  BuildContext context, {
  WealthProduct? wp,
  required String defaultCurrency,
  required int assetCount,
}) {
  return showDialog<WealthProduct>(
    context: context,
    builder: (_) => _WealthProductDialog(
      wp: wp,
      defaultCurrency: defaultCurrency,
      assetCount: assetCount,
    ),
  );
}

// 共用表单组件

Widget _label(String text) {
  return Text(
    text,
    style: TextStyles.body13.copyWith(color: AppColors.textSecondary),
  );
}

Widget _dialogTextField(TextEditingController ctrl, String hint) {
  return TextField(
    controller: ctrl,
    keyboardType: TextInputType.text,
    style: TextStyles.sectionTitleRegular,
    decoration: InputDecoration(
      hintText: hint,
      hintStyle: TextStyles.hintText.copyWith(
        fontSize: 13,
        color: AppColors.textTertiary,
      ),
      filled: true,
      fillColor: AppColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.textTertiary),
      ),
    ),
  );
}

Widget _currencySelector(
  BuildContext context,
  String selected,
  ValueChanged<String> onChanged,
) => CompactCurrencySelector(currency: selected, onChanged: onChanged);

Widget _dateButton(DateTime date, VoidCallback onTap) {
  return GestureDetector(
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
                style: TextStyles.subtitleRegular,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.calendar_today, size: 16, color: AppColors.textTertiary),
        ],
      ),
    ),
  );
}

Widget _durationSelector(int selected, ValueChanged<int> onChanged) {
  const options = [1, 3, 6, 12, 24, 36, 60];
  return Builder(
    builder: (btnCtx) {
      return GestureDetector(
        onTap: () async {
          final RenderBox button = btnCtx.findRenderObject() as RenderBox;
          final overlay =
              Overlay.of(btnCtx).context.findRenderObject() as RenderBox;
          final result = await showMenu<int>(
            context: btnCtx,
            position: RelativeRect.fromRect(
              button.localToGlobal(Offset.zero, ancestor: overlay) &
                  button.size,
              Offset.zero & overlay.size,
            ),
            color: AppColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: AppColors.border),
            ),
            constraints: const BoxConstraints(maxHeight: 300),
            items: options.map((m) {
              final isSel = m == selected;
              return PopupMenuItem<int>(
                value: m,
                height: 36,
                child: Row(
                  children: [
                    SizedBox(
                      width: 16,
                      child: isSel
                          ? Icon(
                              Icons.check,
                              color: AppColors.textPrimary,
                              size: 16,
                            )
                          : null,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      AssetConfig.durationMonths.replaceAll('{m}', '$m'),
                      style: TextStyles.subtitle.copyWith(
                        fontWeight: isSel ? FontWeight.w600 : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          );
          if (result != null) onChanged(result);
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  AssetConfig.durationMonths.replaceAll('{m}', '$selected'),
                  style: TextStyles.subtitleRegular,
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.expand_more, color: AppColors.textSecondary, size: 20),
            ],
          ),
        ),
      );
    },
  );
}
