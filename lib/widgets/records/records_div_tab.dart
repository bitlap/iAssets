import '../../utils/date_time_util.dart';
import '../common/app_borders.dart';
import '../../l10n/l10n.dart';
import '../common/action_sheet.dart';
import '../stock/stock_logo.dart';
import 'record_card_sizing.dart';
import '../stock/trade_entry_sheet.dart';
import 'package:flutter/material.dart';
import '../common/sensitive_text.dart';
import '../../models/stock_model.dart';
import '../../config/app_config.dart';
import '../common/app_colors.dart';
import '../../utils/currency_util.dart';
import '../common/app_ui.dart';
import 'record_empty_state.dart';
import 'record_list.dart';
import '../common/confirm_delete_dialog.dart';
import 'dart:async';
import '../../utils/center_toast.dart';

/// 派息记录标签页
class DividendRecordsTab extends StatefulWidget {
  final StockModel stock;
  final List<OperationRecord> operationRecords;
  final List<DividendRecord> dividendRecords;
  final FutureOr<void> Function(String symbol, int index)? onDeleteRecord;
  final FutureOr<void> Function(
    String symbol,
    int index,
    DividendRecord updated,
  )?
  onEditRecord;

  const DividendRecordsTab({
    super.key,
    required this.stock,
    this.operationRecords = const [],
    this.dividendRecords = const [],
    this.onDeleteRecord,
    this.onEditRecord,
  });

  @override
  State<DividendRecordsTab> createState() => _DividendRecordsTabState();
}

class _DividendRecordsTabState extends State<DividendRecordsTab> {
  late List<DividendRecord> allRecords;

  @override
  void initState() {
    super.initState();
    allRecords = List.from(widget.dividendRecords)
      ..sort((a, b) => b.date.compareTo(a.date));
  }

  @override
  void didUpdateWidget(covariant DividendRecordsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.dividendRecords != oldWidget.dividendRecords) {
      allRecords = List.from(widget.dividendRecords)
        ..sort((a, b) => b.date.compareTo(a.date));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (allRecords.isEmpty) {
      return RecordEmptyState(
        note: StockConfig.recordsDivDeleteImpact,
        icon: Icons.attach_money,
        title: StockConfig.recordsEmptyDiv,
        subtitle: widget.stock.shares == 0
            ? StockConfig.dividendTitle
            : StockConfig.recordsEmptyDivHint,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final cardHeight = RecordCardSizing.height(
          context,
          constraints.maxWidth,
          widget.stock,
          widget.operationRecords,
          allRecords,
        );
        return RecordList(
          note: StockConfig.recordsDivDeleteHint,
          itemCount: allRecords.length,
          itemBuilder: (context, index) {
            final record = allRecords[index];
            return Dismissible(
              key: ValueKey(
                'div_${index}_${record.operationTime.millisecondsSinceEpoch}',
              ),
              direction: DismissDirection.endToStart,
              background: Container(
                margin: const EdgeInsets.only(bottom: AppLayout.listItemGap),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.red.withValues(alpha: 0.4),
                    width: AppBorders.width,
                  ),
                ),
                alignment: AlignmentDirectional.centerEnd,
                padding: const EdgeInsetsDirectional.only(end: 16),
                child: Icon(Icons.delete, color: AppColors.redAccent, size: 20),
              ),
              confirmDismiss: (_) async {
                final confirmed = await ConfirmDeleteDialog.show(
                  context,
                  title: AppConfig.btnConfirm,
                  content: StockConfig.recordsDeleteDivConfirm,
                  details: Text(
                    StockConfig.recordsDivDeleteImpact,
                    textAlign: TextAlign.center,
                    style: TextStyles.body13Grey,
                  ),
                );
                if (!confirmed || !mounted) return false;
                try {
                  final originalIndex = widget.dividendRecords.indexOf(record);
                  await widget.onDeleteRecord?.call(
                    widget.stock.symbol,
                    originalIndex < 0 ? index : originalIndex,
                  );
                  if (context.mounted) {
                    CenterToast.success(context, L10n.t('resultDeleteSuccess'));
                  }
                  return context.mounted;
                } catch (error) {
                  if (context.mounted) CenterToast.failure(context, error);
                  return false;
                }
              },
              onDismissed: (_) {
                setState(() => allRecords.remove(record));
              },
              child: InkWell(
                onTap: () => _showEditDividendDialog(context, index, record),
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
                      _icon(),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _headerRow(record),
                            const SizedBox(height: 4),
                            _detailRow(record),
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

  Widget _icon() {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: Colors.amber.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: StockLogo(stock: widget.stock),
      ),
    );
  }

  Widget _headerRow(DividendRecord record) {
    return Row(
      children: [
        Expanded(
          child: Text(
            '${StockConfig.recordsDivTab} ${widget.stock.symbol}',
            style: TextStyles.body13.copyWith(fontWeight: FontWeight.w600),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: SensitiveText(
              textAlign: TextAlign.end,
              CurrencyUtil.formatMoney(
                record.afterTaxAmount,
                record.currency,
                digits: 4,
              ),
              style: TextStyles.body13.copyWith(
                fontWeight: FontWeight.bold,
                color: AppColors.amber,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _detailRow(DividendRecord record) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: SensitiveText(
          record.receivedAmount != null
              ? L10n.t('dividendReceivedAmount')
              : '${CurrencyUtil.formatRate(record.shares)}${StockConfig.recordsTimesSign}${CurrencyUtil.formatPrice(record.amount)}${StockConfig.recordsTimesSign}${1 - record.taxRate}',
          style: TextStyles.caption,
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          AppDateTime.date(record.date),
          textAlign: TextAlign.end,
          style: TextStyles.caption,
        ),
      ),
    ],
  );

  void _showEditDividendDialog(
    BuildContext context,
    int index,
    DividendRecord record,
  ) {
    showModalBottomSheet(
      context: context,
      sheetAnimationStyle: appSheetAnimationStyle(context),
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => TradeEntrySheet(
        stock: widget.stock,
        mode: TradeEntryMode.dividend,
        dividend: record,
        onDividend: (updated) async {
          final originalIndex = widget.dividendRecords.indexOf(record);
          try {
            await widget.onEditRecord?.call(
              widget.stock.symbol,
              originalIndex < 0 ? index : originalIndex,
              updated,
            );
            if (mounted) setState(() => allRecords[index] = updated);
            if (ctx.mounted) {
              CenterToast.saved(ctx);
              Navigator.pop(ctx);
            }
          } catch (error) {
            if (ctx.mounted) {
              CenterToast.failure(
                ctx,
                error,
                message: L10n.t('assetSaveFailed'),
              );
            }
          }
        },
      ),
    );
  }
}
