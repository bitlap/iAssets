import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../../models/asset_account.dart';
import '../../models/asset_movement.dart';
import '../../utils/asset_calculator.dart';
import '../../utils/currency_util.dart';
import '../common/app_colors.dart';
import '../common/app_filter_dropdown.dart';
import '../common/app_number_field.dart';
import '../common/sheet_mode_swipe.dart';
import '../common/app_ui.dart';
import '../common/detail_panel.dart';
import '../common/dialog_utils.dart';
import '../common/floating_bottom_bar.dart';
import '../common/form_sheet.dart';
import '../common/sensitive_text.dart';

String assetMovementLabel(AssetMovementKind kind) => switch (kind) {
  AssetMovementKind.increase => L10n.t('movementIncrease'),
  AssetMovementKind.decrease => L10n.t('movementDecrease'),
  AssetMovementKind.transfer => L10n.t('movementTransfer'),
};

String _problem(AssetMovementProblem error) => switch (error) {
  AssetMovementProblem.invalidAmount => L10n.t('movementInvalidAmount'),
  AssetMovementProblem.unavailable => L10n.t('movementUnavailable'),
  AssetMovementProblem.insufficient => L10n.t('movementInsufficient'),
};

class AssetMovementSheet extends StatefulWidget {
  const AssetMovementSheet({
    super.key,
    required this.initialAsset,
    required this.assets,
    required this.assetName,
    required this.onSave,
    required this.onClose,
    this.embedded = false,
  });

  final AssetBase initialAsset;
  final List<AssetBase> assets;
  final String Function(AssetBase) assetName;
  final Future<void> Function(AssetMovement) onSave;
  final VoidCallback onClose;
  final bool embedded;

  @override
  State<AssetMovementSheet> createState() => _AssetMovementSheetState();
}

typedef _MovementState = ({
  AssetMovement? movement,
  AssetMovementResult? preview,
  String? error,
});

