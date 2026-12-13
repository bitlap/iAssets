import '../common/form_sheet.dart';
import '../common/action_sheet.dart';
import '../common/app_option_tile.dart';
import 'package:flutter/material.dart';
import '../../models/stock_model.dart';
import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/dialog_utils.dart';
import 'records_op_tab.dart';
import 'records_div_tab.dart';
import 'dart:async';

enum StockRecordKind {
  operations,
  dividends;

  String get title =>
      this == operations ? StockConfig.recordsOpTab : L10n.t('dividendRecords');
}

/// 和「操作」共用选项样式，先关闭选择菜单，再进入独立记录列表。
class StockRecordsMenu extends StatelessWidget {
  final StockModel stock;
  final ValueChanged<StockRecordKind> onSelect;
  const StockRecordsMenu({
    super.key,
    required this.stock,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) => AppActionSheet(
    title: StockConfig.stockRecord,
    subtitle: '${stock.companyName} · ${stock.symbol} · ${stock.currency}',
    child: AppOptionList(
      children: [
        for (final kind in StockRecordKind.values)
          AppSheetAction(
            icon: kind == StockRecordKind.operations
                ? Icons.list_alt
                : Icons.monetization_on_outlined,
            title: kind.title,
            onTap: () {
              Navigator.pop(context);
              onSelect(kind);
            },
          ),
      ],
    ),
  );
}

/// 两类记录分别使用独立底部弹窗，不包含 Tab 或左右滑动切换。
class RecordsDialog extends StatefulWidget {
  final StockModel stock;
  final StockRecordKind kind;
  final List<OperationRecord> operationRecords;
  final List<DividendRecord> dividendRecords;
  final FutureOr<void> Function(String symbol, int index)?
  onDeleteDividendRecord;
  final FutureOr<void> Function(
    String symbol,
    int index,
    DividendRecord updated,
  )?
  onEditDividendRecord;

  const RecordsDialog({
    super.key,
    required this.stock,
    this.kind = StockRecordKind.operations,
    this.operationRecords = const [],
    this.dividendRecords = const [],
    this.onDeleteDividendRecord,
    this.onEditDividendRecord,
  });

  @override
  State<RecordsDialog> createState() => _RecordsDialogState();
}

class _RecordsDialogState extends State<RecordsDialog> {
  late List<DividendRecord> _dividends;
  bool get _operations => widget.kind == StockRecordKind.operations;

  @override
  void initState() {
    super.initState();
    _dividends = List.of(widget.dividendRecords);
  }

  @override
  void didUpdateWidget(covariant RecordsDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.dividendRecords != oldWidget.dividendRecords) {
      _dividends = List.of(widget.dividendRecords);
    }
  }

  @override
  Widget build(BuildContext context) => AppFormSheet(
    title: widget.kind.title,
    subtitle:
        '${widget.stock.companyName} · ${widget.stock.symbol} · ${widget.stock.currency}',
    action: IconButton(
      tooltip: widget.kind.title,
      icon: Icon(Icons.help_outline, color: AppColors.accent, size: 20),
      onPressed: _showHint,
    ),
    onClose: () => Navigator.pop(context),
    child: _operations
        ? OperationRecordsTab(
            stock: widget.stock,
            operationRecords: widget.operationRecords,
            dividendRecords: _dividends,
          )
        : DividendRecordsTab(
            stock: widget.stock,
            dividendRecords: _dividends,
            operationRecords: widget.operationRecords,
            onDeleteRecord: (symbol, index) async {
              await widget.onDeleteDividendRecord?.call(symbol, index);
              if (mounted) {
                setState(
                  () => _dividends = List.of(_dividends)..removeAt(index),
                );
              }
            },
            onEditRecord: (symbol, index, updated) async {
              await widget.onEditDividendRecord?.call(symbol, index, updated);
              if (mounted) {
                setState(
                  () => _dividends = List.of(_dividends)..[index] = updated,
                );
              }
            },
          ),
  );

  void _showHint() => showHelpDialog(
    context,
    title: widget.kind.title,
    icon: Icons.info_outline,
    iconColor: AppColors.accent,
    content: Text(
      _operations
          ? StockConfig.recordsDeleteHint
          : StockConfig.recordsDivDeleteHint,
      style: TextStyles.body13.copyWith(
        color: AppColors.textSecondary,
        height: 1.4,
      ),
    ),
  );
}
