import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'market_calendar_data.dart';
import 'market_hours.dart';

typedef SessionException = ({bool closed, int? open, int? close});

/// A complete set of dated exceptions to regular exchange rules.
final class MarketCalendar {
  MarketCalendar._(this.version, this._markets);
  final int version;
  final Map<String, Map<int, SessionException>> _markets;
  static final bundled = parse(jsonDecode(bundledCalendar));
  static MarketCalendar _active = bundled;
  static MarketCalendar get active => _active;
  static SessionException? exception(String zone, DateTime day) =>
      active._markets[zone]?[day.year * 10000 + day.month * 100 + day.day];

  static void install(MarketCalendar next) {
    if (next.version <= active.version) return;
    _replace(next);
  }

  @visibleForTesting
  static void resetForTest() => _replace(bundled);

  static void _replace(MarketCalendar next) {
    final changed = {
      for (final zone in MarketHours.presets.keys)
        if (!mapEquals(_active._markets[zone], next._markets[zone])) zone,
    };
    _active = next;
    if (changed.isNotEmpty) MarketHours.calendarChanged(changed);
  }

  static MarketCalendar parse(Object? json) {
    Never invalid() => throw const FormatException('Invalid exchange calendar');
    if (json is! Map ||
        json.length != 3 ||
        json['schema'] is! int ||
        json['schema'] != 1) {
      invalid();
    }
    final version = json['version'], markets = json['markets'];
    if (version is! int ||
        version <= 0 ||
        version > 9999999999 ||
        markets is! Map ||
        markets.length != MarketHours.presets.length) {
      invalid();
    }
    final result = <String, Map<int, SessionException>>{};
    for (final zone in MarketHours.presets.keys) {
      final entries = markets[zone];
      if (entries is! Map || entries.isEmpty) invalid();
      final days = result[zone] = <int, SessionException>{};
      final defaults = MarketHours.presets[zone]!.hours;
      final perYear = <int, int>{};
      for (final row in entries.entries) {
        final date = row.key, rule = row.value;
        if (date is! String || !RegExp(r'^20\d\d-\d\d-\d\d$').hasMatch(date)) {
          invalid();
        }
        final day = DateTime.tryParse('${date}T00:00Z');
        if (day == null ||
            !day.toIso8601String().startsWith(date) ||
            day.weekday > 5) {
          invalid();
        }
        final key = day.year * 10000 + day.month * 100 + day.day;
        if ((perYear.update(day.year, (n) => n + 1, ifAbsent: () => 1)) > 65) {
          invalid();
        }
        if (rule == 'closed' || rule == 'regular') {
          days[key] = (closed: rule == 'closed', open: null, close: null);
          continue;
        }
        if (rule is! Map ||
            rule.isEmpty ||
            rule.keys.any((k) => k != 'open' && k != 'close')) {
          invalid();
        }
        int? minutes(String k) {
          if (!rule.containsKey(k)) return null;
          final time = rule[k];
          if (time is! String ||
              !RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(time)) {
            invalid();
          }
          return int.parse(time.substring(0, 2)) * 60 +
              int.parse(time.substring(3));
        }

        final open = minutes('open'), close = minutes('close');
        if ((open ?? defaults.open) >= (close ?? defaults.close)) invalid();
        days[key] = (closed: false, open: open, close: close);
      }
    }
    return MarketCalendar._(version, result);
  }

  // A correction uses "regular" explicitly. Never lose dates on a partial download.
  bool sameRules(MarketCalendar other) => _markets.keys.every(
    (zone) => mapEquals(_markets[zone], other._markets[zone]),
  );
  bool covers(MarketCalendar previous) => previous._markets.entries.every(
    (market) => market.value.keys.every(_markets[market.key]!.containsKey),
  );
}
