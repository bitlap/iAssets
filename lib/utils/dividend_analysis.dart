import '../models/dividend_announcement.dart';
import '../models/stock_model.dart';
import 'stock_calculator.dart';
import 'currency_util.dart';

String? dividendPerShareText(DividendAnnouncement row) {
  final amount = row.displayAmount;
  if (amount == null) return null;
  final text = CurrencyUtil.formatMoney(amount, row.currency!, digits: 4);
  return row.isEstimate ? '≈ $text' : text;
}

/// 后续日程按自然日筛选，包含今天；有限范围的结束日不包含在内。
bool isUpcomingDividendDate(DateTime? date, DateTime today, int? days) {
  if (date == null || (days != null && days < 1)) return false;
  final start = DateTime(today.year, today.month, today.day);
  final day = DateTime(date.year, date.month, date.day);
  return !day.isBefore(start) &&
      (days == null ||
          day.isBefore(DateTime(start.year, start.month, start.day + days)));
}

/// 只有交易历史能完整回放到当前持仓时，才自动回放除息日前参考股数。
/// 拆股及券商实际资格仍需用户确认，人工校正优先且不改历史持仓。
double? dividendReferenceShares(
  StockModel stock,
  List<OperationRecord> records,
  DividendAnnouncement announcement,
  DividendEstimateOverride? override,
) {
  if (override != null && override.isValid) return override.shares;
  if (announcement.exDate == null || records.isEmpty) return null;
  if (records.any((r) => r.corporateAction?.applied == false)) return null;
  final all = StockCalculator.calculateRecordStats(records);
  if ((all.currentShares - stock.shares).abs() > 1e-6) return null;
  final before = records
      .where(
        (r) => r.corporateAction != null
            ? !r.corporateAction!.event.date.isAfter(announcement.exDate!)
            : DateTime(
                r.date.year,
                r.date.month,
                r.date.day,
              ).isBefore(announcement.exDate!),
      )
      .toList();
  // 绝对校正覆盖了缺失的交易或拆股时，无法证明除息日前股数完整。
  if (records.any((r) => r.isAdjustment)) return null;
  return StockCalculator.calculateRecordStats(before).currentShares;
}

bool dividendAlreadyRecorded(
  DividendAnnouncement announcement,
  List<DividendRecord> records,
) => records.any(
  (r) =>
      r.announcementId == announcement.id ||
      (announcement.paymentDate != null &&
          r.date.year == announcement.paymentDate!.year &&
          r.date.month == announcement.paymentDate!.month &&
          r.date.day == announcement.paymentDate!.day &&
          r.currency == announcement.currency &&
          announcement.amount != null &&
          (r.amount - announcement.amount!).abs() < 1e-8),
);

/// The stock card surfaces actionable upcoming schedules, not historic receipts.
/// Missing share history remains visible for review; confirmed zero entitlement does not.
List<DividendAnnouncement> upcomingDividendActions(
  StockModel stock,
  List<OperationRecord> records,
  List<DividendRecord> dividends,
  List<DividendAnnouncement> events, {
  DateTime? now,
}) {
  if (stock.shares <= 0) return [];
  final clock = now ?? DateTime.now();
  final today = DateTime(clock.year, clock.month, clock.day);
  final unique = <String, DividendAnnouncement>{};
  for (final event in events) {
    final date = event.calendarDate;
    if (event.symbol != stock.symbol ||
        date == null ||
        DateTime(date.year, date.month, date.day).isBefore(today) ||
        dividendAlreadyRecorded(event, dividends)) {
      continue;
    }
    if (dividendReferenceShares(stock, records, event, null) == 0) continue;
    unique[event.id] = event;
  }
  return unique.values.toList()
    ..sort((a, b) => a.calendarDate!.compareTo(b.calendarDate!));
}
