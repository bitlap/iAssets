import 'dart:convert';

import '../../l10n/l10n.dart';
import '../../services/notification_access.dart';
import '../../utils/date_time_util.dart';
import 'economic_calendar.dart';

/// One schedule for the device, independent of agents and report generation.
class EconomicReminders {
  EconomicReminders(this.calendar);
  final EconomicCalendar calendar;
  static const choices = [15, 30, 60];
  static Future<void> _tail = Future.value();

  Future<({int minutes, Map<String, int> events})> _read() =>
      calendar.db.run((db) {
        final row = db
            .select('SELECT minutes, events FROM economic_alerts WHERE id=1')
            .firstOrNull;
        return (
          minutes: row?['minutes'] as int? ?? 0,
          events: (jsonDecode(row?['events'] as String? ?? '{}') as Map)
              .cast<String, int>(),
        );
      });

  Future<int> minutes() async => (await _read()).minutes;

  Future<void> refresh() async {
    try {
      if (await minutes() == 0) return;
      await sync((await calendar.load()).dates);
    } catch (_) {
      // Offline or platform failure: leave the last schedule for the next resume.
    }
  }

  // A delayed refresh must observe the most recent user choice.
  Future<void> sync(List<ReleaseDate> dates, {int? lead}) {
    final next = _tail.then((_) => _apply(dates, lead));
    _tail = next.catchError((Object _) {});
    return next;
  }

  Future<void> _apply(List<ReleaseDate> dates, int? lead) async {
    final saved = await _read();
    final minutes = lead ?? saved.minutes;
    if (minutes == 0 && saved.minutes == 0) return;
    if (minutes != 0 && !choices.contains(minutes)) {
      throw ArgumentError.value(minutes);
    }
    final now = calendar.clock().millisecondsSinceEpoch;
    final events = <String, int>{
      for (final entry in saved.events.entries)
        if (entry.value <= now && int.parse(entry.key) > now)
          entry.key: entry.value,
    };
    final rows = <Map<String, String>>[];
    if (minutes > 0) {
      final grouped = <int, Set<String>>{};
      for (final date in dates) {
        (grouped[date.time.millisecondsSinceEpoch] ??= {}).add(date.code);
      }
      for (final event in grouped.keys.toList()..sort()) {
        final fire = event - Duration(minutes: minutes).inMilliseconds;
        if (fire <= now || events.containsKey('$event')) continue;
        events['$event'] = fire;
        final codes = grouped[event]!.toList()..sort();
        rows.add({
          'event': '$event',
          'time': '$fire',
          'title': L10n.t('blsCalendar'),
          'body':
              "${codes.map((c) => L10n.t('bls$c')).join(' · ')} · ${AppDateTime.timestamp(DateTime.fromMillisecondsSinceEpoch(event))}",
        });
        if (rows.length == 12) break;
      }
    }
    await NotificationAccess.channel.invokeMethod<void>('economic', rows);
    final payload = jsonEncode(events);
    await calendar.db.run(
      (db) => db.execute(
        'INSERT OR REPLACE INTO economic_alerts(id,minutes,events) VALUES(1,?,?)',
        [minutes, payload],
      ),
    );
  }
}
