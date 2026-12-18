import '../models/dividend_announcement.dart';

/// 只补一对一匹配的期次，不拼接两笔现金分配。调用方已按市场和证券隔离来源。
class DividendEnrichment {
  static bool _sameDay(DateTime? a, DateTime? b) => a != null && a == b;
  static bool _conflict(Object? a, Object? b) =>
      a != null && b != null && a != b;

  static bool _overlaps(DividendAnnouncement a, DividendAnnouncement b) =>
      a.symbol == b.symbol &&
      (_sameDay(a.exDate, b.exDate) || _sameDay(a.paymentDate, b.paymentDate));

  // 登记日只是交叉核对线索，另需同币种、可核对金额和实际除息事件。
  static bool _matches(DividendAnnouncement a, DividendAnnouncement b) {
    if (_overlaps(a, b)) return true;
    if (a.symbol != b.symbol || (a.exDate == null) == (b.exDate == null)) {
      return false;
    }
    final (issuer, other) = a.exDate == null ? (a, b) : (b, a);
    if (!issuer.hasCashAmount ||
        other.displayAmount == null ||
        issuer.paymentDate == null ||
        !_sameDay(issuer.recordDate, other.exDate) ||
        other.currency != issuer.currency) {
      return false;
    }
    final ex = other.exDate!;
    final pay = issuer.paymentDate!;
    return !pay.isBefore(ex) &&
        !pay.isAfter(DateTime(ex.year, ex.month, ex.day + 7)) &&
        _consistentAmount(issuer, other);
  }

  static bool _consistentAmount(
    DividendAnnouncement a,
    DividendAnnouncement b,
  ) {
    final x = a.displayAmount ?? a.amount, y = b.displayAmount ?? b.amount;
    if (x == null || y == null || x == y) return true;
    if (a.isEstimate == b.isEstimate) return false;
    // Chart 经常只保留三位小数。容差只用于校验，绝不把参考值写回原始金额。
    final chart = a.isEstimate ? x : y;
    return (chart * 1000 - (chart * 1000).round()).abs() < 1e-8 &&
        (x - y).abs() <= 0.000500000001 &&
        (x - y).abs() <= (a.isEstimate ? y : x).abs() * 0.01;
  }

  static DividendAnnouncement _fill(
    DividendAnnouncement a,
    DividendAnnouncement b,
    bool datesOnly,
  ) {
    if ((datesOnly && a.displayAmount == null) ||
        a.source == b.source ||
        a.hasMultipleAmounts ||
        b.hasMultipleAmounts ||
        (a.description != null && !a.hasCashAmount) ||
        (b.description != null && !b.hasCashAmount) ||
        _conflict(a.currency, b.currency) ||
        _conflict(a.paymentDate, b.paymentDate) ||
        _conflict(a.exDate, b.exDate) ||
        _conflict(a.declaredDate, b.declaredDate) ||
        _conflict(a.recordDate, b.recordDate) ||
        !_consistentAmount(a, b)) {
      return a;
    }
    final ex = a.exDate ?? b.exDate,
        pay = a.paymentDate ?? b.paymentDate,
        declared = a.declaredDate ?? b.declaredDate,
        record = a.recordDate ?? b.recordDate;
    if ((ex != null && pay != null && ex.isAfter(pay)) ||
        (declared != null && (ex ?? pay)!.isBefore(declared))) {
      return a;
    }
    // 保留冲突组成和复杂方案的原文，不能将其他来源的合计当作单笔股息。
    final takeAmount =
        !datesOnly &&
        !a.hasCashAmount &&
        (a.amount == null || a.amount == b.amount) &&
        b.hasCashAmount;
    final takeEstimate =
        !datesOnly && a.amount == null && !a.isEstimate && b.isEstimate;
    if (ex == a.exDate &&
        pay == a.paymentDate &&
        declared == a.declaredDate &&
        record == a.recordDate &&
        !takeAmount &&
        !takeEstimate) {
      return a;
    }
    return DividendAnnouncement(
      symbol: a.symbol,
      source: a.source,
      sourceUrl: a.sourceUrl,
      fetchedAt: a.fetchedAt,
      description: a.description,
      exDate: ex,
      paymentDate: pay,
      declaredDate: declared,
      recordDate: record,
      currency:
          a.currency ?? ((takeAmount || takeEstimate) ? b.currency : null),
      amount: takeAmount ? b.amount : a.amount,
      estimatedAmount: takeAmount
          ? null
          : takeEstimate
          ? b.estimatedAmount
          : a.estimatedAmount,
      additionalSources: {
        ...a.additionalSources,
        for (final entry in b.sources.entries)
          if (entry.key != a.source) entry.key: entry.value,
      },
    );
  }

  /// 可选地追加未覆盖的期次。同一来源内部存在冲突时由服务按原规则处理。
  static bool merge(
    List<DividendAnnouncement> rows,
    Iterable<DividendAnnouncement> candidates, {
    bool Function(DividendAnnouncement)? append,
    bool datesOnly = false,
  }) {
    final incoming = candidates.toList();
    final matched = <int, List<int>>{};
    final used = <int>{};
    final repeated = <int>{};
    for (final (j, b) in incoming.indexed) {
      for (final (i, a) in rows.indexed) {
        if (!_matches(a, b)) continue;
        (matched[i] ??= []).add(j);
        if (!used.add(j)) repeated.add(j);
      }
    }
    var changed = false;
    for (final entry in matched.entries) {
      final j = entry.value.singleOrNull;
      if (j == null || repeated.contains(j)) continue;
      final i = entry.key;
      final next = _fill(rows[i], incoming[j], datesOnly);
      if (!identical(rows[i], next)) {
        rows[i] = next;
        changed = true;
      }
    }
    if (append != null) {
      for (final (j, b) in incoming.indexed) {
        if (!used.contains(j) && append(b)) {
          rows.add(b);
          changed = true;
        }
      }
    }
    return changed;
  }
}
