import 'wallet_bank_cards.dart';
import '../common/app_switch.dart';
import '../common/app_popup_menu.dart';
import '../../config/institution.dart';
import 'institution_picker.dart';
import '../../utils/date_time_util.dart';
import '../common/app_borders.dart';
import '../common/form_change_tracker.dart';
import '../common/app_tap_surface.dart';
import '../common/app_menu_layout.dart';
import '../common/app_menu_selection.dart';
import '../common/change_preview.dart';
import '../common/app_option_tile.dart';
import '../../l10n/l10n.dart';

import 'package:intl/intl.dart';

import '../common/action_sheet.dart';
import '../common/form_sheet.dart';

import 'package:material_ui/material_ui.dart';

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

Future<AssetType?> showAddAssetSheet(BuildContext context) =>
    showAppBottomSheet<AssetType>(
      context: context,
      builder: (context) => AppActionSheet(
        title: AssetConfig.titleAddAsset,
        child: AppOptionList(
          children: [
            for (final option in _assetOptions)
              AppSheetAction(
                icon: option.icon,
                title: option.label,
                onTap: () => Navigator.pop(context, option.type),
              ),
          ],
        ),
      ),
    );

// 余额弹窗（现金、活期存款和公积金共用）

class _BalanceDialog extends StatefulWidget {
  final AssetType assetType;
  final String titleEdit;
  final String titleAdd;
  final String hintName;
  final String defaultCurrency;
  final int assetCount;
  final List<Institution> recent;
  final WalletBankCards? cards;
  final Future<bool> Function(AssetBase)? onSave;
  final AssetBase? asset;

  const _BalanceDialog({
    required this.assetType,
    required this.titleEdit,
    required this.titleAdd,
    required this.hintName,
    required this.defaultCurrency,
    required this.assetCount,
    required this.recent,
    this.cards,
    this.onSave,
    this.asset,
  });

  @override
  State<_BalanceDialog> createState() => _BalanceDialogState();
}

class _BalanceDialogState extends State<_BalanceDialog> {
  final _draftId = DateTime.now().microsecondsSinceEpoch.toString();
  String? institutionId;
  late TextEditingController nameCtrl;
  late TextEditingController balanceCtrl;
  late String currency;

  bool get isEdit => widget.asset != null;

  late final FormChangeTracker _changes;
  List<Object?> get _draft => [
    nameCtrl.text.trim(),
    institutionId,
    widget.cards?.selection,
    CurrencyUtil.parseInput(balanceCtrl.text),
    currency,
  ];
  bool get _canSave =>
      (widget.cards?.valid ?? true) &&
      _changes.hasChanges(_draft) &&
      CurrencyUtil.parseInput(balanceCtrl.text) != null &&
      CurrencyUtil.parseInput(balanceCtrl.text)! >= 0;

  @override
  void initState() {
    super.initState();
    final a = widget.asset;
    institutionId = a?.institutionId;
    widget.cards?.initialize(institutionId, a?.walletCardId);
    nameCtrl = TextEditingController(text: a?.name ?? '');
    balanceCtrl = TextEditingController(
      text: a != null
          ? CurrencyUtil.formatInput((a as dynamic).balance ?? 0)
          : '',
    );
    currency = a?.currency ?? widget.defaultCurrency;
    for (final controller in [nameCtrl, balanceCtrl]) {
      controller.addListener(_refreshPreview);
    }
    _changes = FormChangeTracker(_draft);
  }

  void _refreshPreview() => setState(() {});

  @override
  void dispose() {
    nameCtrl.dispose();
    balanceCtrl.dispose();
    super.dispose();
  }

