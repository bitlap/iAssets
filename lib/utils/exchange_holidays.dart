import 'market_calendar.dart';
import 'us_equity_session.dart';

/// Exchange-local civil days. Half days are sessions. Unknown weekdays must
/// never be inferred closed from a missing quote. See docs/sync-storage.md.
abstract final class ExchangeHolidays {
  static bool closed(String? zone, DateTime day) {
    if (zone == null) return false;
    if (day.weekday > DateTime.friday) return true;
    if (zone == 'America/New_York') return UsEquitySession.forDate(day) == null;
    return MarketCalendar.exception(zone, day)?.closed ?? false;
  }

  // Explicit exceptions use the exchange date. A missing side keeps the
  // regular setting. Do not infer delayed sessions from future exam dates.
  static ({int? open, int? close}) specialHours(String zone, DateTime day) {
    final special = MarketCalendar.exception(zone, day);
    if (special != null) return (open: special.open, close: special.close);
    final md = day.month * 100 + day.day;
    return switch (zone) {
      'Asia/Hong_Kong' when md == 1224 || md == 1231 => (
        open: null,
        close: 720,
      ),
      'Asia/Tokyo' when day.isBefore(DateTime.utc(2024, 11, 5)) => (
        open: null,
        close: 900,
      ),
      'Europe/London' when md == 1224 || md == 1231 => (open: null, close: 750),
      _ => (open: null, close: null),
    };
  }
}
