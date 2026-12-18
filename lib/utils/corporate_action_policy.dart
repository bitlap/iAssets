import '../models/corporate_action.dart';
import '../models/stock_model.dart';
import 'stock_calculator.dart';

class CorporateActionPolicy {
  static List<CorporateAction> pending(
    StockModel stock,
    List<OperationRecord> records,
    List<CorporateAction> events,
  ) {
    if (stock.shares <= 0) return [];
    final handled = records
        .where((r) => r.corporateAction != null)
        .map((r) => r.corporateAction!.event.id)
        .toSet();
    return events.where((e) {
      if (e.security != '${stock.marketType}/${stock.symbol}/${stock.secid}' ||
          handled.contains(e.id)) {
        return false;
      }
      if (records.isEmpty) {
        return true; // Unknown history requires review, not automatic conversion.
      }
      final prior = records
          .where((r) => r.date.toUtc().isBefore(e.effectiveAt))
          .toList();
      return StockCalculator.calculateRecordStats(prior).currentShares > 0;
    }).toList()..sort((a, b) => a.effectiveAt.compareTo(b.effectiveAt));
  }

  static bool needsReview(
    StockModel stock,
    List<OperationRecord> records,
    CorporateAction event,
  ) =>
      records.isEmpty ||
      stock.hasTradeConflict ||
      records.any(
        (r) => r.changesPosition && !r.date.toUtc().isBefore(event.effectiveAt),
      ) ||
      (StockCalculator.calculateRecordStats(records).currentShares -
                  stock.shares)
              .abs() >
          1e-6;

  static OperationRecord resolution(
    CorporateAction event, {
    required bool applied,
    required DateTime now,
  }) => OperationRecord(
    id: event.id,
    date: event.effectiveAt,
    operationTime: now,
    type: 'corporateAction',
    description: '',
    amount: 0,
    shares: 0,
    corporateAction: CorporateActionResolution(event, applied: applied),
  );
  static double projectedShares(
    List<OperationRecord> records,
    CorporateAction event,
  ) => StockCalculator.calculateRecordStats([
    resolution(event, applied: true, now: DateTime.now()),
    ...records,
  ]).currentShares;
}
