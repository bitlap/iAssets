import 'package:http/http.dart' as http;
import 'package:timezone/timezone.dart' as tz;

import '../../models/corporate_action.dart';
import '../storage/research_database.dart';
import '../core/research_failure.dart';
import 'feed_pacer.dart';
import 'feed_source.dart';
import 'feed_throttle.dart';

typedef ReleaseDate = ({String code, DateTime time});
typedef Schedule = ({
  List<ReleaseDate> dates,
  DateTime checked,
  ResearchFailure? error,
});

/// Future events remain separate from published evidence and model prompts.
class EconomicCalendar {
  EconomicCalendar(this.db, {this.client, this.clock = DateTime.now});
  final ResearchDatabase db;
  final http.Client? client;
  final DateTime Function() clock;
  static final uri = Uri.parse(
    'https://www.bls.gov/schedule/news_release/bls.ics',
  );
  static const names = {
    'Consumer Price Index': 'CPI',
    'Employment Situation': 'NFP',
    'Producer Price Index': 'PPI',
    'Job Openings and Labor Turnover Survey': 'JOLTS',
  };
  static List<ReleaseDate> parse(String text) {
    if (!text.contains('BEGIN:VCALENDAR') || !text.contains('END:VCALENDAR')) {
      throw const FormatException('BLS calendar');
    }
    final zone = CorporateAction.location('America/New_York');
    final dates = <ReleaseDate>{};
    final unfolded = text.replaceAll(RegExp(r'\r?\n[ \t]'), '');
    for (final block in unfolded.split('BEGIN:VEVENT').skip(1)) {
      if (!block.contains('END:VEVENT')) continue;
      final event = block.split('END:VEVENT').first;
      if (event.contains('STATUS:CANCELLED')) continue;
      final summary = RegExp(
        r'^SUMMARY:(.+)',
        multiLine: true,
      ).firstMatch(event)?[1]?.trim();
      final code = names[summary];
      final start = RegExp(
        r'^DTSTART(?:;TZID=(US-Eastern|US/Eastern|America/New_York))?:(\d{8}T\d{6})(Z?)\s*$',
        multiLine: true,
      ).firstMatch(event);
      if (code == null ||
          start == null ||
          (start[1] == null && start[3] != 'Z')) {
        continue;
      }
      final t = DateTime.tryParse('${start[2]}Z');
      if (t == null) continue;
      final utc = start[3] == 'Z'
          ? t
          : tz.TZDateTime(
              zone,
              t.year,
              t.month,
              t.day,
              t.hour,
              t.minute,
              t.second,
            ).toUtc();
      // TZDateTime.toLocal() uses the timezone package's configured local
      // zone, which can differ from the device. Return a native UTC instant.
      dates.add((
        code: code,
        time: DateTime.fromMillisecondsSinceEpoch(
          utc.millisecondsSinceEpoch,
          isUtc: true,
        ),
      ));
    }
    if (dates.isEmpty) throw const FormatException('Missing BLS dates');
    return dates.toList()..sort((a, b) => a.time.compareTo(b.time));
  }

  // Opening a notification resumes the app and opens the calendar together.
  static final _loading = <(String?, http.Client?), Future<Schedule>>{};
  Future<Schedule> load() {
    final key = (db.directory?.path, client);
    return _loading.putIfAbsent(
      key,
      () => _load().whenComplete(() {
        _loading.remove(key);
      }),
    );
  }

  Future<Schedule> _load() async {
    final now = clock().millisecondsSinceEpoch;
    final row = await db.run((d) {
      final saved = d
          .select('SELECT * FROM economic_calendar WHERE id=1')
          .firstOrNull;
      final checked = saved?['checked'] as int? ?? 0;
      final attempted = saved?['attempted'] as int? ?? 0;
      final fresh =
          now >= checked &&
          now - checked < const Duration(days: 1).inMilliseconds;
      final wait =
          now >= attempted &&
          now - attempted < const Duration(minutes: 10).inMilliseconds;
      if (!fresh && !wait) {
        d.execute(
          'INSERT INTO economic_calendar(id,attempted) VALUES(1,?) ON CONFLICT(id) DO UPDATE SET attempted=excluded.attempted',
          [now],
        );
      }
      return (
        text: saved?['payload'] as String?,
        checked: checked,
        attempted: attempted,
        fresh: fresh,
        wait: wait,
      );
    });
    try {
      if (row.fresh && row.text != null) {
        return (
          dates: parse(row.text!),
          checked: DateTime.fromMillisecondsSinceEpoch(row.checked),
          error: null,
        );
      }
      if (row.wait) {
        throw ResearchFailure(
          'searchRateLimitShort',
          retryAt: DateTime.fromMillisecondsSinceEpoch(row.attempted)
              .add(const Duration(minutes: 10)),
        );
      }
      final body = await FeedPacer.shared.run(
        uri.host,
        () => FeedThrottle(db, clock: clock).run(
          uri.host,
          () => researchRequest(
            http.Request('GET', uri)..headers['Accept'] = 'text/calendar',
            client: client,
          ),
        ),
      );
      final dates = parse(body);
      await db.run(
        (d) => d.execute(
          'UPDATE economic_calendar SET payload=?,checked=? WHERE id=1',
          [body, now],
        ),
      );
      return (
        dates: dates,
        checked: DateTime.fromMillisecondsSinceEpoch(now),
        error: null,
      );
    } catch (e) {
      if (row.text == null) rethrow;
      return (
        dates: parse(row.text!),
        checked: DateTime.fromMillisecondsSinceEpoch(row.checked),
        error: ResearchFailure.from(e),
      );
    }
  }
}