class _AssetMovementSheetState extends State<AssetMovementSheet>
    with SheetModeSwipe<AssetMovementSheet, AssetMovementKind> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  late AssetBase _source = widget.initialAsset;
  AssetBase? _target;
  late AssetMovementKind _kind = _targets.isEmpty
      ? AssetMovementKind.increase
      : AssetMovementKind.transfer;
  bool _saving = false;
  String? _saveError;

  List<AssetBase> get _accounts =>
      widget.assets.where(AssetMovement.supports).toList();

  List<AssetBase> get _targets => [
    for (final asset in _accounts)
      if (asset.id != _source.id && AssetMovement.sameCurrency(asset, _source))
        asset,
  ];

  @override
  void initState() {
    super.initState();
    _target = _targets.firstOrNull;
    _amount.addListener(_changed);
    _note.addListener(_changed);
  }

  void _changed() => setState(() => _saveError = null);

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  List<AssetMovementKind> get modes => AssetMovementKind.values;
  @override
  AssetMovementKind get selectedMode => _kind;
  @override
  bool get modeLocked => _saving;
  @override
  bool get dragFollowsSelection => true;
  @override
  String get modeKeyPrefix => 'movement';
  @override
  String modeLabel(AssetMovementKind mode) => assetMovementLabel(mode);
  @override
  void changeMode(AssetMovementKind mode) => setState(() {
    _kind = mode;
    _saveError = null;
  });

  void _selectSource(String? id) {
    if (id == null) return;
    setState(() {
      _source = _accounts.firstWhere((asset) => asset.id == id);
      if (!_targets.any((asset) => asset.id == _target?.id)) {
        _target = _targets.firstOrNull;
      }
      _saveError = null;
    });
  }

  Future<void> _submit(AssetMovement movement) async {
    if (_saving || modeInMotion || movement.kind != _kind) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.onSave(movement);
      if (mounted) widget.onClose();
    } on AssetMovementProblem catch (error) {
      if (mounted) setState(() => _saveError = _problem(error));
    } catch (_) {
      if (mounted) setState(() => _saveError = AssetConfig.assetSaveFailed);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _account({
    required String label,
    required String keyName,
    required AssetBase? value,
    required List<AssetBase> options,
    required ValueChanged<String?> onChanged,
  }) => AppFormFieldGroup(
    label: label,
    helper: options.isEmpty ? L10n.t('movementNoDestination') : null,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppFormSpacing.label,
      children: [
        AppFilterDropdown<String>(
          key: ValueKey(keyName),
          value: value?.id,
          style: TextStyles.inputText,
          wrapSelectedLabel: true,
          items: [
            if (options.isEmpty)
              const DropdownMenuItem<String>(child: Text('—')),
            for (final account in options)
              DropdownMenuItem(
                value: account.id,
                child: Text(widget.assetName(account)),
              ),
          ],
          onChanged: onChanged,
        ),
        if (value != null)
          SensitiveText(
            '\u202A${CurrencyUtil.formatMoney(AssetMovement.recordedValue(value), value.currency)}\u202C',
            style: TextStyles.caption,
          ),
      ],
    ),
  );

  Widget _previewLine(AssetBase before, AssetBase after) => Row(
    spacing: AppFormSpacing.label,
    children: [
      Expanded(
        child: Text(widget.assetName(after), style: TextStyles.body13Grey),
      ),
      Expanded(
        flex: 2,
        child: SensitiveText(
          '${CurrencyUtil.formatMoney(AssetMovement.recordedValue(before), before.currency)} '
          '${L10n.isRtl ? '←' : '→'} '
          '${CurrencyUtil.formatMoney(AssetMovement.recordedValue(after), after.currency)}',
          style: TextStyles.body13Bold,
          textAlign: TextAlign.end,
          softWrap: true,
        ),
      ),
    ],
  );

  Widget _preview(AssetMovementResult result) {
    double value(AssetBase a) => AssetCalculator.getAssetValue(a, a.currency);
    Decimal decimal(double a) => Decimal.parse(a.toString());
    var difference =
        decimal(value(result.after)) - decimal(value(result.before));
    if (result.destinationAfter case final target?) {
      difference +=
          decimal(value(target)) - decimal(value(result.destinationBefore!));
    }
    final rounded = difference.round(scale: 2);
    final delta = CurrencyUtil.formatMoney(
      rounded.toDouble(),
      _source.currency,
    );
    return DetailPanel(
      key: const ValueKey('movement-preview'),
      children: [
        Text(L10n.t('movementPreview'), style: TextStyles.subtitle),
        if (rounded == Decimal.zero)
          Text(L10n.t('movementUnchanged'), style: TextStyles.body13Grey)
        else
          SensitiveText(
            '${L10n.t('assetTotalAssets')} ${rounded > Decimal.zero ? '+' : ''}$delta',
            style: TextStyles.body13Grey,
          ),
        const AppDivider(),
        _previewLine(result.before, result.after),
        if (result.destinationAfter case final target?)
          _previewLine(result.destinationBefore!, target),
      ],
    );
  }

  _MovementState _stateFor(AssetMovementKind mode) {
    final transferring = mode == AssetMovementKind.transfer;
    final amount = AssetMovement.parseAmount(_amount.text);
    final movement = amount == null || (transferring && _target == null)
        ? null
        : AssetMovement(
            kind: mode,
            source: _source,
            destination: transferring ? _target : null,
            amount: amount,
            note: _note.text,
          );
    AssetMovementResult? preview;
    var error = mode == _kind ? _saveError : null;
    if (movement != null) {
      try {
        preview = movement.apply(widget.assets, time: DateTime.now());
      } on AssetMovementProblem catch (problem) {
        error ??= _problem(problem);
      }
    } else if (_amount.text.trim().isNotEmpty && amount == null) {
      error ??= L10n.t('movementInvalidAmount');
    }
    return (movement: movement, preview: preview, error: error);
  }

  Widget _form(AssetMovementKind mode, _MovementState state) {
    final transferring = mode == AssetMovementKind.transfer;
    final (:preview, :error, movement: _) = state;
    final source = _account(
      label: transferring ? L10n.t('movementSource') : L10n.t('tabAsset'),
      keyName: 'movement-source',
      value: _source,
      options: _accounts,
      onChanged: _selectSource,
    );
    final target = _account(
      label: L10n.t('movementDestination'),
      keyName: 'movement-destination',
      value: _target,
      options: _targets,
      onChanged: (id) => setState(() {
        _target = _targets.where((a) => a.id == id).firstOrNull;
        _saveError = null;
      }),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppFormSpacing.inputField,
      children: [
        if (!transferring)
          source
        else
          LayoutBuilder(
            builder: (context, box) =>
                box.maxWidth < MediaQuery.textScalerOf(context).scale(310)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppFormSpacing.inputField,
                    children: [source, target],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppFormSpacing.inputField,
                    children: [
                      Expanded(child: source),
                      Expanded(child: target),
                    ],
                  ),
          ),
        swipeField(
          AppNumberField(
            key: const ValueKey('movement-amount'),
            controller: _amount,
            label: '${L10n.t('feeAmountLabel')} · ${_source.currency}',
            hintText: '0.00',
          ),
        ),
        AppFormFieldGroup(
          label: L10n.t('movementNote'),
          child: swipeField(
            TextField(
              key: const ValueKey('movement-note'),
              controller: _note,
              maxLength: 500,
              style: TextStyles.inputText,
              decoration: appInputDecoration().copyWith(counterText: ''),
            ),
          ),
        ),
        if (preview != null) _preview(preview),
        if (error != null)
          Text(
            error,
            style: TextStyles.body13.copyWith(color: AppColors.danger),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = _stateFor(_kind);
    final body = AppSheetBody(
      footer: confirmButton(
        onTap: _saving || current.preview == null
            ? null
            : () => _submit(current.movement!),
        loading: _saving,
        autoLoading: false,
        text: AppConfig.btnSave,
        bgColor: AppColors.primaryButton,
        key: const ValueKey('movement-save'),
      ),
      child: AbsorbPointer(
        absorbing: _saving,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppFormSpacing.inputField,
          children: [
            modeTabs(),
            modePages(
              (mode) => _form(mode, mode == _kind ? current : _stateFor(mode)),
            ),
          ],
        ),
      ),
    );
    if (!widget.embedded) {
      return withModeSwipe(
        PopScope(
          canPop: !_saving,
          child: AppFormSheet(
            title: L10n.t('movementTitle'),
            onClose: _saving ? null : widget.onClose,
            child: body,
          ),
        ),
      );
    }
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final inset = FloatingBottomBar.contentInset(context);
    final panel = Material(
      color: AppColors.surface,
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard > inset ? keyboard : inset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppFormSpacing.inset,
              ),
              child: Row(
                spacing: AppFormSpacing.label,
                children: [
                  AbsorbPointer(
                    absorbing: _saving,
                    child: BackButton(
                      color: AppColors.headerAction,
                      onPressed: widget.onClose,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      L10n.t('movementTitle'),
                      style: TextStyles.sectionTitle,
                    ),
                  ),
                ],
              ),
            ),
            const AppDivider(height: 1),
            Expanded(child: body),
          ],
        ),
      ),
    );
    return withModeSwipe(panel);
  }
}
