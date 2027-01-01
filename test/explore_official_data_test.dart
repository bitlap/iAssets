import 'dart:isolate';
import 'dart:convert';
import 'dart:io';

import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_failure.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/feeds/feed_throttle.dart';
import 'package:assets/ai/feeds/official_data.dart';
import 'package:assets/ai/research/combined_sources.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/storage/research_database.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, Object> row(String year, String month, String n) => {
  'year': year,
  'period': 'M$month',
  'value': n,
};
String sample({String jobs = '100'}) => jsonEncode({
  'status': 'REQUEST_SUCCEEDED',
  'Results': {
    'series': [
      {
        'seriesID': 'CUUR0000SA0',
        'data': [
          row('2024', '01', '100'),
          row('2025', '01', '104'),
          row('2025', '13', '300'),
        ],
      },
      {
        'seriesID': 'CUSR0000SA0',
        'data': [row('2024', '12', '200'), row('2025', '01', '201')],
      },
      {
        'seriesID': 'CUUR0000SA0L1E',
        'data': [row('2024', '01', '-'), row('2025', '01', '115')],
      },
      {
        'seriesID': 'CUSR0000SA0L1E',
        'data': [row('2024', '12', '100'), row('2025', '01', '99')],
      },
      {
        'seriesID': 'CES0000000001',
        'data': [
          row('2024', '10', '95'),
          row('2024', '12', '106'),
          {
            ...row('2025', '01', jobs),
            'footnotes': [
              {'code': 'P'},
            ],
          },
        ],
      },
    ],
  },
});
String xml(int year) =>
    '''<feed xmlns:d="urn:fields"><title>DailyTreasuryYieldCurveRateData</title>
<entry><d:NEW_DATE>$year-01-03T00:00:00</d:NEW_DATE><d:BC_10YEAR>4.01</d:BC_10YEAR></entry>
<entry><d:NEW_DATE>$year-01-04T00:00:00</d:NEW_DATE><d:BC_2YEAR>4.20</d:BC_2YEAR><d:BC_10YEAR>4.01</d:BC_10YEAR><d:BC_30YEAR/></entry></feed>''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('official-');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });
  final payroll = FeedSource(OfficialData.payroll, ResearchBranch.economic);
  final cpi = FeedSource(OfficialData.cpi, ResearchBranch.economic);
  test('CPI uses exact calendar comparisons, payroll in jobs, no annual or guessed data', () {
    final events = cpi.parse(sample());
    expect(events, hasLength(1));
    final fact = events.first.fact;
    expect(fact, contains('YoY (NSA) +4.0%'));
    expect(fact, contains('MoM (SA) +0.5%'));
    expect(fact, contains('Core MoM (SA) -1.0%'));
    expect(fact, isNot(contains('Core YoY')));
    final jobs = payroll.parse(sample());
    expect(
      jobs.first.fact,
      contains('100000 jobs · MoM -6000 jobs · preliminary'),
    );
    expect(jobs[1].fact, isNot(contains('MoM')));
    expect(
      () => cpi.parse(
        '{"status":"REQUEST_NOT_PROCESSED","message":["daily threshold"]}',
      ),
      throwsA(isA<ResearchFailure>().having((e) => e.status, 'status', 429)),
    );
  });
  test(
    'BLS shares one fixed POST across agents, categories and database reopen',
    () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        expect(request.method, 'POST');
        expect(
          request.url.toString(),
          'https://api.bls.gov/publicAPI/v1/timeseries/data/',
        );
        expect(jsonDecode(request.body), {
          'seriesid': [
            'CUUR0000SA0',
            'CUSR0000SA0',
            'CUUR0000SA0L1E',
            'CUSR0000SA0L1E',
            'CES0000000001',
            'WPUFD4',
            'WPSFD4',
            'WPUFD49104',
            'WPSFD49104',
            'LNS14000000',
            'LNS11300000',
            'CES0500000003',
            'JTS000000000000000JOL',
          ],
        });
        return http.Response(sample(), 200);
      });
      for (final url in [OfficialData.cpi, OfficialData.payroll]) {
        final source = FeedSource(
          url,
          url == OfficialData.cpi
              ? ResearchBranch.economic
              : ResearchBranch.jobs,
          client: client,
          throttle: FeedThrottle(ResearchDatabase(dir)),
        );
        // The live desk owns unsendable resources. DB work must not capture
        // the refresh callback on either cache misses or cache hits.
        final receive = ReceivePort();
        addTearDown(receive.close);
        final response = await source.fetch(
          (topicId: 'private', cursor: null),
          stillLinked: () {
            receive.sendPort.send(null);
            return true;
          },
        );
        expect(
          response.events.first.fact,
          contains(url == OfficialData.cpi ? 'CPI' : 'payrolls'),
        );
      }
      expect(calls, 1);
    },
  );
  test(
    'failed BLS requests also consume a reservation, recovery after expiry',
    () async {
      final db = ResearchDatabase(dir);
      var time = DateTime.utc(2025);
      var requests = 0;
      Future<String> read(http.Request r) async {
        requests++;
        return requests == 1 ? '{}' : sample();
      }

      Future<String> fetch() => OfficialData.batch(db, read, clock: () => time);
      await expectLater(fetch(), throwsFormatException);
      await expectLater(fetch(), throwsA(isA<ResearchFailure>()));
      expect(requests, 1);
      time = time.add(const Duration(minutes: 62));
      expect(await fetch(), sample());
    },
  );
  test(
    'daily yields use Eastern year and basis points, no missing rates invented',
    () async {
      expect(OfficialData.year(DateTime.utc(2027, 1, 1, 4, 59)), 2026);
      expect(OfficialData.year(DateTime.utc(2027, 1, 1, 5)), 2027);
      final data = await OfficialData.curve(xml(2026), 2026);
      expect(data.first.headline, contains('10Y−2Y -19 bp'));
      expect(data.first.headline, isNot(contains('30Y')));
      expect(data.last.headline, isNot(contains('bp')));
      expect(
        () => OfficialData.daily(xml(2026), year: 2027),
        throwsFormatException,
      );
      expect(
        () => OfficialData.daily('<!DOCTYPE feed>${xml(2026)}'),
        throwsFormatException,
      );
    },
  );
  test('first week rolls back a missing year, never retries a 429', () async {
    final urls = <String>[];
    final source = FeedSource(
      OfficialData.yields,
      ResearchBranch.economic,
      clock: () => DateTime.utc(2027, 1, 2),
      throttle: FeedThrottle(ResearchDatabase(dir)),
      client: MockClient((r) async {
        urls.add(r.url.toString());
        return switch (urls.length) {
          1 => http.Response('', 404),
          2 => http.Response(xml(2026), 200),
          _ => http.Response('', 429, headers: {'retry-after': '90'}),
        };
      }),
    );
    const query = (topicId: '', cursor: null);
    final result = await source.fetch(query);
    expect(result.events.first.publishedAt.year, 2026);
    expect(urls, [OfficialData.annual(2027), OfficialData.annual(2026)]);
    await expectLater(
      source.fetch(query),
      throwsA(isA<ResearchFailure>().having((f) => f.status, 'status', 429)),
    );
    expect(urls, hasLength(3));
  });
  test(
    'late monthly releases and revisions notify once, no backfill notification',
    () async {
      final agent = ResearchAgent(id: 'us', name: 'US');
      await SqliteResearchStore(directory: dir).save([agent]);
      final archive = ResearchDesk(directory: dir).archive;
      final now = DateTime.utc(2025, 3).millisecondsSinceEpoch;
      final rows = payroll.parse(sample());
      expect(
        (await archive.ingest(agent, payroll.id, [rows[1]], {}, now)).updates,
        0,
      );
      expect(
        (await archive.ingest(agent, payroll.id, rows, {}, now + 1)).updates,
        1,
      );
      expect(
        (await archive.ingest(agent, payroll.id, rows, {}, now + 2)).updates,
        0,
      );
      final revised = payroll.parse(sample(jobs: '101'));
      expect(revised.first.id, rows.first.id);
      expect(
        (await archive.ingest(agent, payroll.id, revised, {}, now + 3)).updates,
        1,
      );
      expect(await archive.versions(agent.id, rows.first.id), hasLength(2));
    },
  );
  test('direct statistics take precedence over newer commentary under a source cap', () {
    final agent = ResearchAgent(
      id: 'us',
      name: 'US',
      combinedSourceLimit: 1,
      plan: ResearchPlan(
        subscriptions: [
          (
            address: OfficialData.cpi,
            branch: ResearchBranch.economic,
            purpose: 'CPI',
          ),
        ],
      ),
    );
    final selector = CombinedSources.forAgent(agent);
    final events = cpi.parse(sample());
    for (final candidate in selector.candidates({
      'other': [events.first],
      cpi.id: [events.last],
    })) {
      selector.add(candidate.key, candidate.value);
    }
    expect(selector.selected, [cpi.id]);
  });
}
