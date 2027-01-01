import 'dart:convert';
import 'dart:io';

import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/feeds/economic_calendar.dart';
import 'package:assets/ai/feeds/sec_facts.dart';
import 'package:assets/ai/feeds/statistic_labels.dart';
import 'package:assets/ai/feeds/official_data.dart';
import 'package:assets/ai/storage/research_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const schedule = '''BEGIN:VCALENDAR
BEGIN:VEVENT
DTSTART;TZID=US-Eastern:20270707T083000
SUMMARY:Consumer Price Index
END:VEVENT
BEGIN:VEVENT
DTSTART;TZID=US-Eastern:20270108T083000
SUMMARY:Employment Situation
END:VEVENT
BEGIN:VEVENT
DTSTART;TZID=US-Eastern:20270110T083000
SUMMARY:Producer Price Index
STATUS:CANCELLED
END:VEVENT
END:VCALENDAR''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'local statistics keep source names, signs, units and original English',
    () {
      const text =
          'Cash Inc. · 10-Q · Quarter ended 2026-06-30 · Net income -1,200 USD';
      expect(
        StatisticLabels.local(text, 'zh-Hans'),
        'Cash Inc. · 10-Q · 季度截至 2026-06-30 · 净利润 -1,200 美元',
      );
      expect(StatisticLabels.local(text, 'en'), isNull);
      expect(
        StatisticLabels.local('US Treasury real yields · 5Y -0.1%', 'zh-Hant'),
        '美債實質殖利率 · 5Y -0.1%',
      );
    },
  );
  test(
    'resume and calendar share one request without a cooldown error',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      var count = 0;
      final client = MockClient((_) async {
        count++;
        return http.Response(schedule, 200);
      });
      final results = await Future.wait([
        for (var i = 0; i < 2; i++)
          EconomicCalendar(ResearchDatabase(dir), client: client).load(),
      ]);
      expect(count, 1);
      expect(
        results.every((s) => s.error == null && s.dates.length == 2),
        isTrue,
      );
    },
  );
  test('BLS release dates honor EST, EDT, cancellations and sorting', () {
    final dates = EconomicCalendar.parse(schedule.replaceAll('\n', '\r\n'));
    expect(dates, [
      (code: 'NFP', time: DateTime.utc(2027, 1, 8, 13, 30)),
      (code: 'CPI', time: DateTime.utc(2027, 7, 7, 12, 30)),
    ]);
    expect(
      () => EconomicCalendar.parse('Access Denied'),
      throwsFormatException,
    );
  });
  test('calendar cache survives restart, keeps schedule after failed refresh and limits retries', () async {
    final dir = await Directory.systemTemp.createTemp('bls-schedule');
    addTearDown(() => dir.delete(recursive: true));
    var now = DateTime.utc(2027);
    var calls = 0;
    final client = MockClient((r) async {
      expect(r.headers['Accept'], 'text/calendar');
      return ++calls == 1
          ? http.Response(schedule, 200)
          : http.Response('unavailable', 503);
    });
    Future<Schedule> fetch() => EconomicCalendar(
      ResearchDatabase(dir),
      client: client,
      clock: () => now,
    ).load();
    final first = await fetch();
    expect(first.dates, hasLength(2));
    expect((await fetch()).error, isNull);
    expect(calls, 1);
    now = now.add(const Duration(days: 1));
    expect((await fetch()).error, isNotNull);
    expect((await fetch()).dates, first.dates);
    expect(calls, 2);
  });
  test('real curve keeps negative yields and uses TC, never nominal spread', () {
    const xml =
        '<feed xmlns:d="urn:fields"><title>DailyTreasuryRealYieldCurveRateData</title><entry><d:NEW_DATE>2026-11-03</d:NEW_DATE><d:TC_10YEAR>-0.20</d:TC_10YEAR><d:BC_10YEAR>4.6</d:BC_10YEAR></entry></feed>';
    final feed = FeedSource(OfficialData.realYields, ResearchBranch.economic);
    final item = feed.parse(xml).single;
    expect(item.fact, contains('10Y -0.20%'));
    expect(item.fact, isNot(contains('bp')));
    expect(item.source.toString(), startsWith(OfficialData.realYields));
    expect(() => OfficialData.daily(xml), throwsFormatException);
  });
  test('rate, wage, opening and core PPI units', () {
    final body = jsonEncode({
      'status': 'REQUEST_SUCCEEDED',
      'Results': {
        'series': [
          for (final id in [
            'LNS14000000',
            'LNS11300000',
            'CES0500000003',
            'JTS000000000000000JOL',
            'WPUFD4',
            'WPSFD4',
            'WPUFD49104',
            'WPSFD49104',
          ])
            {
              'seriesID': id,
              'data': [
                for (final r in [
                  ('2026', 'M02', '5'),
                  ('2026', 'M01', '4'),
                  ('2025', 'M02', '4'),
                ])
                  {'year': r.$1, 'period': r.$2, 'value': r.$3},
              ],
            },
        ],
      },
    });
    String latest(String url) => OfficialData.monthly(url, body).first.headline;
    expect(latest(OfficialData.jobless), contains('+1.0 pp'));
    expect(latest(OfficialData.participation), contains('5.0%'));
    expect(latest(OfficialData.openings), contains('+1000 openings'));
    expect(latest(OfficialData.wages), contains('USD 5.00'));
    expect(latest(OfficialData.ppi), contains('Core MoM (SA) +25.0%'));
    expect(latest(OfficialData.ppi), contains('Core YoY (NSA) +25.0%'));
  });
  test('Company Facts verifies CIK, keeps quarter and USD, ignores YTD and prior-year comparatives', () async {
    const cik = '0000320193';
    const row = {
      'form': '10-Q',
      'accn': '0000320193-26-000002',
      'end': '2026-06-30',
      'filed': '2026-08-03',
    };
    final json = jsonEncode({
      'cik': 320193,
      'entityName': 'Apple Inc.',
      'facts': {
        'us-gaap': {
          'Revenues': {
            'units': {
              'USD': [
                {...row, 'start': '2026-04-01', 'val': 20},
                {...row, 'start': '2026-01-01', 'val': 400},
                {
                  ...row,
                  'start': '2025-04-01',
                  'end': '2025-06-30',
                  'val': 300,
                },
              ],
            },
          },
          'Assets': {
            'units': {
              'USD': [
                {...row, 'val': 15},
              ],
              'EUR': [
                {...row, 'val': 45},
              ],
            },
          },
        },
      },
    });
    await expectLater(
      SecFacts.parse(json, '0000320192'),
      throwsFormatException,
    );
    final feed = FeedSource(
      SecFacts.url(cik),
      ResearchBranch.company,
      client: MockClient((r) async {
        expect(r.headers['User-Agent'], contains('iAssets'));
        return http.Response(json, 200);
      }),
    );
    final event = (await feed.fetch((topicId: 'private', cursor: null)))
        .events
        .single;
    expect(event.fact, contains('Revenue 20 USD · Assets 15 USD'));
    expect(event.source.host, 'www.sec.gov');
    expect(feed.minimumCacheHours, 24);
    expect(SecFacts.cik('${SecFacts.url(cik)}?key=bad'), isNull);
  });
}
