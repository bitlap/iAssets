import 'market_calendar.dart';

import 'package:timezone/timezone.dart' as tz;

import '../models/corporate_action.dart';

/// US equities regular session. Published NYSE exceptions are used for
/// 2026–2029; recurring exchange rules cover other years.
class UsEquitySession {
  const UsEquitySession(this.day, this.open, this.close);

  final String day;
  final DateTime open;
  final DateTime close;

  bool contains(DateTime instant) =>
      !instant.isBefore(open) && !instant.isAfter(close);

  static final _newYork = CorporateAction.location('America/New_York');

  static UsEquitySession? forInstant(DateTime instant) {
    final local = tz.TZDateTime.from(instant, _newYork);
    return forDate(DateTime.utc(local.year, local.month, local.day));
  }

  static UsEquitySession? forDate(DateTime civilDate) {
    final day = DateTime.utc(civilDate.year, civilDate.month, civilDate.day);
    final special = MarketCalendar.exception('America/New_York', day);
    if (day.weekday > DateTime.friday || (special?.closed ?? _closed(day))) {
      return null;
    }
    DateTime stamp(int minutes) => tz.TZDateTime(
      _newYork,
      day.year,
      day.month,
      day.day,
      minutes ~/ 60,
      minutes % 60,
    ).toUtc();
    return UsEquitySession(
      day.toIso8601String().substring(0, 10),
      stamp(special?.open ?? 570),
      stamp(
        special?.close ?? (special == null && _earlyClose(day) ? 780 : 960),
      ),
    );
  }

  UsEquitySession get previous {
    var date = DateTime.parse('${day}T00:00:00Z');
    while (true) {
      date = date.subtract(const Duration(days: 1));
      final session = forDate(date);
      if (session != null) return session;
    }
  }

  static DateTime _weekday(int year, int month, int weekday, int nth) {
    final first = DateTime.utc(year, month, 1);
    return first.add(
      Duration(days: (weekday - first.weekday) % 7 + 7 * (nth - 1)),
    );
  }

  static DateTime _observed(
    int year,
    int month,
    int day, {
    bool friday = true,
  }) {
    final date = DateTime.utc(year, month, day);
    return switch (date.weekday) {
      DateTime.saturday when friday => date.subtract(const Duration(days: 1)),
      DateTime.sunday => date.add(const Duration(days: 1)),
      _ => date,
    };
  }

  // Gregorian Easter (Meeus/Jones/Butcher), from which Good Friday is derived.
  static DateTime _goodFriday(int year) {
    final a = year % 19, b = year ~/ 100, c = year % 100;
    final d = b ~/ 4, e = b % 4, f = (b + 8) ~/ 25;
    final g = (b - f + 1) ~/ 3;
    final h = (19 * a + b - d - g + 15) % 30;
    final i = c ~/ 4, k = c % 4;
    final l = (32 + 2 * e + 2 * i - h - k) % 7;
    final m = (a + 11 * h + 22 * l) ~/ 451;
    final base = h + l - 7 * m + 114;
    return DateTime.utc(
      year,
      base ~/ 31,
      base % 31 + 1,
    ).subtract(const Duration(days: 2));
  }

  static bool _closed(DateTime date) {
    final year = date.year;
    final may31 = DateTime.utc(year, 5, 31);
    return {
      _observed(year, 1, 1, friday: false),
      _weekday(year, 1, DateTime.monday, 3),
      _weekday(year, 2, DateTime.monday, 3),
      _goodFriday(year),
      may31.subtract(Duration(days: (may31.weekday - DateTime.monday) % 7)),
      if (year >= 2022) _observed(year, 6, 19),
      _observed(year, 7, 4),
      _weekday(year, 9, DateTime.monday, 1),
      _weekday(year, 11, DateTime.thursday, 4),
      _observed(year, 12, 25),
    }.contains(date);
  }

  static bool _earlyClose(DateTime date) {
    final year = date.year;
    final dayAfterThanksgiving = _weekday(
      year,
      11,
      DateTime.thursday,
      4,
    ).add(const Duration(days: 1));
    if (date == dayAfterThanksgiving) return true;
    return (date.month == 7 && date.day == 3) ||
        (date.month == 12 && date.day == 24);
  }
}
