import 'stock_identity_title.dart';
import '../stock/trading_account.dart';

import 'dart:async';

import '../../l10n/l10n.dart';
import '../common/app_option_tile.dart';

import 'package:material_ui/material_ui.dart';

import '../../models/stock_model.dart';
import '../../utils/stock_calculator.dart';
import '../../config/app_config.dart';
import '../../utils/date_time_util.dart';
import '../common/app_ui.dart';
import '../common/confirm_delete_dialog.dart';
import '../common/action_sheet.dart';
import 'trade_entry_sheet.dart';

/// 加仓与减仓入口共用同一套交易表单及校验规则。
class EditStockDialog extends StatelessWidget {
  final StockModel stock;
  final FutureOr<void> Function(StockModel, OperationRecord?, bool) onSave;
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
    onTrade: (price, shares, fee, currency, executedAt) async {
      final closed = !isAdd && (shares - stock.shares).abs() < 1e-9;
      final action = closed
          ? TradeAction.close
          : isAdd
          ? (operationRecords.isEmpty ? TradeAction.open : TradeAction.add)
          : TradeAction.reduce;
      final savedAt = DateTime.now();
      final record = OperationRecord(
        date: savedAt,
        operationTime: savedAt,
        executedAt: executedAt,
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
      await onSave(updated, record, closed);
    },
  );
}

/// 只提示所选持仓周期的影响。已平仓的交易本身不参与持仓分析。
Future<bool> confirmStockDeletion(
  BuildContext context, {
  required StockModel stock,
  required bool hasDividends,
  DateTime? closedAt,
}) {
  final held = closedAt == null;
  final reports = [
    // 自定义股票没有派息公告，只有已登记的股息会进入日历。
    if (hasDividends || (held && !stock.isCustom)) L10n.t('analysisCalendar'),
    if (held) L10n.t('analysisHoldings'),
    if (hasDividends) ...[
      L10n.t('analysisAnnual'),
      L10n.t('dividendOverviewTitle'),
    ],
  ];
  final separator = switch (L10n.currentLocale.languageCode) {
    'zh' || 'ja' => '、',
    'ar' => '، ',
    _ => ', ',
  };
  final identity = {
    stock.companyName.trim(),
    stock.symbol,
    if (stock.institutionId != null) accountName(stock.institutionId),
  }.where((value) => value.isNotEmpty).join(' · ');
  final body = TextStyles.subtitleRegular.copyWith(height: 1.4);
  // 译文中用换行标出适合断句的位置：窄屏按断句换行，宽屏能放下时合并为一行。
  Widget softText(String text, TextStyle style) {
    final parts = text.split('\n');
    if (parts.length == 1) return Text(text, style: style);
    return Wrap(children: [for (final part in parts) Text(part, style: style)]);
  }

  return ConfirmDeleteDialog.show(
    context,
    title: held ? StockConfig.opDeleteStock : AppConfig.btnDelete,
    content: closedAt == null
        ? identity
        : '$identity\n${L10n.t('closedDate')} · ${AppDateTime.timestamp(closedAt, seconds: true)}',
    details: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        softText(
          held ? StockConfig.deleteConfirmContent : L10n.t('closedDelete'),
          body,
        ),
        if (reports.isNotEmpty)
          softText(
            L10n.t('stockDeleteImpact')
                .replaceAll('{reports}', reports.join(separator)),
            body,
          ),
        if (held)
          softText(
            L10n.t('stockDeleteKeepHistory').replaceAll(
              '{path}',
              [
                StockConfig.opReducePosition,
                L10n.t('entrySellAll'),
              ].join(L10n.isRtl ? ' ← ' : ' → '),
            ),
            TextStyles.body13Grey.copyWith(height: 1.4),
          ),
      ],
    ),
  );
}

/// 股票操作菜单，与记录菜单共用底部弹窗及选项组件。
class MoreOptionsDialog extends StatelessWidget {
  final StockModel stock;
  final VoidCallback onAdd;
  final VoidCallback onReduce;
  final VoidCallback onDelete;
  final VoidCallback onDividend;
  final VoidCallback? onAdjust;
  final VoidCallback onChangeAccount;

  const MoreOptionsDialog({
    super.key,
    required this.stock,
    required this.onAdd,
    required this.onReduce,
    required this.onDelete,
    required this.onDividend,
    this.onAdjust,
    required this.onChangeAccount,
  });

  @override
  Widget build(BuildContext context) {
    void select(VoidCallback action) {
      Navigator.pop(context);
      action();
    }

    return AppActionSheet(
      title: StockConfig.stockMore,
      subtitle: withAccount(stockIdentityTitle(stock), stock),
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
          AppSheetAction(
            icon: Icons.account_balance_outlined,
            title: L10n.t('opChangeAssignedAccount'),
            onTap: () => select(onChangeAccount),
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
  final ValueChanged<DividendRecord> onConfirm;
  const DividendDialog({
    super.key,
    required this.stock,
    required this.onConfirm,
  });
  @override
  Widget build(BuildContext context) => TradeEntrySheet(
    stock: stock,
    mode: TradeEntryMode.dividend,
    onDividend: onConfirm,
  );
}
