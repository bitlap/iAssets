import 'package:decimal/decimal.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../../models/asset_account.dart';
import '../../models/asset_movement.dart';
import '../../utils/asset_calculator.dart';
import '../../utils/currency_util.dart';
import '../common/app_action_button.dart';
import '../common/app_button_style.dart';
import '../common/app_colors.dart';
import '../common/app_filter_dropdown.dart';
import '../common/app_number_field.dart';
import '../common/app_sliding_tab_track.dart';
import '../common/app_tap_surface.dart';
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

class _AssetMovementSheetState extends State<AssetMovementSheet>
    with SingleTickerProviderStateMixin {
  static const _minSwipeDistance = 36.0;

  final _modeTrackKey = GlobalKey();
  late final AnimationController _modePosition;
  ({double startX, double startPage, double tabWidth, double direction})?
  _modeDrag;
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
    _modePosition = AnimationController(
      vsync: this,
      upperBound: AssetMovementKind.values.length - 1.0,
      value: _kind.index.toDouble(),
    );
    _amount.addListener(_changed);
    _note.addListener(_changed);
  }

  void _changed() => setState(() => _saveError = null);

  @override
  void dispose() {
    _modePosition.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _selectKind(AssetMovementKind kind, {bool feedback = false}) {
    if (!_saving && kind != _kind) {
      if (feedback) appSelectionFeedback();
      setState(() {
        _kind = kind;
        _saveError = null;
      });
    }
    _modePosition.animateTo(
      _kind.index.toDouble(),
      duration: AppButtonStyle.duration(
        context,
        AppSlidingTabTrack.animationMilliseconds,
      ),
      curve: Curves.easeOutCubic,
    );
  }

  void _startModeSwipe(DragStartDetails details) {
    final track = _modeTrackKey.currentContext?.findRenderObject();
    if (_saving || track is! RenderBox || !track.hasSize) return;
    final width = track.size.width - 2 * AppSlidingTabTrack.inset;
    if (width <= 0) return;
    final onTrack = track.size.contains(
      track.globalToLocal(details.globalPosition),
    );
    final ltr = Directionality.of(context) == TextDirection.ltr;
    _modePosition.stop();
    _modeDrag = (
      startX: details.globalPosition.dx,
      startPage: _modePosition.value,
      tabWidth: width / AssetMovementKind.values.length,
      // 拖动滑块时跟手，表单正文仍按翻页方向切换。
      direction: onTrack == ltr ? 1.0 : -1.0,
    );
  }

  void _updateModeSwipe(DragUpdateDetails details) {
    final drag = _modeDrag;
    if (drag == null || _saving) return;
    final delta = (details.globalPosition.dx - drag.startX) * drag.direction;
    _modePosition.value = drag.startPage + (delta / drag.tabWidth).clamp(-1, 1);
  }

  void _finishModeSwipe(DragEndDetails details) {
    final drag = _modeDrag;
    _modeDrag = null;
    if (drag == null) return;
    final distance = (details.globalPosition.dx - drag.startX) * drag.direction;
    final modes = AssetMovementKind.values;
    final step = distance.abs() < _minSwipeDistance ? 0 : distance.sign.toInt();
    final index = (_kind.index + step).clamp(0, modes.length - 1);
    _selectKind(modes[index]);
  }

  void _cancelModeSwipe() {
    if (_modeDrag == null) return;
    _modeDrag = null;
    _selectKind(_kind);
  }

  Widget _withModeSwipe(Widget child) => Listener(
    // Flutter 将已识别拖动的指针取消交给 onHorizontalDragEnd。
    onPointerCancel: (_) => _cancelModeSwipe(),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      dragStartBehavior: DragStartBehavior.down,
      // 表单内的横划由这里处理，到第一项或最后一项也不翻动外层的应用分页。
      onHorizontalDragStart: _startModeSwipe,
      onHorizontalDragUpdate: _updateModeSwipe,
      onHorizontalDragEnd: _finishModeSwipe,
      onHorizontalDragCancel: _cancelModeSwipe,
      child: child,
    ),
  );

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
    if (_saving) return;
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

  @override
  Widget build(BuildContext context) {
    final transferring = _kind == AssetMovementKind.transfer;
    final amount = AssetMovement.parseAmount(_amount.text);
    final movement = amount == null || (transferring && _target == null)
        ? null
        : AssetMovement(
            kind: _kind,
            source: _source,
            destination: transferring ? _target : null,
            amount: amount,
            note: _note.text,
          );
    AssetMovementResult? preview;
    var error = _saveError;
    if (movement != null) {
      try {
        preview = movement.apply(widget.assets, time: DateTime.now());
      } on AssetMovementProblem catch (problem) {
        error ??= _problem(problem);
      }
    } else if (_amount.text.trim().isNotEmpty && amount == null) {
      error ??= L10n.t('movementInvalidAmount');
    }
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
    final body = AppSheetBody(
      footer: confirmButton(
        onTap: _saving || preview == null ? null : () => _submit(movement!),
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
            _MovementModeTabs(
              trackKey: _modeTrackKey,
              position: _modePosition,
              selected: _kind,
              onSelected: (kind) => _selectKind(kind, feedback: true),
            ),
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
            AppNumberField(
              key: const ValueKey('movement-amount'),
              controller: _amount,
              label: '${L10n.t('feeAmountLabel')} · ${_source.currency}',
              hintText: '0.00',
            ),
            AppFormFieldGroup(
              label: L10n.t('movementNote'),
              child: TextField(
                key: const ValueKey('movement-note'),
                controller: _note,
                maxLength: 500,
                style: TextStyles.inputText,
                decoration: appInputDecoration().copyWith(counterText: ''),
              ),
            ),
            if (preview != null) _preview(preview),
            if (error != null)
              Text(
                error,
                style: TextStyles.body13.copyWith(color: AppColors.danger),
              ),
          ],
        ),
      ),
    );
    if (!widget.embedded) {
      return _withModeSwipe(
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
    return _withModeSwipe(panel);
  }
}

