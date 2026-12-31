import 'package:decimal/decimal.dart';

import '../models/dividend_announcement.dart';
import '../models/stock_model.dart';
import 'income_review.dart';
import 'stock_calculator.dart';
import 'currency_util.dart';

/// 仅在公告详情和登记表单之间传递，保存时表单创建普通到账记录。
class DividendRegistrationDraft extends DividendRecord {
  final bool approximate;
  DividendRegistrationDraft({
    required this.approximate,
    required super.date,
    required super.amount,
    required super.shares,
    required super.taxRate,
    required super.currency,
    required super.announcementId,
  });
}

/// 手工校正、来源单价与仅供显示的参考值分开处理。校正不会改变公告核验状态。
class DividendProjection {
  final DividendAnnouncement row;
  final DividendEstimateOverride? estimate;
  const DividendProjection(this.row, this.estimate);

  bool get manual => estimate?.amount != null;
  bool get needsAmountReview => !manual && row.hasMultipleAmounts;
  bool get approximate => !manual && row.isEstimate;
  String? get currency => manual ? estimate!.currency : row.currency;
  double? get amount => estimate?.amount ?? row.displayAmount;
  double? get registerAmount => approximate ? null : amount;

  Decimal? _gross(double? shares) {
    final price = amount;
    if (shares == null || price == null) return null;
    return Decimal.parse(price.toString()) * Decimal.parse(shares.toString());
  }

  double? gross(double? shares) => _gross(shares)?.toDouble();
  double? net(double? shares) {
    final tax = estimate?.taxRate;
    final before = _gross(shares);
    if (tax == null || before == null) return null;
    return (before * (Decimal.one - Decimal.parse(tax.toString()))).toDouble();
  }

  String? perShareText({bool exact = false}) {
    final price = amount;
    if (price == null) return null;
    final text = exact || manual
        ? CurrencyUtil.moneyFromNumericText(
            CurrencyUtil.formatExactDecimal(price, grouped: false),
            currency!,
          )
        : CurrencyUtil.formatMoney(price, currency!, digits: 4);
    return approximate ? '≈ $text' : text;
  }
}

String? dividendPerShareText(DividendAnnouncement row, {bool exact = false}) =>
    DividendProjection(row, null).perShareText(exact: exact);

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
  if (override?.shares != null && override!.isValid) return override.shares;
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
  if (records.any((r) => r.changesPosition)) return null;
  return StockCalculator.calculateRecordStats(before).currentShares;
}

bool dividendAlreadyRecorded(
  DividendAnnouncement announcement,
  List<DividendRecord> records,
) => records.any(
  (r) =>
      r.announcementId == announcement.id ||
      (r.announcementId != null &&
          r.announcementId == announcement.paymentId) ||
      (announcement.paymentDate != null &&
          r.date.year == announcement.paymentDate!.year &&
          r.date.month == announcement.paymentDate!.month &&
          r.date.day == announcement.paymentDate!.day &&
          r.currency == announcement.currency &&
          announcement.amount != null &&
          (r.amount - announcement.amount!).abs() < 1e-8),
);

/// 股票卡片按本地自然日展示，收益日历独立选择时间范围。
bool upcomingStockAction(DateTime date, DateTime today) =>
    isUpcomingDividendDate(date, today, 90);

bool stockSplitInWindow(DateTime date, DateTime today) =>
    IncomeRange.initial.includesPast(date, today) ||
    upcomingStockAction(date, today);

/// 证券共用公告。是否需要提醒取决于本次持仓的交易、校正与到账记录。
List<DividendAnnouncement> stockDividendActions(
  StockModel stock,
  List<OperationRecord> records,
  List<DividendRecord> dividends,
  List<DividendAnnouncement> events, {
  DateTime? now,
  Map<String, DividendEstimateOverride> estimates = const {},
}) {
  if (stock.shares <= 0) return [];
  final clock = now ?? DateTime.now();
  final today = DateTime(clock.year, clock.month, clock.day);
  final unique = <String, DividendAnnouncement>{};
  for (final event in events) {
    final date = event.noticeDate;
    if (event.symbol != stock.symbol ||
        date == null ||
        (!upcomingStockAction(date, today) &&
            !IncomeRange.initial.includesPastDividend(event, today)) ||
        dividendAlreadyRecorded(event, dividends)) {
      continue;
    }
    final estimate = event.estimateIn(estimates, positionId: stock.positionId);
    if (dividendReferenceShares(stock, records, event, estimate) == 0) continue;
    unique[event.id] = event;
  }
  return unique.values.toList()
    ..sort((a, b) => a.noticeDate!.compareTo(b.noticeDate!));
}
