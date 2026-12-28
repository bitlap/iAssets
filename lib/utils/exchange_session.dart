import 'package:timezone/timezone.dart' as tz;

import '../models/corporate_action.dart';
import '../models/stock_model.dart';
import 'exchange_holidays.dart';
import 'market_util.dart';
import 'us_equity_session.dart';

/// Regular-session cutoffs. A portfolio timestamp is a storage key, not
/// an exchange closing bell. Calendar arithmetic uses UTC civil dates.
abstract final class ExchangeSession {
  static String? exchangeZone(StockModel stock) {
    if (stock.isCustom) return null;
    final market = stock.marketType;
    if (MarketUtil.isChineseMarket(market)) return 'Asia/Shanghai';
    if (MarketUtil.isUSMarket(market) ||
        market == MarketUtil.exchangeOTCBB ||
        market == MarketUtil.searchMarketPink) {
      return 'America/New_York';
    }
    return switch (MarketUtil.currencyForMarket(market)) {
      'HKD' => 'Asia/Hong_Kong',
      'JPY' => 'Asia/Tokyo',
      'KRW' => 'Asia/Seoul',
      'GBP' => 'Europe/London',
      _ => null,
    };
  }

  static DateTime? closeOn(String zone, DateTime day) {
    if (zone == 'America/New_York') return UsEquitySession.forDate(day)?.close;
    if (ExchangeHolidays.closed(zone, day)) return null;
    final md = day.month * 100 + day.day;
    final date = day.year * 10000 + md;
    final (hour, minute) = switch (zone) {
      'Asia/Shanghai' => (15, 0),
      'Asia/Hong_Kong' => (
        md == 1224 ||
                md == 1231 ||
                const {20250128, 20260216, 20270205}.contains(date)
            ? 12
            : 16,
        0,
      ),
      'Asia/Tokyo' => (15, date < 20241105 ? 0 : 30),
      'Asia/Seoul' => (const {20251113, 20261119}.contains(date) ? 16 : 15, 30),
      'Europe/London' => (md == 1224 || md == 1231 ? 12 : 16, 30),
      _ => throw ArgumentError.value(zone),
    };
    return tz.TZDateTime(
      CorporateAction.location(zone),
      day.year,
      day.month,
      day.day,
      hour,
      minute,
    ).toUtc();
  }

  // In every supported zone the session closes on the same UTC civil day.
  static DateTime boundary(
    String zone,
    DateTime instant, {
    required bool forward,
  }) {
    final utc = instant.toUtc();
    var day = DateTime.utc(utc.year, utc.month, utc.day);
    while (true) {
      final close = closeOn(zone, day);
      if (close != null &&
          (forward ? !close.isBefore(instant) : !close.isAfter(instant))) {
        return close;
      }
      day = day.add(Duration(days: forward ? 1 : -1));
    }
  }

  static DateTime recognizedAt(StockModel stock, DateTime time) {
    final zone = exchangeZone(stock);
    return zone == null ? time : boundary(zone, time, forward: true);
  }
}

/// The most recently opened session remains visible until the next open.
class StockSession {
  final DateTime previousClose, open, nextOpen;
  const StockSession(this.previousClose, this.open, this.nextOpen);

  static StockSession at(String zone, DateTime now) {
    final location = CorporateAction.location(zone);
    final local = tz.TZDateTime.from(now, location);
    var day = DateTime.utc(local.year, local.month, local.day);
    DateTime? opening(DateTime date) {
      if (zone == 'America/New_York') {
        return UsEquitySession.forDate(date)?.open;
      }
      if (ExchangeSession.closeOn(zone, date) == null) return null;
      final (hour, minute) = switch (zone) {
        'Asia/Hong_Kong' || 'Asia/Shanghai' => (9, 30),
        'Europe/London' => (8, 0),
        _ => (9, 0),
      };
      return tz.TZDateTime(
        location,
        date.year,
        date.month,
        date.day,
        hour,
        minute,
      ).toUtc();
    }

    const step = Duration(days: 1);
    var start = opening(day);
    while (start == null || start.isAfter(now)) {
      day = day.subtract(step);
      start = opening(day);
    }
    final previous = ExchangeSession.boundary(zone, start, forward: false);
    DateTime? next;
    do {
      day = day.add(step);
      next = opening(day);
    } while (next == null);
    return StockSession(previous, start, next);
  }
}