class _MovementModeTabs extends StatelessWidget {
  const _MovementModeTabs({
    required this.trackKey,
    required this.position,
    required this.selected,
    required this.onSelected,
  });

  final Key trackKey;
  final Animation<double> position;
  final AssetMovementKind selected;
  final ValueChanged<AssetMovementKind> onSelected;

  @override
  Widget build(BuildContext context) {
    const inset = AppSlidingTabTrack.inset;
    const pill = AppSlidingTabTrack.selectionRadius;
    final labels = AppSlidingTabTrack.labelStyle(context);
    return AppSlidingTabTrack(
      key: trackKey,
      child: ValueListenableBuilder<double>(
        valueListenable: position,
        builder: (context, page, _) => Stack(
          children: [
            Positioned.fill(
              child: AppSlidingTabDividers(
                count: AssetMovementKind.values.length,
                keyPrefix: 'movement-mode-separator',
              ),
            ),
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.all(inset),
                child: Align(
                  alignment: AlignmentDirectional(page - 1.0, 0),
                  child: FractionallySizedBox(
                    widthFactor: 1 / AssetMovementKind.values.length,
                    heightFactor: 1,
                    child: DecoratedBox(
                      key: const ValueKey('movement-mode-indicator'),
                      decoration: AppSlidingTabTrack.selectionDecoration,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: inset),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final mode in AssetMovementKind.values)
                      Expanded(
                        child: Semantics(
                          selected: mode == selected,
                          child: AppTapSurface(
                            key: ValueKey('movement-${mode.name}'),
                            scaleOnPress: false,
                            minimumSize: const Size(
                              0,
                              AppSlidingTabTrack.minSelectionHeight + 2 * inset,
                            ),
                            borderRadius: pill,
                            onTap: () => onSelected(mode),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 4 + inset,
                              ),
                              child: Center(
                                child: Text(
                                  assetMovementLabel(mode),
                                  textAlign: TextAlign.center,
                                  style: labels.copyWith(
                                    color: AppSlidingTabTrack.labelColor(
                                      page,
                                      mode.index,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
