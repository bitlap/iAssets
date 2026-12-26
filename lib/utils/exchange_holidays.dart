import 'us_equity_session.dart';

/// Exchange-local civil days. Half days are sessions. Unknown weekdays must
/// never be inferred closed from a missing quote. See docs/sync-storage.md.
abstract final class ExchangeHolidays {
  static bool closed(String? zone, DateTime day) {
    if (zone == null) return false;
    if (day.weekday > DateTime.friday) return true;
    if (zone == 'America/New_York') return UsEquitySession.forDate(day) == null;
    return _days[zone]?[day.year]?.contains(day.month * 100 + day.day) ?? false;
  }

  // Weekdays only, MMDD. Include the previous year for manual backfill.
  // dart format off
  static const _days = <String, Map<int, Set<int>>>{
    'Asia/Shanghai': {
      2025: {101, 128, 129, 130, 131, 203, 204, 404, 501, 502, 505, 602, 1001, 1002, 1003, 1006, 1007, 1008},
      2026: {101, 102, 216, 217, 218, 219, 220, 223, 406, 501, 504, 505, 619, 925, 1001, 1002, 1005, 1006, 1007},
      2027: {101, 205, 208, 209, 210, 211, 212, 405, 503, 504, 505, 609, 915, 1001, 1004, 1005, 1006, 1007},
    },
    'Asia/Hong_Kong': {
      2025: {101, 129, 130, 131, 404, 418, 421, 501, 505, 701, 1001, 1007, 1029, 1225, 1226},
      2026: {101, 217, 218, 219, 403, 406, 407, 501, 525, 619, 701, 1001, 1019, 1225},
      2027: {101, 208, 209, 326, 329, 405, 513, 609, 701, 916, 1001, 1008, 1227},
    },
    'Asia/Tokyo': {
      2025: {101, 102, 103, 113, 211, 224, 320, 429, 505, 506, 721, 811, 915, 923, 1013, 1103, 1124, 1231},
      2026: {101, 102, 112, 211, 223, 320, 429, 504, 505, 506, 720, 811, 921, 922, 923, 1012, 1103, 1123, 1231},
      2027: {101, 111, 211, 223, 322, 429, 503, 504, 505, 719, 811, 920, 923, 1011, 1103, 1123, 1231},
    },
    'Asia/Seoul': {
      2025: {101, 127, 128, 129, 130, 303, 501, 505, 506, 603, 606, 815, 1003, 1006, 1007, 1008, 1009, 1225, 1231},
      2026: {101, 216, 217, 218, 302, 501, 505, 525, 603, 717, 817, 924, 925, 1005, 1009, 1225, 1231},
      2027: {101, 208, 209, 301, 503, 505, 513, 719, 816, 914, 915, 916, 1004, 1011, 1227, 1231},
    },
    'Europe/London': {
      2025: {101, 418, 421, 505, 526, 825, 1225, 1226},
      2026: {101, 403, 406, 504, 525, 831, 1225, 1228},
      2027: {101, 326, 329, 503, 531, 830, 1227, 1228},
    },
  };
  // dart format on
}
