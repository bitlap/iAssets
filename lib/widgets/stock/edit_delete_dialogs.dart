import '../../l10n/l10n.dart';
import '../common/app_option_tile.dart';
import 'package:flutter/material.dart';
import '../../models/stock_model.dart';
import '../../utils/stock_calculator.dart';
import '../../config/app_config.dart';
import '../common/confirm_delete_dialog.dart';
import '../common/action_sheet.dart';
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

/// 股票操作菜单，与记录菜单共用底部弹窗及选项组件。
class MoreOptionsDialog extends StatelessWidget {
  final StockModel stock;
  final VoidCallback onAdd;
  final VoidCallback onReduce;
  final VoidCallback onDelete;
  final VoidCallback onDividend;
  final VoidCallback? onAdjust;

  const MoreOptionsDialog({
    super.key,
    required this.stock,
    required this.onAdd,
    required this.onReduce,
    required this.onDelete,
    required this.onDividend,
    this.onAdjust,
  });

  @override
  Widget build(BuildContext context) {
    void select(VoidCallback action) {
      Navigator.pop(context);
      action();
    }

    return AppActionSheet(
      title: StockConfig.stockMore,
      subtitle: '${stock.companyName} · ${stock.symbol} · ${stock.currency}',
      child: AppOptionList(
        children: [
          AppSheetAction(
            icon: Icons.add,
            title: StockConfig.opAddPosition,
            onTap: () => select(onAdd),
          ),
          AppSheetAction(
            icon: Icons.remove,
            title: StockConfig.opReducePosition,
            onTap: () => select(onReduce),
          ),
          AppSheetAction(
            icon: Icons.monetization_on_outlined,
            title: StockConfig.opDividend,
            onTap: () => select(onDividend),
          ),
          if (onAdjust != null)
            AppSheetAction(
              icon: Icons.tune,
              title: L10n.t('opAdjustPosition'),
              onTap: () => select(onAdjust!),
            ),
          AppSheetAction(
            icon: Icons.delete_outline,
            title: StockConfig.opDeleteStock,
            destructive: true,
            onTap: () => select(onDelete),
          ),
        ],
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
