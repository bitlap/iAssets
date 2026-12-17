import 'package:flutter/material.dart';

import '../../config/app_config.dart';
import '../../models/stock_model.dart';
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
        note: StockConfig.recordsDeleteHint,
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
          stock,
          operationRecords,
          dividendRecords,
        );
        return RecordList(
          note: StockConfig.recordsDeleteHint,
          itemCount: operationRecords.length,
          itemBuilder: (context, index) => OperationRecordCard(
            stock: stock,
            record: operationRecords[index],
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
