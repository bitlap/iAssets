import '../stock/corporate_action_sheet.dart';
import '../../utils/date_time_util.dart';
import '../common/app_borders.dart';
import '../stock/position_adjustment_sheet.dart';
import '../stock/stock_logo.dart';
import 'record_card_sizing.dart';
import '../stock/stock_entry_header.dart';
import 'package:flutter/material.dart';
import '../common/sensitive_text.dart';
import '../../models/stock_model.dart';
import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../common/app_colors.dart';
import '../../utils/currency_util.dart';
import '../common/app_ui.dart';
import 'record_empty_state.dart';
import '../common/action_sheet.dart';

/// 不可编辑的股票操作记录列表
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
          // 最后一项自带 4 点外边距，合计底部留白与顶部相同。
          padding: const EdgeInsets.fromLTRB(
            12,
            AppLayout.sectionGap,
            12,
            AppLayout.sectionGap - AppLayout.listItemGap,
          ),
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
                  margin: const EdgeInsets.only(bottom: AppLayout.listItemGap),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.border,
                      width: AppBorders.width,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _icon(
                        isBuy,
                        record.isAdjustment || record.corporateAction != null,
                      ),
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
                              AppDateTime.timestamp(record.operationTime),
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
    if (record.corporateAction case final resolution?) {
      return Row(
        children: [
          Expanded(
            child: Text(
              '${corporateActionLabel(resolution.event)} ${widget.stock.symbol}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyles.body13.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              corporateActionRatio(resolution.event),
              textAlign: TextAlign.end,
              style: TextStyles.body13.copyWith(color: AppColors.accent),
            ),
          ),
        ],
      );
    }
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
        child: record.corporateAction != null
            ? Text(L10n.t('corporateEffectiveDate'), style: TextStyles.caption)
            : record.isAdjustment
            ? Text(L10n.t('positionTotalCost'), style: TextStyles.caption)
            : record.amount > 0
            ? SensitiveText(
                '${CurrencyUtil.formatPrice(record.amount)}${StockConfig.recordsTimesSign}${CurrencyUtil.formatRate(record.shares)}',
                style: TextStyles.caption,
              )
            : Text('-', style: TextStyles.caption),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: record.corporateAction != null
            ? Text(
                AppDateTime.date(record.corporateAction!.event.date),
                textAlign: TextAlign.end,
                style: TextStyles.caption,
              )
            : SensitiveText(
                CurrencyUtil.formatMoney(
                  record.adjustment?.cost ?? record.amount * record.shares,
                  widget.stock.currency,
                  digits: 4,
                ),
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
    if (record.corporateAction case final resolution?) {
      showAppBottomSheet<void>(
        context: context,
        builder: (_) => CorporateActionSheet(
          stock: widget.stock,
          records: widget.operationRecords,
          event: resolution.event,
          readOnly: true,
          handled: !resolution.applied,
          recordedAt: record.operationTime,
          onResolve: (_) async {},
        ),
      );
      return;
    }
    if (record.adjustment case final adjustment?) {
      showAppBottomSheet<void>(
        context: context,
        builder: (_) => AppActionSheet(
          title: L10n.t('opAdjustPosition'),
          child: _detailContent(
            record,
            hint: L10n.t('positionAdjustmentHint'),
            content: PositionAdjustmentPreview(
              stock: widget.stock,
              beforeShares: adjustment.beforeShares,
              beforeCost: adjustment.beforeCost,
              shares: adjustment.shares,
              cost: adjustment.cost,
            ),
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
        child: _detailContent(
          record,
          hint: StockConfig.recordsDeleteHint,
          content: Column(
            spacing: 8,
            children: [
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
            ],
          ),
        ),
      ),
    );
  }

  /// 详情按内容收拢；时间统一置于末尾，正文过长时由弹窗滚动。
  Widget _detailContent(
    OperationRecord record, {
    required String hint,
    required Widget content,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StockEntryHeader(stock: widget.stock),
      const SizedBox(height: 12),
      content,
      const SizedBox(height: 12),
      Text(
        hint,
        key: const ValueKey('record-detail-hint'),
        style: TextStyles.caption,
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 6),
      Text(
        AppDateTime.timestamp(record.operationTime),
        key: const ValueKey('record-detail-time'),
        style: TextStyles.caption,
        textAlign: TextAlign.center,
      ),
    ],
  );

  Widget _value(String label, double value, {String? currency}) => Row(
    children: [
      Expanded(child: Text(label, style: TextStyles.body13Grey)),
      const SizedBox(width: 12),
      Expanded(
        child: SensitiveText(
          currency == null
              ? CurrencyUtil.formatRate(value)
              : CurrencyUtil.formatMoney(value, currency, digits: 4),
          style: TextStyles.bodyRegular,
          textAlign: TextAlign.end,
        ),
      ),
    ],
  );
}