  AssetBase _buildResult(double balance) {
    final id = widget.asset?.id ?? _draftId;
    switch (widget.assetType) {
      case AssetType.cash:
        return CashAccount(
          id: id,
          sortOrder: widget.asset?.sortOrder ?? widget.assetCount,
          currency: currency,
          name: nameCtrl.text.trim(),
          institutionId: institutionId,
          walletCardId: widget.cards == null
              ? widget.asset?.walletCardId
              : widget.cards!.cardId,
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
          institutionId: institutionId,
          walletCardId: widget.cards == null
              ? widget.asset?.walletCardId
              : widget.cards!.cardId,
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
          institutionId: institutionId,
          walletCardId: widget.cards == null
              ? widget.asset?.walletCardId
              : widget.cards!.cardId,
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
    return AppSheetForm(
      title: isEdit ? widget.titleEdit : widget.titleAdd,
      confirmText: AssetConfig.categorySave,
      confirmEnabled: _canSave,
      onConfirm: () async {
        final balance = CurrencyUtil.parseInput(balanceCtrl.text);
        if (balance == null || balance < 0) {
          CenterToast.error(context, AssetConfig.toastInvalidBalance);
          return;
        }
        final result = _buildResult(balance);
        if (widget.onSave != null && !await widget.onSave!(result)) return;
        await widget.cards?.commit();
        if (context.mounted) Navigator.pop(context, result);
      },
      fields: [
        Text(AssetConfig.fieldName, style: TextStyles.body13Grey),
        const SizedBox(height: AppFormSpacing.label),
        _dialogTextField(nameCtrl, widget.hintName),
        const SizedBox(height: AppFormSpacing.inputField),
        InstitutionField(
          value: institutionId,
          recent: widget.recent,
          onChanged: (value) => setState(() {
            if (value == institutionId) return;
            institutionId = value;
            widget.cards?.selectBank(value);
          }),
        ),
        if (widget.cards case final cards?) cards.field(() => setState(() {})),
        const SizedBox(height: AppFormSpacing.inputField),
        Text(AssetConfig.fieldBalance, style: TextStyles.body13Grey),
        const SizedBox(height: AppFormSpacing.label),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: AppNumberField(controller: balanceCtrl, hintText: '0.00'),
            ),
            const SizedBox(width: AppFormSpacing.inputField),
            _currencySelector(
              context,
              currency,
              (c) => setState(() => currency = c),
            ),
          ],
        ),
        if (widget.asset != null)
          ChangePreview(
            topGap: AppFormSpacing.inputField,
            namespace: 'asset',
            rows: [
              ..._assetIdentityPreview(
                widget.asset!,
                nameCtrl.text,
                currency,
                institutionId,
              ),
              ChangePreviewRow(
                id: 'balance',
                label: AssetConfig.fieldBalance,
                before: changePreviewNumber(
                  (widget.asset as dynamic).balance as double,
                  currency: widget.asset!.currency,
                  digits: 2,
                ),
                after: changePreviewNumber(
                  _previewInput(balanceCtrl, allowZero: true),
                  currency: currency,
                  digits: 2,
                ),
                summary: true,
              ),
            ],
          ),
      ],
    );
  }
}

Future<CashAccount?> showCashAssetDialog(
  BuildContext context, {
  CashAccount? cash,
  required String defaultCurrency,
  required int assetCount,
  List<Institution> recent = const [],
  WalletBankCards? cards,
  Future<bool> Function(AssetBase)? onSave,
}) {
  return showAppBottomSheet<CashAccount>(
    context: context,
    builder: (_) => _BalanceDialog(
      assetType: AssetType.cash,
      titleEdit: AssetConfig.titleEditCash,
      titleAdd: AssetConfig.titleAddCash,
      hintName: AssetConfig.hintCashName,
      defaultCurrency: defaultCurrency,
      assetCount: assetCount,
      recent: recent,
      cards: cards,
      onSave: onSave,
      asset: cash,
    ),
  );
}

Future<CurrentAccount?> showCurrentAssetDialog(
  BuildContext context, {
  CurrentAccount? account,
  required String defaultCurrency,
  required int assetCount,
  List<Institution> recent = const [],
  WalletBankCards? cards,
  Future<bool> Function(AssetBase)? onSave,
}) {
  return showAppBottomSheet<CurrentAccount>(
    context: context,
    builder: (_) => _BalanceDialog(
      assetType: AssetType.current,
      titleEdit: AssetConfig.titleEditCurrent,
      titleAdd: AssetConfig.titleAddCurrent,
      hintName: AssetConfig.hintCurrentName,
      defaultCurrency: defaultCurrency,
      assetCount: assetCount,
      recent: recent,
      cards: cards,
      onSave: onSave,
      asset: account,
    ),
  );
}

