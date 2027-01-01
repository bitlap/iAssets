import 'dart:async';

import 'package:assets/ai/storage/research_store.dart';

import 'support/pro_fixtures.dart';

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

  test(
    'workspace pull only updates its agent and reuses shared cache',
    () async {
      ResearchAgent agent(String name, String url) => ResearchAgent(
        id: name,
        name: name,
        plan: ResearchPlan(
          hours: 0,
          paused: name == 'last',
          subscriptions: [
            (
              branch: name == 'first'
                  ? ResearchBranch.macro
                  : ResearchBranch.company,
              address: url,
              purpose: name,
            ),
          ],
        ),
      );
      final agents = [
        agent('first', 'https://example.org/feed'),
        agent('bad', 'https://example.org/error'),
        agent('shared', 'https://EXAMPLE.org:443/feed'),
        agent('last', 'https://example.org/end'),
      ];
      final calls = <String>[];
      final gate = Completer<void>();
      final firstRequest = Completer<void>();
      final desk = ResearchDesk(
        directory: dir,
        fetcher: (feed) async {
          final uri = Uri.parse(feed.address);
          calls.add(uri.path);
          if (calls.length == 1) {
            firstRequest.complete();
            await gate.future;
          }
          if (uri.path == '/error') throw const SocketException('offline');
          return feed.parse(
            '<rss version="2.0"><channel><title>Demo</title><item><guid>stable</guid><link>https://example.org/story</link><title>Story</title><pubDate>Mon, 01 Jun 2026 10:00:00 GMT</pubDate></item></channel></rss>',
          );
        },
      );
      expect(desk.lastNewsUpdate('first'), isNull);
      final work = desk.refreshWorkspace(agents.first);
      await firstRequest.future;
      var joined = false;
      final second = desk.refreshWorkspace(agents.first).then((_) {
        joined = true;
      });
      await Future<void>.delayed(Duration.zero);
      expect(joined, isFalse);
      expect(calls, ['/feed']);
      gate.complete();
      await Future.wait([work, second]);
      expect(joined, isTrue);
      final stamp = desk.lastNewsUpdate('first');
      expect(stamp, isNotNull);
      expect(desk.lastNewsUpdate('shared'), isNull);
      expect(desk.lastNewsUpdate('last'), isNull);
      await desk.refreshWorkspace(agents.first);
      await desk.refreshWorkspace(agents[2]);
      expect(calls, ['/feed']);
      expect(desk.lastNewsUpdate('shared'), stamp);
      expect(
        desk.journal('shared').events.values.single.branch,
        ResearchBranch.company,
      );
      await desk.refreshWorkspace(agents[1]);
      expect(desk.failed, {'bad'});
      expect(desk.lastNewsUpdate('bad'), isNull);
      await desk.refreshWorkspace(agents.last);
      expect(desk.lastNewsUpdate('last'), isNotNull);
      expect(desk.lastNewsUpdate('first'), stamp);
      expect(calls, ['/feed', '/error', '/end']);
      final restored = ResearchDesk(
        directory: dir,
        fetcher: (_) async => throw StateError('unexpected request'),
      );
      await restored.load();
      expect(restored.lastNewsUpdate('first'), stamp);
    },
  );

  test('URL keys preserve query, path and port semantics', () {
    String key(String url) => FeedSource(url, ResearchBranch.macro).cacheKey;
    expect(key('https://EXAMPLE.org:443'), key('https://example.org/'));
    expect(
      key('https://example.org/a/../feed'),
      key('https://example.org/feed'),
    );
    for (final url in [
      'feed/',
      'Feed',
      'feed?q=1',
      'feed?q=2',
      'feed?x=1&x=2',
      'feed?x=2&x=1',
    ]) {
      expect(
        key('https://example.org/$url'),
        isNot(key('https://example.org/feed')),
      );
    }
    expect(
      key('https://example.org:8443/feed'),
      isNot(key('https://example.org/feed')),
    );
  });

  test('shared URL keeps local event IDs, excerpts, branches and one unread count across restarts', () async {
    const url = 'https://example.org/feed';
    const alias = 'https://EXAMPLE.org:443/dir/../feed';
    final a = (branch: ResearchBranch.macro, address: url, purpose: 'A');
    final b = (branch: ResearchBranch.company, address: alias, purpose: 'B');
    ResearchAgent agent(String id, List<FeedSpec> feeds) => ResearchAgent(
      id: id,
      name: id,
      plan: ResearchPlan(subscriptions: feeds),
    );
    final one = agent('one', [a]),
        two = agent('two', [b]),
        both = agent('both', [a, b]);
    final gate = Completer<void>();
    var requests = 0;
    ResearchDesk open() => ResearchDesk(
      directory: dir,
      fetcher: (feed) async {
        requests++;
        await gate.future;
        return feed.parse(
          '<rss version="2.0"><channel><title>Demo</title><item><guid>stable</guid><link>https://example.org/story</link><title>Story $requests</title><description>Summary</description><pubDate>Mon, 01 Jun 2026 10:00:00 GMT</pubDate></item></channel></rss>',
        );
      },
    );
    final desk = open();
    final first = desk.refresh(one), second = desk.refresh(two);
    gate.complete();
    await Future.wait([first, second]);
    expect(requests, 1);
    final restored = open();
    await restored.refresh(both);
    expect(requests, 1);
    for (final spec in [a, b]) {
      final feed = FeedSource(spec.address, spec.branch);
      final event = restored.journal('both').events[feed.eventId('stable')]!;
      expect(event.branch, spec.branch);
      expect(restored.journal('both').origins[event.id], feed.id);
    }
    await restored.refresh(both, manual: true);
    expect(requests, 2);
    await open().refresh(two, manual: true);
    expect(requests, 2);
    final last = open();
    await last.load();
    expect(last.journal('both').unread, hasLength(2));
    expect(last.unreadSourceCount, 1);
    final saved = await last.archive.db.run(
      (d) =>
          d
                  .select(
                    "SELECT COUNT(*) AS n FROM evidence WHERE agent='both' AND body='Summary' AND latest=1",
                  )
                  .single['n']
              as int,
    );
    expect(saved, 2);
    expect(last.journal('two').events.values.single.fact, 'Story 2');
    expect(last.journal('one').events.values.single.fact, 'Story 1');
    expect(last.agentUnreadSourceCount('both'), 1);
    final other = Map.of(last.journal('two').unread);
    expect(other, isNotEmpty);
    await last.markAgentRead('both');
    final reopened = open();
    await reopened.load();
    expect(reopened.journal('both').unread, isEmpty);
    expect(reopened.journal('two').unread, other);
    expect(reopened.agentUnreadSourceCount('two'), 1);
    expect(reopened.unreadSourceCount, 1);
  });

  test(
    'shared alerts count a story once and keep muted agent badges',
    () async {
      await setTestPro();
      addTearDown(() => setTestPro(enabled: false));
      final agents = [
        for (final id in ['one', 'two', 'muted'])
          ResearchAgent(
            id: id,
            name: id,
            plan: ResearchPlan(
              alerts: id != 'muted',
              subscriptions: [
                (
                  branch: id == 'one'
                      ? ResearchBranch.company
                      : ResearchBranch.macro,
                  address: 'https://example.org/feed',
                  purpose: id,
                ),
              ],
            ),
          ),
      ];
      await SqliteResearchStore(directory: dir).save(agents);
      final sent = <(String, String)>[];
      final desk = ResearchDesk(
        directory: dir,
        alertSender: (id, body) async {
          sent.add((id, body));
        },
        fetcher: (feed) async => [
          (
            id: feed.eventId('a'),
            version: 1,
            branch: feed.branch,
            source: Uri.parse('https://example.org/story'),
            fact: 'A story',
            publishedAt: now,
          ),
        ],
      );
      for (final a in agents) {
        final f = a.plan.sources.single;
        await desk.archive.ingest(
          a,
          FeedSource(f.address, f.branch).id,
          [],
          {},
          now.subtract(const Duration(hours: 5)).millisecondsSinceEpoch,
        );
      }
      await desk.checkStockNews();
      expect(sent.single.$1, 'feed');
      expect(sent.single.$2, contains('· 2'));
      expect(sent.single.$2, endsWith('· 1'));
      for (final agent in agents) {
        expect(desk.agentUnreadSourceCount(agent.id), 1);
      }
      expect(desk.unreadSourceCount, 1);
    },
  );

  test('overlapping refreshes share a notification and expose delivery failures immediately', () async {
    final gate = Completer<void>();
    final agents = [
      for (final id in ['first', 'second'])
        ResearchAgent(
          id: id,
          name: id,
          plan: ResearchPlan(
            alerts: true,
            subscriptions: [
              (
                branch: ResearchBranch.company,
                address: 'https://example.org/$id',
                purpose: id,
              ),
            ],
          ),
        ),
    ];
    final bodies = <String>[];
    final desk = ResearchDesk(
      directory: dir,
      alertSender: (id, body) async {
        bodies.add(body);
        throw StateError('denied');
      },
      fetcher: (feed) async {
        await gate.future;
        return [
          (
            id: feed.address,
            version: 1,
            branch: feed.branch,
            source: Uri.parse(feed.address),
            fact: 'Example',
            publishedAt: now,
          ),
        ];
      },
    );
    var feedback = false;
    desk.addListener(() {
      feedback = desk.alertFailures.length == 2;
    });
    for (final agent in agents) {
      final f = agent.plan.sources.single;
      await desk.archive.ingest(
        agent,
        FeedSource(f.address, f.branch).id,
        [],
        {},
        now.subtract(const Duration(hours: 4)).millisecondsSinceEpoch,
      );
    }
    final work = agents.map((a) => desk.refresh(a, onOpen: true)).toList();
    gate.complete();
    await Future.wait(work);
    expect(bodies.single, endsWith('· 2'));
    expect(feedback, isTrue);
    expect(desk.unreadSourceCount, 2);
    expect(
      await desk.archive.reserveAlert(DateTime.now().millisecondsSinceEpoch, {
        'another',
      }),
      isNotNull,
    );
  });

  test('stock pulls merge, respect Pro, intervals and cooldown, and update unread only for new items', () async {
    await setTestPro(enabled: false);
    addTearDown(() => setTestPro(enabled: false));
    ResearchAgent agent(String id, {bool paused = false, int hours = 3}) =>
        ResearchAgent(
          id: id,
          name: id,
          plan: ResearchPlan(
            hours: hours,
            paused: paused,
            subscriptions: [
              (
                branch: ResearchBranch.company,
                address: 'https://example.org/$id',
                purpose: id,
              ),
            ],
          ),
        );
    final active = agent('active');
    await SqliteResearchStore(directory: dir).save([
      active,
      agent('paused', paused: true),
      agent('open', hours: 0),
      agent('blocked'),
    ]);
    final requests = <String>[];
    final gate = Completer<void>();
    final desk = ResearchDesk(
      directory: dir,
      fetcher: (f) async {
        requests.add(f.address);
        await gate.future;
        if (f.address.endsWith('blocked')) {
          throw ResearchFailure.httpStatus(429, now: now, retryAfter: '7200');
        }
        return [
          (
            id: 'new',
            fact: 'News',
            branch: f.branch,
            version: 1,
            publishedAt: now,
            source: Uri.parse('https://example.org/new'),
          ),
        ];
      },
    );
    final feed = active.plan.sources.single;
    final origin = FeedSource(feed.address, feed.branch).id;
    await desk.archive.ingest(
      active,
      origin,
      [],
      {},
      now.subtract(const Duration(hours: 4)).millisecondsSinceEpoch,
    );
    await desk.checkStockNews();
    expect(requests, isEmpty);
    await setTestPro();
    final first = desk.checkStockNews();
    expect(desk.checkStockNews(), same(first));
    gate.complete();
    await first;
    await desk.checkStockNews();
    expect(
      requests,
      unorderedEquals([
        'https://example.org/active',
        'https://example.org/blocked',
      ]),
    );
    expect(desk.latestUnread, (agentId: 'active', sourceId: origin));
    expect(desk.journal('active').manualAt, isEmpty);
    expect(desk.failed, contains('blocked'));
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
