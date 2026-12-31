import '../models/dividend_announcement.dart';

/// 入口、弹窗和股票卡片按同一组本地自然日判断，包含起始日，不含今天。
enum IncomeRange {
  all(null),
  days7(7),
  days30(30),
  days180(180);

  const IncomeRange(this.days);
  final int? days;
  static const initial = days30;

  bool includesPast(DateTime? date, DateTime now) {
    if (date == null) return false;
    final day = DateTime(date.year, date.month, date.day);
    final limit = days;
    return day.isBefore(DateTime(now.year, now.month, now.day)) &&
        (limit == null ||
            !day.isBefore(DateTime(now.year, now.month, now.day - limit)));
  }

  bool includesPastDividend(DividendAnnouncement event, DateTime now) =>
      _reviewable(event) && includesPast(event.paymentDate, now);

  // 核对资格与预计收益分开。缺公告日或只有参考金额也可核对。
  static bool _reviewable(DividendAnnouncement event) =>
      !(event.declaredDate?.isAfter(event.fetchedAt) ?? false);

  static bool needsPaymentDate(DividendAnnouncement event, DateTime now) =>
      event.paymentDate == null &&
      _reviewable(event) &&
      all.includesPast(
        event.exDate ?? event.recordDate ?? event.declaredDate,
        now,
      );
}
