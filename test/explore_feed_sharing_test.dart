import 'dart:io';
import 'dart:math';

import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/core/research_failure.dart';
import 'package:assets/ai/feeds/company_search.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/feeds/feed_throttle.dart';
import 'package:assets/ai/feeds/sec_filings.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/storage/research_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late DateTime now;
  FeedThrottle gate() =>
      FeedThrottle(ResearchDatabase(dir), clock: () => now, random: Random(7));
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('feed-shared-');
    now = DateTime.fromMillisecondsSinceEpoch(
      DateTime.now().millisecondsSinceEpoch,
    );
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });

  test('GDELT serializes starts across engines and persists exponential cooldown until success', () async {
    const host = CompanySearch.host;
    final waits = await Future.wait([
      gate().reserve(host),
      gate().reserve(host),
    ]);
    expect(waits.where((v) => v == Duration.zero), hasLength(1));
    expect(
      waits.singleWhere((v) => v > Duration.zero).inSeconds,
      inInclusiveRange(15, 20),
    );
    for (final minutes in [5, 15, 30, 60, 60]) {
      final failure = await gate().block(
        host,
        ResearchFailure.httpStatus(429, now: now),
      );
      expect(failure.retryAt, now.add(Duration(minutes: minutes)));
      await expectLater(
        gate().run(host, () async => fail('blocked')),
        throwsA(
          isA<ResearchFailure>().having(
            (e) => e.retryAt,
            'deadline',
            failure.retryAt,
          ),
        ),
      );
      expect(await gate().reserve('www.sec.gov'), Duration.zero);
      now = failure.retryAt!;
    }
    await gate().run(host, () async => true);
    now = now.add(const Duration(seconds: 21));
    expect(
      (await gate().block(
        host,
        ResearchFailure.httpStatus(429, now: now),
      )).retryAt,
      now.add(const Duration(minutes: 5)),
    );
  });
  test('Retry-After can extend but never shorten the cooldown', () async {
    for (final host in [CompanySearch.host, 'example.org']) {
      final failure = await gate().block(
        host,
        ResearchFailure.httpStatus(429, now: now, retryAfter: '7200'),
      );
      expect(failure.retryAt, now.add(const Duration(hours: 2)));
      await expectLater(gate().reserve(host), throwsA(isA<ResearchFailure>()));
    }
  });
  test('GDELT text limit response is persisted as a 429', () async {
    final f = FeedSource(
      CompanySearch.url('demo').toString(),
      ResearchBranch.company,
      throttle: gate(),
      client: MockClient(
        (_) async =>
            http.Response('Please limit requests to one every 5 seconds', 200),
      ),
    );
    await expectLater(
      f.fetch((topicId: '', cursor: null)),
      throwsA(isA<ResearchFailure>().having((e) => e.status, 'status', 429)),
    );
    await expectLater(
      gate().reserve(CompanySearch.host),
      throwsA(isA<ResearchFailure>()),
    );
  });
  test('EDGAR reads a filing title with company context, not metadata as an excerpt', () async {
    final f = FeedSource(
      SecFilings.url('0000077476').toString(),
      ResearchBranch.company,
      throttle: gate(),
      client: MockClient((req) async {
        expect(req.headers['user-agent'], contains('iAssets'));
        return http.Response(
          '''<feed xmlns="http://www.w3.org/2005/Atom"><title>PEPSICO INC (0000077476)</title>
 <entry><title>10-Q - Quarterly report</title><link href="https://www.sec.gov/Archives/edgar/data/77476/example.htm"/><id>urn:1</id><updated>2025-01-01T10:00:00-05:00</updated><summary>unneeded</summary></entry>
 <entry><title>Not a filing</title><link href="https://example.com/a"/><updated>2025-01-01T10:00:00-05:00</updated></entry></feed>''',
          200,
        );
      }),
    );
    final result = await f.fetch((topicId: '', cursor: null));
    expect(
      result.events.single.fact,
      contains('PEPSICO INC (0000077476) · 10-Q'),
    );
    expect(f.excerpts, isEmpty);
    expect(
      () => f.parse('<feed><title>Wrong company (0000000001)</title></feed>'),
      throwsFormatException,
    );
  });
  test('restart reuses only the latest public batch, including shared one-hour manual success', () async {
    const feed = (
      branch: ResearchBranch.company,
      address: 'https://example.org/news',
      purpose: 'Test',
    );
    ResearchAgent agent(String id) => ResearchAgent(
      id: id,
      name: id,
      plan: const ResearchPlan(subscriptions: [feed]),
    );
    int requests = 0;
    ResearchDesk open() => ResearchDesk(
      directory: dir,
      fetcher: (f) async {
        requests++;
        return [
          (
            id: 'item$requests',
            fact: 'Headline $requests',
            branch: f.branch,
            version: 1,
            publishedAt: now,
            source: Uri.parse('https://example.org/$requests'),
          ),
        ];
      },
    );
    final first = open();
    await first.refresh(agent('a'), onOpen: true);
    await open().refresh(agent('b'), onOpen: true);
    expect(requests, 1);
    await first.refresh(agent('a'), manual: true);
    final second = open();
    await second.refresh(agent('c'), manual: true);
    expect(requests, 2);
    expect(second.journal('c').events.keys, ['item2']);
    expect(second.journal('c').manualAt, first.journal('a').manualAt);
    await open().refresh(agent('d'), onOpen: true);
    expect(requests, 2);
    await second.clearMemory('c');
    expect(second.journal('c').events, isEmpty);
    expect(second.journal('a').events, hasLength(2));
  });
  test('cancelling before dispatch sends no request', () async {
    final desk = ResearchDesk(
      directory: dir,
      fetcher: (_) async => fail('cancelled'),
    );
    final a = ResearchAgent(
      id: 'cancel',
      name: 'Cancel',
      plan: const ResearchPlan(
        subscriptions: [
          (
            branch: ResearchBranch.company,
            address: 'https://example.org/feed',
            purpose: '',
          ),
        ],
      ),
    );
    await desk.load();
    final refresh = desk.refresh(a, manual: true);
    await desk.edited(a, null);
    await refresh;
    expect(desk.journal('cancel').checked, isEmpty);
  });
}
