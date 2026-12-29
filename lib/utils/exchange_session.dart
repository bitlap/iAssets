import 'package:timezone/timezone.dart' as tz;

import '../models/corporate_action.dart';
import '../models/stock_model.dart';
import 'exchange_holidays.dart';
import 'market_util.dart';
import 'market_hours.dart';
import 'market_calendar.dart';
import 'us_equity_session.dart';

/// Regular-session cutoffs. A portfolio timestamp is a storage key, not
/// an exchange closing bell. Calendar arithmetic uses UTC civil dates.
abstract final class ExchangeSession {
  static String? exchangeZone(StockModel stock) {
    if (stock.isCustom) return null;
    // Providers may return a more specific venue label (e.g. NYSE Arca).
    // Trust a recognized market first, then the provider's exchange ID.
    return zoneForMarket(stock.marketType) ??
        (MarketUtil.hasUSSecurityId(stock.secid) ? 'America/New_York' : null);
  }

  static String? zoneForMarket(String market) {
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
    final minutes =
        ExchangeHolidays.specialHours(zone, day).close ??
        MarketHours.presets[zone]!.hours.close;
    return tz.TZDateTime(
      CorporateAction.location(zone),
      day.year,
      day.month,
      day.day,
      minutes ~/ 60,
      minutes % 60,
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
  final DateTime previousClose, open, close, nextOpen;
  const StockSession(this.previousClose, this.open, this.close, this.nextOpen);

  /// Recheck the day after calendar corrections. For example, a new Monday
  /// closure extends Friday's result without rewriting saved observations.
  static bool isCurrent(SessionProfit value, DateTime now) {
    if (!MarketHours.matches(value.schedule) || now.isBefore(value.start)) {
      return false;
    }
    if (value.schedule.isEmpty) return value.contains(now);
    DateTime? latest;
    for (final entry in value.schedule.split(',')) {
      final open = at(entry.split('=').first, now).open;
      if (latest == null || latest.isBefore(open)) latest = open;
    }
    return latest == value.start;
  }

  /// For an unchanged portfolio window, only suppress repeats once the
  /// previous sample was already taken after every participating close.
  static bool allClosedAt(String schedule, DateTime time) {
    if (schedule.isEmpty || !MarketHours.matches(schedule)) return false;
    for (final entry in schedule.split(',')) {
      final zone = entry.split('=').first;
      if (time.isBefore(at(zone, time).close)) return false;
    }
    return true;
  }

  // Share the official window across quotes. Each exchange holds at most
  // one entry, valid only between two opening bells (also for historical reads).
  static MarketCalendar? _calendar;
  static final _official = <String, StockSession>{};

  static StockSession at(String zone, DateTime now, {bool official = false}) {
    if (!identical(_calendar, MarketCalendar.active)) {
      _official.clear();
      _calendar = MarketCalendar.active;
    }
    final cached = _official[zone];
    if (official &&
        cached != null &&
        !now.isBefore(cached.open) &&
        now.isBefore(cached.nextOpen)) {
      return cached;
    }
    final location = CorporateAction.location(zone);
    final local = tz.TZDateTime.from(now, location);
    var day = DateTime.utc(local.year, local.month, local.day);
    final defaults = MarketHours.presets[zone]!.hours;
    final hours = official ? defaults : MarketHours.get(zone);
    DateTime stamp(DateTime d, int minutes) =>
        DateTime.fromMillisecondsSinceEpoch(
          tz.TZDateTime(
            location,
            d.year,
            d.month,
            d.day,
            minutes ~/ 60,
            minutes % 60,
          ).millisecondsSinceEpoch,
          isUtc: true,
        );
    ({DateTime open, DateTime close})? window(DateTime date) {
      final officialClose = ExchangeSession.closeOn(zone, date);
      if (officialClose == null) return null;
      final localClose = tz.TZDateTime.from(officialClose, location);
      final bell = localClose.hour * 60 + localClose.minute;
      final delayed = ExchangeHolidays.specialHours(zone, date).open;
      final requested = delayed ?? hours.open;
      final configuredClose = bell == defaults.close ? hours.close : bell;
      // An early close or late open must never produce an inverted window.
      final open = requested < configuredClose
          ? requested
          : delayed ?? defaults.open;
      final close = open < configuredClose ? configuredClose : bell;
      return (open: stamp(date, open), close: stamp(date, close));
    }

    const step = Duration(days: 1);
    var current = window(day);
    while (current == null || current.open.isAfter(now)) {
      day = day.subtract(step);
      current = window(day);
    }
    var prev = day.subtract(step), next = day.add(step);
    while (window(prev) == null) {
      prev = prev.subtract(step);
    }
    while (window(next) == null) {
      next = next.add(step);
    }
    final session = StockSession(
      window(prev)!.close,
      current.open,
      current.close,
      window(next)!.open,
    );
    if (official) _official[zone] = session;
    return session;
  }
}
