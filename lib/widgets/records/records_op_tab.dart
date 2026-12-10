import '../stock/position_adjustment_sheet.dart';
import '../stock/stock_logo.dart';
import 'record_card_sizing.dart';
import '../stock/stock_entry_header.dart';
import '../common/change_preview.dart';
import '../common/app_number_field.dart';
import 'package:flutter/material.dart';
import '../common/sensitive_text.dart';
import 'package:intl/intl.dart';
import '../../models/stock_model.dart';
import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../common/app_colors.dart';
import '../../utils/currency_util.dart';
import '../common/app_ui.dart';
import 'record_empty_state.dart';
import '../common/confirm_delete_dialog.dart';
import '../common/action_sheet.dart';
import '../common/form_sheet.dart';

/// 操作记录标签页
class OperationRecordsTab extends StatefulWidget {
  final StockModel stock;
  final List<DividendRecord> dividendRecords;
  final List<OperationRecord> operationRecords;
  final void Function(String symbol, int index)? onDeleteRecord;
  final void Function(String symbol, int index, OperationRecord updated)?
  onEditRecord;

  const OperationRecordsTab({
    super.key,
    required this.stock,
    this.dividendRecords = const [],
    required this.operationRecords,
    this.onDeleteRecord,
    this.onEditRecord,
  });

  @override
  State<OperationRecordsTab> createState() => _OperationRecordsTabState();
}

class _OperationRecordsTabState extends State<OperationRecordsTab> {
  late List<OperationRecord> allRecords;

  @override
  void initState() {
    super.initState();
    allRecords = List.from(widget.operationRecords);
  }

