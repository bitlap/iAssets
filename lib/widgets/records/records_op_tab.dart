import '../stock/position_adjustment_sheet.dart';
import '../stock/stock_logo.dart';
import 'record_card_sizing.dart';
import '../stock/stock_entry_header.dart';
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
import '../common/action_sheet.dart';
import '../common/form_sheet.dart';

/// 操作记录标签页
class OperationRecordsTab extends StatefulWidget {
  final StockModel stock;
  final List<DividendRecord> dividendRecords;
  final List<OperationRecord> operationRecords;

  const OperationRecordsTab({
    super.key,
    required this.stock,
    this.dividendRecords = const [],
    required this.operationRecords,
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
              direction: DismissDirection.none,
              child: InkWell(
                onTap: () => _showRecordDetails(context, record),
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

  void _showRecordDetails(BuildContext context, OperationRecord record) {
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
      builder: (_) => AppActionSheet(
        title: StockConfig.recordTitle(
          record.description,
          widget.stock.symbol,
          action: record.action,
          type: record.type,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppFormSpacing.field,
          children: [
            StockEntryHeader(stock: widget.stock),
            _value(
              StockConfig.recordsEditPrice,
              record.amount,
              currency: widget.stock.currency,
            ),
            _value(StockConfig.recordsEditShares, record.shares),
            _value(
              StockConfig.editFeeLabel,
              record.fee,
              currency: widget.stock.currency,
            ),
            Text(
              DateFormat(
                StockConfig.recordsDateTimePattern,
              ).format(record.operationTime),
              style: TextStyles.caption,
              textAlign: TextAlign.center,
            ),
            Text(
              StockConfig.recordsDeleteHint,
              style: TextStyles.caption,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _value(String label, double value, {String? currency}) => Row(
    children: [
      Expanded(child: Text(label, style: TextStyles.body13Grey)),
      const SizedBox(width: 12),
      Expanded(
        child: SensitiveText(
          '${currency == null ? '' : CurrencyUtil.getSymbol(currency)}${CurrencyUtil.formatRate(value)}',
          style: TextStyles.bodyRegular,
          textAlign: TextAlign.end,
        ),
      ),
    ],
  );
}