Future<ProvidentFundAccount?> showProvidentFundAssetDialog(
  BuildContext context, {
  ProvidentFundAccount? account,
  required String defaultCurrency,
  required int assetCount,
  List<Institution> recent = const [],
  WalletBankCards? cards,
  Future<bool> Function(AssetBase)? onSave,
}) {
  return showAppBottomSheet<ProvidentFundAccount>(
    context: context,
    builder: (_) => _BalanceDialog(
      assetType: AssetType.providentFund,
      titleEdit: AssetConfig.titleEditProvidentFund,
      titleAdd: AssetConfig.titleAddProvidentFund,
      hintName: AssetConfig.hintProvidentFundName,
      defaultCurrency: defaultCurrency,
      assetCount: assetCount,
      recent: recent,
      cards: cards,
      onSave: onSave,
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
  final List<Institution> recent;
  final WalletBankCards? cards;
  final Future<bool> Function(AssetBase)? onSave;

  const _TimeDepositDialog({
    this.td,
    this.rollover = false,
    required this.defaultCurrency,
    required this.assetCount,
    required this.recent,
    this.cards,
    this.onSave,
  });

  @override
  State<_TimeDepositDialog> createState() => _TimeDepositDialogState();
}

class _TimeDepositDialogState extends State<_TimeDepositDialog> {
  final _draftId = DateTime.now().microsecondsSinceEpoch.toString();
  String? institutionId;
  late TextEditingController nameCtrl;
  late TextEditingController principalCtrl;
  late TextEditingController rateCtrl;
  late DateTime startDate;
  late int durationMonths;
  late String currency;
  late bool autoRenew;

  late final FormChangeTracker _changes;
  List<Object?> get _draft => [
    nameCtrl.text.trim(),
    institutionId,
    widget.cards?.selection,
    CurrencyUtil.parseInput(principalCtrl.text),
    CurrencyUtil.parseInput(rateCtrl.text),
    DateUtils.dateOnly(startDate),
    durationMonths,
    currency,
    autoRenew,
  ];
  bool get _canSave =>
      (widget.cards?.valid ?? true) &&
      _changes.hasChanges(_draft) &&
      CurrencyUtil.parseInput(principalCtrl.text) != null &&
      CurrencyUtil.parseInput(principalCtrl.text)! > 0 &&
      CurrencyUtil.parseInput(rateCtrl.text) != null &&
      CurrencyUtil.parseInput(rateCtrl.text)! >= 0;

  @override
  void initState() {
    super.initState();
    final td = widget.td;
    institutionId = td?.institutionId;
    widget.cards?.initialize(institutionId, td?.walletCardId);
    nameCtrl = TextEditingController(text: td?.name ?? '');
    principalCtrl = TextEditingController(
      text: td != null
          ? CurrencyUtil.formatInput(
              widget.rollover ? td.totalValue : td.principal,
            )
          : '',
    );
    rateCtrl = TextEditingController(
      text: td != null ? CurrencyUtil.formatInput(td.annualRate) : '',
    );
    startDate = widget.rollover ? td!.endDate : td?.startDate ?? DateTime.now();
    durationMonths = td?.durationMonths ?? 12;
    autoRenew = td?.autoRenew ?? false;
    currency = td?.currency ?? widget.defaultCurrency;
    for (final controller in [nameCtrl, principalCtrl, rateCtrl]) {
      controller.addListener(_refreshPreview);
    }
    _changes = FormChangeTracker(_draft);
  }

  void _refreshPreview() => setState(() {});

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
    return AppSheetForm(
      title: widget.rollover
          ? AssetConfig.depositRollover
          : isEdit
          ? AssetConfig.titleEditTD
          : AssetConfig.titleAddTD,
      confirmText: AssetConfig.categorySave,
      confirmEnabled: _canSave,
      onConfirm: () async {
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
          id: widget.td?.id ?? _draftId,
          sortOrder: widget.td?.sortOrder ?? widget.assetCount,
          categoryId: widget.td?.categoryId,
          currency: currency,
          name: nameCtrl.text.trim(),
          institutionId: institutionId,
          walletCardId: widget.cards == null
              ? widget.td?.walletCardId
              : widget.cards!.cardId,
          principal: principal,
          annualRate: rate,
          startDate: startDate,
          durationMonths: durationMonths,
          autoRenew: autoRenew,
          createdAt: widget.td?.createdAt ?? DateTime.now(),
          updatedAt: DateTime.now(),
        );
        if (widget.onSave != null && !await widget.onSave!(updated)) return;
        await widget.cards?.commit();
        if (context.mounted) Navigator.pop(context, updated);
      },
      fields: [
        if (widget.rollover) ...[
          Text(AssetConfig.depositRolloverHint, style: TextStyles.body13),
          const SizedBox(height: AppFormSpacing.inputField),
        ],
        _label(AssetConfig.fieldName),
        const SizedBox(height: AppFormSpacing.label),
        _dialogTextField(nameCtrl, AssetConfig.hintTDName),
        const SizedBox(height: AppFormSpacing.inputField),
        InstitutionField(
          value: institutionId,
          recent: widget.recent,
          onChanged: (value) => setState(() {
            if (value == institutionId) return;
            institutionId = value;
            widget.cards?.selectBank(value);
          }),
        ),
        if (widget.cards case final cards?) cards.field(() => setState(() {})),
        const SizedBox(height: AppFormSpacing.inputField),
        LayoutBuilder(
          builder: (context, constraints) {
            // 两行共享辅助列宽；大字体和长译文在列内换行，不改变左右对齐。
            var textWidth = 0.0;
            for (final label in [
              currency,
              for (final months in [1, 3, 6, 12, 24, 36, 60])
                AssetConfig.monthDuration(months),
            ]) {
              final painter = TextPainter(
                text: TextSpan(
                  text: label,
                  style: DefaultTextStyle.of(context).style
                      .merge(TextStyles.inputText),
                ),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                locale: Localizations.maybeLocaleOf(context),
              )..layout();
              if (painter.width > textWidth) textWidth = painter.width;
              painter.dispose();
            }
            // 两侧内边距、箭头、间隙、边框与像素取整余量。
            final auxiliaryWidth =
                (textWidth.ceilToDouble() +
                        24 +
                        20 +
                        4 +
                        2 * AppBorders.width +
                        2)
                    .clamp(0.0, constraints.maxWidth * .45);
            Widget label(String value) => TableCell(
              verticalAlignment: TableCellVerticalAlignment.bottom,
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppFormSpacing.label),
                child: _label(value),
              ),
            );
            return Table(
              columnWidths: {
                0: const FlexColumnWidth(),
                1: const FixedColumnWidth(AppFormSpacing.inputField),
                2: FixedColumnWidth(auxiliaryWidth),
              },
              defaultVerticalAlignment: TableCellVerticalAlignment.top,
              children: [
                TableRow(
                  children: [
                    label(AssetConfig.fieldPrincipal),
                    const SizedBox.shrink(),
                    const SizedBox.shrink(),
                  ],
                ),
                TableRow(
                  children: [
                    AppNumberField(
                      key: const ValueKey('deposit-principal-input'),
                      controller: principalCtrl,
                      hintText: '0.00',
                    ),
                    const SizedBox.shrink(),
                    KeyedSubtree(
                      key: const ValueKey('deposit-currency-control'),
                      child: widget.rollover
                          ? InputDecorator(
                              decoration: appInputDecoration().copyWith(
                                enabled: false,
                              ),
                              child: Text(
                                currency,
                                style: TextStyles.inputText,
                              ),
                            )
                          : _currencySelector(
                              context,
                              currency,
                              (c) => setState(() => currency = c),
                            ),
                    ),
                  ],
                ),
                const TableRow(
                  children: [
                    SizedBox(height: AppFormSpacing.inputField),
                    SizedBox.shrink(),
                    SizedBox.shrink(),
                  ],
                ),
                TableRow(
                  children: [
                    label(AssetConfig.fieldAnnualRate),
                    const SizedBox.shrink(),
                    label(AssetConfig.fieldDuration),
                  ],
                ),
                TableRow(
                  children: [
                    AppNumberField(
                      key: const ValueKey('deposit-rate-input'),
                      controller: rateCtrl,
                      hintText: '2.5',
                    ),
                    const SizedBox.shrink(),
                    KeyedSubtree(
                      key: const ValueKey('deposit-duration-control'),
                      child: _durationSelector(
                        durationMonths,
                        (v) => setState(() => durationMonths = v),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
        const SizedBox(height: AppFormSpacing.inputField),
        _label(AssetConfig.fieldStartDate),
        const SizedBox(height: AppFormSpacing.label),
        _dateButton(startDate, () async {
          final picked = await showDatePickerDialog(
            context,
            initialDate: startDate,
          );
          if (picked != null && mounted) setState(() => startDate = picked);
        }),
        const SizedBox(height: AppFormSpacing.inputField),
        appSwitchTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            AssetConfig.depositAutoRenew,
            style: TextStyles.bodyMedium,
          ),
          subtitle: Text(
            AssetConfig.depositAutoRenewHint,
            style: TextStyles.body13Grey,
          ),
          value: autoRenew,
          onChanged: (value) => setState(() => autoRenew = value),
        ),
        if (widget.td != null)
          ChangePreview(
            topGap: AppFormSpacing.inputField,
            namespace: 'asset',
            rows: [
              ..._assetIdentityPreview(
                widget.td!,
                nameCtrl.text,
                currency,
                institutionId,
              ),
              ChangePreviewRow(
                id: 'rate',
                label: AssetConfig.annualRateLabel,
                before:
                    '${changePreviewNumber(widget.td!.annualRate, digits: 2)}%',
                after: _previewInput(rateCtrl, allowZero: true) == null
                    ? '—'
                    : '${changePreviewNumber(_previewInput(rateCtrl, allowZero: true), digits: 2)}%',
              ),
              ChangePreviewRow(
                id: 'duration',
                label: AssetConfig.fieldDuration,
                before: AssetConfig.monthDuration(widget.td!.durationMonths),
                after: AssetConfig.monthDuration(durationMonths),
                sensitive: false,
              ),
              ChangePreviewRow(
                id: 'date',
                label: AssetConfig.fieldStartDate,
                before: DateFormat.yMd(L10n.intlLocale)
                    .format(widget.td!.startDate),
                after: DateFormat.yMd(L10n.intlLocale).format(startDate),
                sensitive: false,
              ),
              ChangePreviewRow(
                id: 'renew',
                label: AssetConfig.depositAutoRenew,
                before: L10n.t(
                  widget.td!.autoRenew ? 'activityEnabled' : 'activityDisabled',
                ),
                after: L10n.t(
                  autoRenew ? 'activityEnabled' : 'activityDisabled',
                ),
                sensitive: false,
              ),
              ChangePreviewRow(
                id: 'principal',
                label: AssetConfig.fieldPrincipal,
                before: changePreviewNumber(
                  widget.td!.principal,
                  currency: widget.td!.currency,
                  digits: 2,
                ),
                after: changePreviewNumber(
                  _previewInput(principalCtrl),
                  currency: currency,
                  digits: 2,
                ),
              ),
              ChangePreviewRow(
                id: 'total',
                label: AssetConfig.categoryValueDeposit,
                before: changePreviewNumber(
                  widget.td!.totalValue,
                  currency: widget.td!.currency,
                  digits: 2,
                ),
                after: changePreviewNumber(
                  _previewInput(principalCtrl) == null ||
                          _previewInput(rateCtrl, allowZero: true) == null
                      ? null
                      : _previewInput(principalCtrl)! *
                            (1 +
                                _previewInput(rateCtrl, allowZero: true)! /
                                    100 *
                                    durationMonths /
                                    12),
                  currency: currency,
                  digits: 2,
                ),
                summary: true,
              ),
            ],
          ),
      ],
    );
  }
}

Future<TimeDeposit?> showTimeDepositDialog(
  BuildContext context, {
  TimeDeposit? td,
  bool rollover = false,
  required String defaultCurrency,
  required int assetCount,
  List<Institution> recent = const [],
  WalletBankCards? cards,
  Future<bool> Function(AssetBase)? onSave,
}) {
  assert(!rollover || td != null);
  return showAppBottomSheet<TimeDeposit>(
    context: context,
    builder: (_) => _TimeDepositDialog(
      td: td,
      rollover: rollover,
      defaultCurrency: defaultCurrency,
      assetCount: assetCount,
      recent: recent,
      cards: cards,
      onSave: onSave,
    ),
  );
}

// 理财产品弹窗

class _WealthProductDialog extends StatefulWidget {
  final WealthProduct? wp;
  final String defaultCurrency;
  final int assetCount;
  final List<Institution> recent;
  final WalletBankCards? cards;
  final Future<bool> Function(AssetBase)? onSave;

  const _WealthProductDialog({
    this.wp,
    required this.defaultCurrency,
    required this.assetCount,
    required this.recent,
    this.cards,
    this.onSave,
  });

  @override
  State<_WealthProductDialog> createState() => _WealthProductDialogState();
}

class _WealthProductDialogState extends State<_WealthProductDialog> {
  final _draftId = DateTime.now().microsecondsSinceEpoch.toString();
  String? institutionId;
  late TextEditingController nameCtrl;
  late TextEditingController sharesCtrl;
  late TextEditingController navCtrl;
  late String currency;

  late final FormChangeTracker _changes;
  List<Object?> get _draft => [
    nameCtrl.text.trim(),
    institutionId,
    widget.cards?.selection,
    CurrencyUtil.parseInput(sharesCtrl.text),
    CurrencyUtil.parseInput(navCtrl.text),
    currency,
  ];
  bool get _canSave =>
      (widget.cards?.valid ?? true) &&
      _changes.hasChanges(_draft) &&
      CurrencyUtil.parseInput(sharesCtrl.text) != null &&
      CurrencyUtil.parseInput(sharesCtrl.text)! > 0 &&
      CurrencyUtil.parseInput(navCtrl.text) != null &&
      CurrencyUtil.parseInput(navCtrl.text)! > 0 &&
      (CurrencyUtil.parseInput(sharesCtrl.text)! *
              CurrencyUtil.parseInput(navCtrl.text)!)
          .isFinite;

  @override
  void initState() {
    super.initState();
    final wp = widget.wp;
    institutionId = wp?.institutionId;
    widget.cards?.initialize(institutionId, wp?.walletCardId);
    nameCtrl = TextEditingController(text: wp?.name ?? '');
    sharesCtrl = TextEditingController(
      text: wp != null ? CurrencyUtil.formatInput(wp.shares) : '',
    );
    navCtrl = TextEditingController(
      text: wp != null ? CurrencyUtil.formatInput(wp.nav) : '',
    );
    currency = wp?.currency ?? widget.defaultCurrency;
    for (final controller in [nameCtrl, sharesCtrl, navCtrl]) {
      controller.addListener(_refreshPreview);
    }
    _changes = FormChangeTracker(_draft);
  }

  void _refreshPreview() => setState(() {});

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
    return AppSheetForm(
      title: isEdit ? AssetConfig.titleEditWP : AssetConfig.titleAddWP,
      confirmText: AssetConfig.categorySave,
      confirmEnabled: _canSave,
      onConfirm: () async {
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
          id: widget.wp?.id ?? _draftId,
          sortOrder: widget.wp?.sortOrder ?? widget.assetCount,
          currency: currency,
          name: nameCtrl.text.trim(),
          institutionId: institutionId,
          walletCardId: widget.cards == null
              ? widget.wp?.walletCardId
              : widget.cards!.cardId,
          shares: shares,
          nav: nav,
          createdAt: widget.wp?.createdAt ?? DateTime.now(),
          updatedAt: DateTime.now(),
        );
        if (widget.onSave != null && !await widget.onSave!(updated)) return;
        await widget.cards?.commit();
        if (context.mounted) Navigator.pop(context, updated);
      },
      fields: [
        _label(AssetConfig.fieldName),
        const SizedBox(height: AppFormSpacing.label),
        _dialogTextField(nameCtrl, AssetConfig.hintWPName),
        const SizedBox(height: AppFormSpacing.inputField),
        InstitutionField(
          value: institutionId,
          recent: widget.recent,
          onChanged: (value) => setState(() {
            if (value == institutionId) return;
            institutionId = value;
            widget.cards?.selectBank(value);
          }),
        ),
        if (widget.cards case final cards?) cards.field(() => setState(() {})),
        const SizedBox(height: AppFormSpacing.inputField),
        Text(AssetConfig.fieldShares, style: TextStyles.body13Grey),
        const SizedBox(height: AppFormSpacing.label),
        AppNumberField(controller: sharesCtrl, hintText: '0.00'),
        const SizedBox(height: AppFormSpacing.inputField),
        Text(AssetConfig.fieldNav, style: TextStyles.body13Grey),
        const SizedBox(height: AppFormSpacing.label),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: AppNumberField(controller: navCtrl, hintText: '1.00'),
            ),
            const SizedBox(width: AppFormSpacing.inputField),
            _currencySelector(
              context,
              currency,
              (c) => setState(() => currency = c),
            ),
          ],
        ),
        if (widget.wp != null)
          ChangePreview(
            topGap: AppFormSpacing.inputField,
            namespace: 'asset',
            rows: [
              ..._assetIdentityPreview(
                widget.wp!,
                nameCtrl.text,
                currency,
                institutionId,
              ),
              ChangePreviewRow(
                id: 'shares',
                label: AssetConfig.fieldShares,
                before: CurrencyUtil.formatQuantity(widget.wp!.shares),
                after: CurrencyUtil.formatQuantity(_previewInput(sharesCtrl)),
              ),
              ChangePreviewRow(
                id: 'nav',
                label: AssetConfig.fieldNav,
                before: changePreviewNumber(
                  widget.wp!.nav,
                  currency: widget.wp!.currency,
                ),
                after: changePreviewNumber(
                  _previewInput(navCtrl),
                  currency: currency,
                ),
              ),
              ChangePreviewRow(
                id: 'total',
                label: AssetConfig.categoryValueNav,
                before: changePreviewNumber(
                  widget.wp!.totalValue,
                  currency: widget.wp!.currency,
                  digits: 2,
                ),
                after: changePreviewNumber(
                  _previewInput(sharesCtrl) == null ||
                          _previewInput(navCtrl) == null
                      ? null
                      : _previewInput(sharesCtrl)! * _previewInput(navCtrl)!,
                  currency: currency,
                  digits: 2,
                ),
                summary: true,
              ),
            ],
          ),
      ],
    );
  }
}

