import 'dart:async';
import 'dart:io';

import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_limits.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/models/model_calls.dart';
import 'package:assets/ai/models/research_models.dart';
import 'package:assets/ai/models/web_research.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/storage/article_cache.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only model-written material carries the AI disclosure', () {
    expect(ArticleKind.values.where((kind) => kind.modelGenerated), [
      ArticleKind.page,
      ArticleKind.citation,
    ]);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late ResearchDesk desk;
  late ArticleCache cache;
  const feed = (
    address: 'https://example.com/feed',
    branch: ResearchBranch.company,
    purpose: '',
  );
  final origin = FeedSource(feed.address, feed.branch).id;
  final agents = [
    for (final id in ['a', 'b'])
      ResearchAgent(
        id: id,
        name: id,
        plan: const ResearchPlan(paused: true, subscriptions: [feed]),
      ),
  ];
  final date = DateTime(2026, 1, 1);
  PublicEvidence event(int i, {int hours = 0}) => (
    id: 'story$i',
    fact: 'Example headline $i',
    version: 1,
    branch: feed.branch,
    publishedAt: date.add(Duration(hours: hours)),
    source: Uri.parse('https://example.com/news/$i'),
  );
  final items = [event(1), event(2), event(3)];
  Future<void> ingest(ResearchAgent agent, String text) async {
    await desk.archive.ingest(agent, origin, items, {
      'story1': text,
      'story2': 'second',
    }, date.millisecondsSinceEpoch);
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('shared-articles-');
    await SqliteResearchStore(directory: root).save(agents);
    desk = ResearchDesk(directory: root);
    cache = ArticleCache(desk.archive.db);
    for (final a in agents) {
      await ingest(a, 'unique feed snippet');
    }
  });
  tearDown(() async => root.delete(recursive: true));
  test('unread survives no-op refresh and restart, acknowledgements are scoped and versioned', () async {
    await desk.load();
    expect(desk.latestUnread, isNull);
    final stamp = date.millisecondsSinceEpoch;
    for (final agent in agents) {
      final time = stamp + (agent.id == 'a' ? 1 : 2);
      for (final offset in [0, 10]) {
        await desk.archive.ingest(agent, origin, [event(4)], {}, time + offset);
      }
    }
    final restored = ResearchDesk(directory: root);
    await restored.load();
    expect(restored.unreadSourceCount, 1);
    expect(restored.latestUnread, (agentId: 'b', sourceId: origin));
    await restored.archive.ingest(
      agents.last,
      origin,
      [event(5)],
      {},
      stamp + 30,
    );
    await restored.markSourceRead('b', origin, stamp + 2);
    final newer = ResearchDesk(directory: root);
    await newer.load();
    expect(newer.journal('b').unread[origin], stamp + 30);
    await newer.markSourceRead('b', origin, stamp + 30);
    expect(newer.unreadSourceCount, 1);
    expect(newer.latestUnread, (agentId: 'a', sourceId: origin));
    await newer.clearMemory('a');
    final last = ResearchDesk(directory: root);
    await last.load();
    expect(last.latestUnread, isNull);
    expect(last.unreadSourceCount, 0);
  });
  Future<Map<int, ArticleContext>> read(
    String agent,
    SearchArticles? fetch, {
    bool trend = false,
  }) async {
    return cache.context(
      items,
      await cache.index(agent, items),
      reading: ResearchLimits.reading,
      trend: trend,
      active: () => true,
      fetch: fetch,
    );
  }

  test('original progress counts only cached pages, once per batch', () async {
    const excerpt = (text: 'Published text', kind: ArticleKind.excerpt);
    await read('a', (_) async => {1: excerpt, 3: excerpt});
    final hits = <List<int>>[];
    await cache.context(
      items,
      await cache.index('b', items),
      reading: ResearchLimits.reading,
      trend: true,
      active: () => true,
      fetch: (_) async => {},
      onOriginals: (indices) => hits.add(indices.toList()..sort()),
    );
    expect(hits, [
      [1, 3],
    ]);
  });

  test('details reuse only matching cached revisions and never claim a missing article', () async {
    final e = items.last;
    final meta = await cache.index('a', [e]);
    final seq = meta[e.id]!.seq;
    expect(await cache.cachedPreview(meta, e, seq), isNull);
    expect(
      await cache.db.run((d) => d.select('SELECT * FROM article_cache').length),
      0,
    );
    const excerpt = (text: 'Published text', kind: ArticleKind.excerpt);
    await read('a', (batch) async => {3: excerpt});
    expect(await cache.cachedPreview(meta, e, seq), excerpt);
    expect(await cache.cachedPreview(meta, e, seq + 1), isNull);
    final other = await cache.index('b', [e]);
    expect(await cache.cachedPreview(other, e, other[e.id]!.seq), excerpt);
  });
  test(
    'read newest eligible articles first without renumbering citations',
    () async {
      final packet = [
        for (final i in [1, 9, 2, 8, 7, 6, 5, 4, 3, 10])
          event(i, hours: i == 10 ? 9 : i),
      ];
      await desk.archive.ingest(
        agents.first,
        origin,
        packet,
        {},
        date.millisecondsSinceEpoch,
      );
      final requested = <int>[];
      await cache.context(
        packet,
        await cache.index('a', packet),
        reading: ResearchLimits.reading,
        trend: true,
        active: () => true,
        fetch: (articles) async {
          requested.addAll(articles.keys);
          return {};
        },
      );
      expect(requested, [2, 10, 4, 5, 6, 7, 8, 9]);
    },
  );
  test(
    'screening uses short public summaries without fetching or leaking links',
    () async {
      final data = await read('a', null, trend: true);
      expect(data.keys, [1, 2]);
      expect(data[1]!.kind, ArticleKind.summary);
      final prompt = BriefProvider.screeningPrompt(
        items,
        [],
        summaries: {
          'story1': 'Example headline 1 unique feed snippet https://example.org/private?token=test',
          'story2': 'Example headline 2',
          'story3': '💡' * 200,
        },
      );
      expect(prompt, contains('"summary":"unique feed snippet"'));
      expect(prompt, isNot(contains('private')));
      expect(prompt, contains('💡' * 120));
      expect(prompt, isNot(contains('💡' * 121)));
      expect('"summary"'.allMatches(prompt), hasLength(2));
      for (final trend in [true, false]) {
        final prompt = BriefProvider.prompt(
          items,
          'en',
          articles: data,
          trend: trend,
        );
        expect(prompt, contains('"text":"unique feed snippet"'));
        expect(prompt, contains('feed summary'));
      }
    },
  );
  test('concurrent trend and source share reads, fall back per item and retain cache only while referenced', () async {
    int calls = 0;
    final started = Completer<void>();
    Future<Map<int, ArticleContext>> fetch(
      Map<int, PublicEvidence> missing,
    ) async {
      calls++;
      if (!started.isCompleted) started.complete();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      return {
        1: (kind: ArticleKind.excerpt, text: 'publisher excerpt'),
        2: (kind: ArticleKind.citation, text: 'search snippet'),
      };
    }

    final first = read('a', fetch);
    await started.future.timeout(const Duration(seconds: 4));
    final second = read('b', fetch, trend: true);
    final both = await Future.wait([first, second]);
    expect(both.first, both.last);
    expect(both.first[1]?.text, 'publisher excerpt');
    expect(both.first[2]?.text, 'second');
    expect(both.first.containsKey(3), isFalse);
    expect((await read('b', null))[1]?.text, 'unique feed snippet');
    cache = ArticleCache(ResearchDesk(directory: root).archive.db);
    expect(await read('a', fetch), both.first);
    expect(calls, 1);
    await desk.archive.clear('a');
    expect(await read('b', fetch), both.first);
    expect(calls, 1);
    final files = Directory('${root.path}/explore/v4/articles');
    expect(files.listSync(), hasLength(1));
    await desk.archive.clear('b');
    expect(files.listSync(), isEmpty);
  });
  test('revision with the same timestamp invalidates only the changed story and its report key', () async {
    final before = await cache.index('a', items);
    final calls = <List<int>>[];
    Future<Map<int, ArticleContext>> fetch(
      Map<int, PublicEvidence> missing,
    ) async {
      calls.add(missing.keys.toList());
      return {
        for (final i in missing.keys)
          i: (kind: ArticleKind.page, text: 'article $i'),
      };
    }

    await read('a', fetch);
    await ingest(agents.first, 'revision');
    final after = await cache.index('a', items);
    expect(
      ArticleCache.signature(before, items),
      isNot(ArticleCache.signature(after, items)),
    );
    await read('a', fetch);
    expect(calls, [
      [1, 2, 3],
      [1],
    ]);
  });
  test('failed provider releases the lease and lost files are recovered independently', () async {
    await expectLater(
      read('a', (_) async => throw StateError('token')),
      throwsStateError,
    );
    final calls = <List<int>>[];
    Future<Map<int, ArticleContext>> provider(
      Map<int, PublicEvidence> m,
    ) async {
      calls.add(m.keys.toList());
      return {
        for (final id in m.keys)
          id: (kind: ArticleKind.excerpt, text: 'text $id'),
      };
    }

    await read('b', provider);
    final folder = Directory('${root.path}/explore/v4/articles');
    folder
        .listSync()
        .whereType<File>()
        .firstWhere((f) => f.readAsStringSync() == 'text 2')
        .deleteSync();
    await read('a', provider);
    expect(calls, [
      [1, 2, 3],
      [2],
    ]);
  });
  test('trend shares its character budget and caps the number of pages across sources', () async {
    final packet = List.generate(200, event);
    final index = {
      for (final e in packet)
        e.id: (
          seq: 1,
          origin: 'feed${e.id.hashCode % 4}',
          summary: '字' * 600,
          digest: '',
        ),
    };
    final data = await cache.context(
      packet,
      index,
      reading: ResearchLimits.reading,
      trend: true,
      active: () => true,
    );
    expect(data.length, 200);
    final seen = <String, int>{};
    final deep = await cache.context(
      packet,
      index,
      reading: ResearchLimits.reading,
      trend: true,
      active: () => true,
      fetch: (m) async {
        for (final e in m.values) {
          seen.update(index[e.id]!.origin, (n) => n + 1, ifAbsent: () => 1);
        }
        return {
          for (final id in m.keys)
            id: (kind: ArticleKind.excerpt, text: '原' * 1200),
        };
      },
    );
    expect(
      deep.values.where((v) => v.kind == ArticleKind.excerpt),
      hasLength(20),
    );
    expect(seen.values, everyElement(lessThanOrEqualTo(8)));
    expect(deep.values.fold<int>(0, (n, v) => n + v.text.length), 24000);
    expect(data.values.fold<int>(0, (n, v) => n + v.text.length), 24000);
  });
  test('report and model caches retain input levels, combined counts only include inherited evidence', () async {
    final report = ResearchReport(
      date,
      'Model',
      items,
      [
        (
          text: 'A supply change could affect margins.',
          evidenceIds: {items.first.id, items.last.id},
        ),
      ],
      coverage: 'OST',
      sourceId: origin,
    );
    await desk.report('a', report);
    final fresh = ResearchDesk(directory: root);
    await fresh.load();
    final saved = fresh.journal('a').reports.single;
    expect(saved.inputCounts, (originals: 1, summaries: 1, titles: 1));
    expect(ResearchReport.combinedCoverage([saved], saved.citations), 'OT');
    const profile = ModelProfile(service: ModelService.openAI, model: 'gpt-4o');
    final calls = ModelCalls(desk.archive.db, 'a');
    final request = ModelRequest(profile, items, 'en', null)..coverage = 'OST';
    await calls.run(
      request,
      () async => report.claims,
      authorize: () async => true,
    );
    final restored = ModelRequest(profile, items, 'en', null);
    expect(await calls.cached(restored), isNotNull);
    expect(restored.coverage, 'OST');
  });
}