  @override
  void didUpdateWidget(covariant OperationRecordsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.operationRecords != oldWidget.operationRecords) {
      allRecords = List.of(widget.operationRecords);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (allRecords.isEmpty) {
      return RecordEmptyState(
        icon: Icons.list_alt,
        title: StockConfig.recordsEmptyOp,
        subtitle: StockConfig.recordsEmptyOpHint,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final cardHeight = RecordCardSizing.height(
          context,
          constraints.maxWidth,
          widget.stock,
          allRecords,
          widget.dividendRecords,
        );
        return ListView.builder(
          shrinkWrap: true,
          primary: false,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          itemCount: allRecords.length,
          itemBuilder: (context, index) {
            final record = allRecords[index];
            final isBuy = record.type == StockConfig.opBuyType;
            return Dismissible(
              key: ValueKey(
                'op_${index}_${record.operationTime.millisecondsSinceEpoch}',
              ),
              direction: DismissDirection.endToStart,
              background: Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.red.withValues(alpha: 0.4)),
                ),
                alignment: AlignmentDirectional.centerEnd,
                padding: const EdgeInsetsDirectional.only(end: 16),
                child: Icon(Icons.delete, color: AppColors.redAccent, size: 20),
              ),
              confirmDismiss: (_) => ConfirmDeleteDialog.show(
                context,
                title: AppConfig.btnConfirm,
                content: record.isAdjustment
                    ? L10n.t('positionAdjustmentDeleteConfirm')
                    : StockConfig.recordsDeleteOpConfirm,
              ),
              onDismissed: (_) {
                setState(() => allRecords.removeAt(index));
                widget.onDeleteRecord?.call(widget.stock.symbol, index);
              },
              child: InkWell(
                onTap: () => _showEditRecordDialog(context, index, record),
                child: Container(
                  height: cardHeight,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border, width: 0.5),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _icon(isBuy, record.isAdjustment),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _headerRow(record, isBuy),
                            const SizedBox(height: 4),
                            _detailRow(record, isBuy),
                            const SizedBox(height: 2),
                            Text(
                              DateFormat(
                                StockConfig.recordsDateTimePattern,
                              ).format(record.operationTime),
                              style: TextStyles.caption,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _icon(bool isBuy, bool adjustment) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color:
            (adjustment
                    ? AppColors.accent
                    : isBuy
                    ? AppColors.rise
                    : AppColors.fall)
                .withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: StockLogo(stock: widget.stock),
      ),
    );
  }

  Widget _headerRow(OperationRecord record, bool isBuy) {
    return Row(
      children: [
        Expanded(
          child: Text(
            StockConfig.recordTitle(
              record.description,
              widget.stock.symbol,
              action: record.action,
              type: record.type,
            ),
            style: TextStyles.body13.copyWith(fontWeight: FontWeight.w600),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: SensitiveText(
              textAlign: TextAlign.end,
              '${record.isAdjustment
                  ? ''
                  : isBuy
                  ? "+"
                  : "-"}${CurrencyUtil.formatRate(record.adjustment?.shares ?? record.shares)}${StockConfig.stockSharesSuffix}',
              style: TextStyles.body13.copyWith(
                fontWeight: FontWeight.bold,
                color: record.isAdjustment
                    ? AppColors.accent
                    : isBuy
                    ? AppColors.rise
                    : AppColors.fall,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _detailRow(OperationRecord record, bool isBuy) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: record.isAdjustment
            ? Text(L10n.t('positionTotalCost'), style: TextStyles.caption)
            : record.amount > 0
            ? SensitiveText(
                '${CurrencyUtil.formatRate(record.amount)}${StockConfig.recordsTimesSign}${CurrencyUtil.formatRate(record.shares)}',
                style: TextStyles.caption,
              )
            : Text('-', style: TextStyles.caption),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: SensitiveText(
          '${CurrencyUtil.getSymbol(widget.stock.currency)}${CurrencyUtil.formatRate(record.adjustment?.cost ?? record.amount * record.shares)}',
          textAlign: TextAlign.end,
          style: TextStyles.smallBold.copyWith(
            color: record.isAdjustment
                ? AppColors.accent
                : isBuy
                ? AppColors.rise
                : AppColors.fall,
          ),
        ),
      ),
    ],
  );

  void _showEditRecordDialog(
    BuildContext context,
    int index,
    OperationRecord record,
  ) {
    if (record.adjustment case final adjustment?) {
      showAppBottomSheet<void>(
        context: context,
        builder: (_) => AppActionSheet(
          title: L10n.t('opAdjustPosition'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppFormSpacing.field,
            children: [
              StockEntryHeader(stock: widget.stock),
              PositionAdjustmentPreview(
                stock: widget.stock,
                beforeShares: adjustment.beforeShares,
                beforeCost: adjustment.beforeCost,
                shares: adjustment.shares,
                cost: adjustment.cost,
              ),
              Text(
                DateFormat(
                  StockConfig.recordsDateTimePattern,
                ).format(record.operationTime),
                style: TextStyles.caption,
                textAlign: TextAlign.center,
              ),
              Text(
                L10n.t('positionAdjustmentHint'),
                style: TextStyles.caption,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
      return;
    }
    showAppBottomSheet<void>(
      context: context,
      builder: (_) => _OperationRecordEditor(
        stock: widget.stock,
        record: record,
        onSave: (updated) {
          if (!mounted) return;
          setState(() => allRecords[index] = updated);
          widget.onEditRecord?.call(widget.stock.symbol, index, updated);
        },
      ),
    );
  }
}

/// 控制器随编辑弹窗释放，避免关闭动画期间继续引用已释放的输入框。
class _OperationRecordEditor extends StatefulWidget {
  final StockModel stock;
  final OperationRecord record;
  final ValueChanged<OperationRecord> onSave;
  const _OperationRecordEditor({
    required this.stock,
    required this.record,
    required this.onSave,
  });
  @override
  State<_OperationRecordEditor> createState() => _OperationRecordEditorState();
}

class _OperationRecordEditorState extends State<_OperationRecordEditor> {
  late final priceCtrl = TextEditingController(
    text: CurrencyUtil.formatInput(widget.record.amount),
  );
  late final sharesCtrl = TextEditingController(
    text: CurrencyUtil.formatInput(widget.record.shares),
  );

  @override
  void initState() {
    super.initState();
    priceCtrl.addListener(_refreshPreview);
    sharesCtrl.addListener(_refreshPreview);
  }

  void _refreshPreview() => setState(() {});

  double? get _price => CurrencyUtil.parseInput(priceCtrl.text);
  double? get _shares => CurrencyUtil.parseInput(sharesCtrl.text);
  bool _showError = false;
  bool get _valid =>
      _price != null &&
      _price! > 0 &&
      _shares != null &&
      _shares! > 0 &&
      (_price! * _shares!).isFinite;

  @override
  void dispose() {
    priceCtrl.removeListener(_refreshPreview);
    sharesCtrl.removeListener(_refreshPreview);
    priceCtrl.dispose();
    sharesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppSheetForm(
    title: StockConfig.recordsEditTitle.replaceAll(
      '{desc}',
      StockConfig.recordTitle(
        widget.record.description,
        widget.stock.symbol,
        action: widget.record.action,
        type: widget.record.type,
      ),
    ),
    closeButtonOnRight: true,
    confirmText: AppConfig.btnSave,
    errorText: _showError && !_valid ? StockConfig.editInvalidInput : null,
    onConfirm: () {
      if (!_valid) {
        setState(() => _showError = true);
        return;
      }
      widget.onSave(widget.record.copyWith(amount: _price, shares: _shares));
      Navigator.pop(context);
    },
    fields: [
      StockEntryHeader(stock: widget.stock),
      const SizedBox(height: AppFormSpacing.field),
      AppFormFieldGroup(
        label: StockConfig.recordsEditPrice,
        child: _buildTextField(priceCtrl),
      ),
      const SizedBox(height: AppFormSpacing.field),
      AppFormFieldGroup(
        label: StockConfig.recordsEditShares,
        child: _buildTextField(sharesCtrl),
      ),
      const SizedBox(height: AppFormSpacing.section),
      ChangePreview(
        key: const ValueKey('record-edit-comparison'),
        namespace: 'record',
        rows: [
          ChangePreviewRow(
            id: 'price',
            label: StockConfig.recordsEditPrice,
            before: changePreviewNumber(
              widget.record.amount,
              currency: widget.stock.currency,
            ),
            after: changePreviewNumber(
              _price != null && _price! > 0 ? _price : null,
              currency: widget.stock.currency,
            ),
          ),
          ChangePreviewRow(
            id: 'shares',
            label: StockConfig.recordsEditShares,
            before: changePreviewNumber(widget.record.shares),
            after: changePreviewNumber(
              _shares != null && _shares! > 0 ? _shares : null,
            ),
          ),
          ChangePreviewRow(
            id: 'gross',
            label: '${L10n.t('entryTradeAmount')} · ${widget.stock.currency}',
            before: changePreviewNumber(
              widget.record.amount * widget.record.shares,
              currency: widget.stock.currency,
            ),
            after: changePreviewNumber(
              _valid ? _price! * _shares! : null,
              currency: widget.stock.currency,
            ),
            summary: true,
          ),
        ],
      ),
      const SizedBox(height: AppFormSpacing.action),
      Text(
        L10n.t('entryRecordOnly'),
        textAlign: TextAlign.center,
        style: TextStyles.caption,
      ),
    ],
  );

  Widget _buildTextField(TextEditingController controller) => TextField(
    controller: controller,
    inputFormatters: [const LocalizedDecimalInputFormatter()],
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    style: TextStyles.inputText,
    decoration: appInputDecoration(),
  );
}
