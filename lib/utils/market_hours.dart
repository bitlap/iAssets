import 'package:flutter/foundation.dart';

typedef Hours = ({int open, int close});

/// Minutes from exchange-local midnight. Store one atomic pair per market.
abstract final class MarketHours {
  static const presets = {
    'America/New_York': (
      label: 'marketUS',
      city: 'marketCityUS',
      hours: (open: 570, close: 960),
    ),
    'Asia/Shanghai': (
      label: 'marketCN',
      city: 'marketCityCN',
      hours: (open: 570, close: 900),
    ),
    'Asia/Hong_Kong': (
      label: 'marketHK',
      city: 'marketCityHK',
      hours: (open: 570, close: 960),
    ),
    'Asia/Tokyo': (
      label: 'marketJP',
      city: 'marketCityJP',
      hours: (open: 540, close: 930),
    ),
    'Asia/Seoul': (
      label: 'marketKR',
      city: 'marketCityKR',
      hours: (open: 540, close: 930),
    ),
    'Europe/London': (
      label: 'marketUK',
      city: 'marketCityUK',
      hours: (open: 480, close: 990),
    ),
  };
  static String format(int m) =>
      '${(m ~/ 60).toString().padLeft(2, "0")}:${(m % 60).toString().padLeft(2, "0")}';
  static String key(String zone) => 'hours_${presets[zone]!.label}';
  static final revision = ValueNotifier<int>(0);
  static Map<String, Hours> _custom = {};
  static Hours get(String zone) => _custom[zone] ?? presets[zone]!.hours;
  static Set<String> _changed = {};
  static bool changed(String? zone) => _changed.contains(zone);
  static String _entry(String zone) {
    final h = get(zone);
    return '$zone=${h.open}-${h.close}';
  }

  static String signature(Iterable<String> markets) {
    final zones = markets.toSet();
    return presets.keys.where(zones.contains).map(_entry).join(',');
  }

  static bool matches(String signature) {
    if (signature.isEmpty) return _custom.isEmpty;
    return signature.split(',').every((entry) {
      final zone = entry.split('=').first;
      return presets.containsKey(zone) && entry == _entry(zone);
    });
  }

  static bool valid(Hours h) =>
      h.open >= 0 && h.open < h.close && h.close < 1440;
  static Hours? decode(Object? value) {
    if (value case [int open, int close]) {
      final h = (open: open, close: close);
      if (valid(h)) return h;
    }
    return null;
  }

  static void calendarChanged(Set<String> zones) {
    _changed = zones;
    revision.value++;
  }

  static void apply(Map<String, dynamic> settings) {
    final next = <String, Hours>{};
    for (final zone in presets.keys) {
      final h = decode(settings[key(zone)]);
      if (h != null && h != presets[zone]!.hours) next[zone] = h;
    }
    if (mapEquals(next, _custom)) return;
    _changed = presets.keys
        .where((zone) => _custom[zone] != next[zone])
        .toSet();
    _custom = next;
    revision.value++;
  }
}
