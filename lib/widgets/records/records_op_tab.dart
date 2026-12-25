import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import '../../models/stock_model.dart';
import '../../utils/currency_util.dart';
import '../../utils/stock_calculator.dart';
import '../stock/holding_summary_row.dart';
import 'record_card.dart';
import 'record_card_sizing.dart';
import 'record_empty_state.dart';
import 'record_list.dart';

/// 只读的股票交易记录列表
class OperationRecordsTab extends StatelessWidget {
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
  Widget build(BuildContext context) {
    if (operationRecords.isEmpty) {
      return RecordEmptyState(
        icon: Icons.receipt_long_outlined,
        title: StockConfig.recordsEmptyOp,
      );
    }

    final stats = StockCalculator.calculateRecordStats(operationRecords);
    String price(double? value) => value == null
        ? '—'
        : CurrencyUtil.formatMoney(value, stock.currency, digits: 4);
    final summary = HoldingSummaryRow(
      first: (
        StockConfig.stockDetailTotalCost,
        CurrencyUtil.formatMoney(stats.netCost, stock.currency, compact: true),
      ),
      middle: (StockConfig.stockDetailMinPrice, price(stats.minTradePrice)),
      last: (StockConfig.stockDetailMaxPrice, price(stats.maxTradePrice)),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardHeight = RecordCardSizing.height(
          context,
          constraints.maxWidth,
          stock,
          operationRecords,
          dividendRecords,
        );
        return RecordList(
          note: StockConfig.recordsDeleteHint,
          itemCount: operationRecords.length + 1,
          itemBuilder: (context, index) => index == 0
              ? summary
              : OperationRecordCard(
                  stock: stock,
                  record: operationRecords[index - 1],
                  height: cardHeight,
                ),
        );
      },
    );
  }
}

class OperationRecordCard extends StatelessWidget {
  const OperationRecordCard({
    super.key,
    required this.stock,
    required this.record,
    required this.height,
  });

  final StockModel stock;
  final OperationRecord record;
  final double height;

  @override
  Widget build(BuildContext context) => StockRecordCard(
    stock: stock,
    content: RecordCardContent.operation(stock, record),
    height: height,
  );
}
