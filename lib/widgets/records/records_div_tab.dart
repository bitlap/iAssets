import '../common/app_press_motion.dart';
import '../../l10n/l10n.dart';
import '../common/action_sheet.dart';
import 'record_card.dart';
import 'record_card_sizing.dart';
import '../stock/trade_entry_sheet.dart';

import 'package:material_ui/material_ui.dart';

import '../../models/stock_model.dart';
import '../../config/app_config.dart';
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
        icon: Icons.payments_outlined,
        title: StockConfig.recordsEmptyDiv,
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
              background: const AppDeleteBackground(
                radius: 12,
                margin: EdgeInsets.only(bottom: AppLayout.listItemGap),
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
                    widget.stock.positionKey,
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
              child: appPressTile(
                onTap: () => _showEditDividendDialog(context, index, record),
                child: StockRecordCard(
                  stock: widget.stock,
                  content: RecordCardContent.dividend(widget.stock, record),
                  height: cardHeight,
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showEditDividendDialog(
    BuildContext context,
    int index,
    DividendRecord record,
  ) {
    showAppBottomSheet(
      context: context,
      useRootNavigator: false,
      builder: (ctx) => TradeEntrySheet(
        stock: widget.stock,
        mode: TradeEntryMode.dividend,
        dividend: record,
        onDividend: (updated) async {
          final originalIndex = widget.dividendRecords.indexOf(record);
          try {
            await widget.onEditRecord?.call(
              widget.stock.positionKey,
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
