import '../../config/stock_config.dart';
import '../../models/stock_model.dart';
import '../../utils/stock_calculator.dart';
import 'converters.dart';
import 'replicated_document.dart';

/// 一次持仓独立归档。交易按新到旧保存，首条始终是最后一次卖出。
/// 以开仓记录标识周期，同一周期在两台设备平仓会产生版本冲突而非两份收益。
class ClosedPosition {
  final StockModel stock;
  final List<OperationRecord> operations;
  final List<DividendRecord> dividends;
  ClosedPosition({
    required this.stock,
    required List<OperationRecord> operations,
    required List<DividendRecord> dividends,
  }) : operations = List.unmodifiable(operations),
       dividends = List.unmodifiable(dividends) {
    if (stock.symbol.isEmpty ||
        !stock.hasValidPositionIdentity ||
        stock.shares != 0 ||
        stock.totalValue != 0 ||
        operations.isEmpty ||
        sale.action != TradeAction.close ||
        sale.type != StockConfig.opSellType ||
        sale.shares <= 0 ||
        sale.amount <= 0 ||
        sale.fee < 0 ||
        !net.isFinite ||
        operations.map((r) => r.id).toSet().length != operations.length ||
        dividends.map((r) => r.id).toSet().length != dividends.length ||
        operations.any(
          (r) =>
              r.id.isEmpty ||
              !r.amount.isFinite ||
              !r.shares.isFinite ||
              !r.fee.isFinite,
        ) ||
        dividends.any(
          (r) =>
              r.id.isEmpty || !r.afterTaxAmount.isFinite || r.currency.isEmpty,
        ) ||
        !stats.netCost.isFinite ||
        stats.currentShares > 1e-8 ||
        (stats.hasShareDeficit && operations.length > 1)) {
      throw const FormatException('Invalid closed position');
    }
  }

  OperationRecord get sale => operations.first;
  double get net => sale.amount * sale.shares - sale.fee;
  late final stats = StockCalculator.calculateRecordStats(operations);
  // 旧版可能只保存了持仓数量，不能把卖出净额当成盈亏。
  double? get profit => stats.hasShareDeficit ? null : -stats.netCost;
  late final opening = operations
      .where((r) => r.type == StockConfig.opBuyType)
      .reduceOrNullByDate();
  late final id = storageFingerprint([
    stock.symbol,
    stock.marketType,
    stock.secid,
    opening?.id ?? operations.last.id,
  ]);

  ClosedPosition withDividends(List<DividendRecord> rows) =>
      ClosedPosition(stock: stock, operations: operations, dividends: rows);

  Map<String, dynamic> toJson() => {
    'stock': stocksToJson([stock]).single,
    'operations': recordsToJson({stock.symbol: operations}).single['records'],
    'dividends': dividends.isEmpty
        ? []
        : dividendRecordsToJson({stock.symbol: dividends}).single['records'],
  };

  factory ClosedPosition.fromJson(Map<String, dynamic> data) {
    final stock = stocksFromJson([
      (data['stock'] as Map).cast<String, dynamic>(),
    ]).single;
    Map<String, dynamic> group(String key) {
      final rows = data[key] as List;
      if (rows.any((r) => r is! Map || r['id'] is! String)) {
        throw const FormatException('Missing archived record identity');
      }
      return {'symbol': stock.symbol, 'records': rows};
    }

    return ClosedPosition(
      stock: stock,
      operations: recordsFromJson([group('operations')])[stock.symbol]!,
      dividends:
          dividendRecordsFromJson([group('dividends')])[stock.symbol] ?? [],
    );
  }
}

extension on Iterable<OperationRecord> {
  OperationRecord? reduceOrNullByDate() =>
      isEmpty ? null : reduce((a, b) => a.date.isBefore(b.date) ? a : b);
}
