import 'package:flutter/material.dart';
import '../../models/stock_model.dart';
import '../../utils/stock_calculator.dart';
import '../../config/app_config.dart';
import '../common/app_colors.dart';
import '../common/confirm_delete_dialog.dart';
import '../common/app_ui.dart';
import 'trade_entry_sheet.dart';

/// 加仓与减仓入口共用同一套交易表单及校验规则。
class EditStockDialog extends StatelessWidget {
  final StockModel stock;
  final void Function(StockModel, OperationRecord?, bool) onSave;
  final List<OperationRecord> operationRecords;
  final bool isAdd;
  const EditStockDialog({
    super.key,
    required this.stock,
    required this.onSave,
    required this.isAdd,
    this.operationRecords = const [],
  });
  @override
  Widget build(BuildContext context) => TradeEntrySheet(
    stock: stock,
    mode: isAdd
        ? (operationRecords.isEmpty ? TradeEntryMode.open : TradeEntryMode.add)
        : TradeEntryMode.reduce,
    onTrade: (price, shares, fee, currency) {
      final closed = !isAdd && (shares - stock.shares).abs() < 1e-9;
      final action = closed
          ? TradeAction.close
          : isAdd
          ? (operationRecords.isEmpty ? TradeAction.open : TradeAction.add)
          : TradeAction.reduce;
      final record = OperationRecord(
        date: DateTime.now(),
        type: isAdd ? StockConfig.opBuyType : StockConfig.opSellType,
        action: action,
        description: '${action.name} ${stock.symbol}',
        amount: price,
        shares: shares,
        fee: fee,
      );
      final updated = StockCalculator.recalculateFromRecords(stock, [
        ...operationRecords,
        record,
      ]);
      onSave(updated, record, closed);
    },
  );
}

/// 删除确认对话框（使用通用组件）
class DeleteStockDialog extends StatelessWidget {
  final StockModel stock;
  final VoidCallback onDelete;

  const DeleteStockDialog({
    super.key,
    required this.stock,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return ConfirmDeleteDialog(
      title: AppConfig.btnConfirm,
      content: StockConfig.deleteConfirmContent
          .replaceAll('{symbol}', stock.symbol)
          .replaceAll('{name}', stock.companyName),
      onConfirm: onDelete,
    );
  }
}

/// 更多操作对话框
class MoreOptionsDialog extends StatelessWidget {
  final StockModel stock;
  final VoidCallback onAdd;
  final VoidCallback onReduce;
  final VoidCallback onDelete;
  final VoidCallback onDividend;

  const MoreOptionsDialog({
    super.key,
    required this.stock,
    required this.onAdd,
    required this.onReduce,
    required this.onDelete,
    required this.onDividend,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      child: SizedBox(
        width: MediaQuery.of(context).size.width * AppLayout.dialogWidthRatio,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Material(
            color: Colors.transparent,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    StockConfig.opMoreActions,
                    style: TextStyles.sectionTitle.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Divider(thickness: 0.5, color: AppColors.border),
                ListTile(
                  leading: Icon(Icons.add_circle, color: AppColors.rise),
                  title: Text(
                    StockConfig.opAddPosition,
                    style: TextStyles.listTileTitle,
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    onAdd();
                  },
                ),
                Divider(thickness: 0.5, color: AppColors.border),
                ListTile(
                  leading: Icon(Icons.remove_circle, color: AppColors.fall),
                  title: Text(
                    StockConfig.opReducePosition,
                    style: TextStyles.listTileTitle,
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    onReduce();
                  },
                ),
                Divider(thickness: 0.5, color: AppColors.border),
                ListTile(
                  leading: Icon(
                    Icons.monetization_on,
                    color: AppColors.warning,
                  ),
                  title: Text(
                    StockConfig.opDividend,
                    style: TextStyles.bodyRegular,
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    onDividend();
                  },
                ),
                Divider(thickness: 0.5, color: AppColors.border),
                ListTile(
                  leading: Icon(Icons.delete, color: AppColors.danger),
                  title: Text(
                    StockConfig.opDeleteStock,
                    style: TextStyles.listTileTitle.copyWith(
                      color: AppColors.danger,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    onDelete();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 派息股数保存为独立快照，不依赖当前持仓。
class DividendDialog extends StatelessWidget {
  final StockModel stock;
  final void Function(DateTime, double, double, double) onConfirm;
  const DividendDialog({
    super.key,
    required this.stock,
    required this.onConfirm,
  });
  @override
  Widget build(BuildContext context) => TradeEntrySheet(
    stock: stock,
    mode: TradeEntryMode.dividend,
    onDividend: (record) =>
        onConfirm(record.date, record.amount, record.taxRate, record.shares),
  );
}