Future<WealthProduct?> showWealthProductDialog(
  BuildContext context, {
  WealthProduct? wp,
  required String defaultCurrency,
  required int assetCount,
  List<Institution> recent = const [],
  WalletBankCards? cards,
  Future<bool> Function(AssetBase)? onSave,
}) {
  return showAppBottomSheet<WealthProduct>(
    context: context,
    builder: (_) => _WealthProductDialog(
      wp: wp,
      defaultCurrency: defaultCurrency,
      assetCount: assetCount,
      recent: recent,
      cards: cards,
      onSave: onSave,
    ),
  );
}

// 共用表单组件

Widget _label(String text) {
  return Text(text, style: TextStyles.body13Grey);
}

Widget _dialogTextField(TextEditingController ctrl, String hint) {
  return TextField(
    controller: ctrl,
    keyboardType: TextInputType.text,
    style: TextStyles.sectionTitleRegular,
    decoration: appInputDecoration(hintText: hint),
  );
}

Widget _currencySelector(
  BuildContext context,
  String selected,
  ValueChanged<String> onChanged,
) => CompactCurrencySelector(currency: selected, onChanged: onChanged);

Widget _dateButton(DateTime date, VoidCallback onTap) {
  return AppTapSurface(
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.controlBorder,
          width: AppBorders.width,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                AppDateTime.date(date),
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
      return AppTapSurface(
        onTap: () async {
          final RenderBox button = btnCtx.findRenderObject() as RenderBox;
          final result = await showAppMenu<int>(
            context: btnCtx,
            constraints: appFieldMenuConstraints(btnCtx, button.size.width),
            items: options.map((m) {
              final isSel = m == selected;
              return PopupMenuItem<int>(
                value: m,
                height: 48,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: AppMenuSelection(
                  selected: isSel,
                  child: Text(
                    AssetConfig.monthDuration(m),
                    style: TextStyles.subtitle.copyWith(
                      fontWeight: isSel ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ),
              );
            }).toList(),
          );
          if (btnCtx.mounted && result != null) onChanged(result);
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: AppColors.controlBorder,
              width: AppBorders.width,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  AssetConfig.monthDuration(selected),
                  style: TextStyles.inputText,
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

// 编辑预览读取输入快照，不构造或保存资产对象。
List<ChangePreviewRow> _assetIdentityPreview(
  AssetBase original,
  String name,
  String currency,
  String? institutionId,
) => [
  if (original.institutionId != institutionId)
    ChangePreviewRow(
      id: 'institutionId',
      label: L10n.t('institution'),
      before: Institution.label(original.institutionId),
      after: Institution.label(institutionId),
      sensitive: false,
    ),
  ChangePreviewRow(
    id: 'name',
    label: AssetConfig.fieldName,
    before: original.name.trim().isEmpty ? '—' : original.name,
    after: name.trim().isEmpty ? '—' : name.trim(),
    sensitive: false,
  ),
  ChangePreviewRow(
    id: 'currency',
    label: StockConfig.customStockCurrency,
    before: original.currency,
    after: currency,
    sensitive: false,
  ),
];

double? _previewInput(
  TextEditingController controller, {
  bool allowZero = false,
}) {
  final value = CurrencyUtil.parseInput(controller.text);
  return value == null || (allowZero ? value < 0 : value <= 0) ? null : value;
}
