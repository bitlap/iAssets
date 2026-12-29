import 'dart:convert';
import 'dart:io';

import 'package:assets/ai/storage/research_database.dart';
import 'package:assets/ai/storage/research_credential.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_presets.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/research/combined_sources.dart';
import 'package:assets/ai/models/research_models.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final date = DateTime(2026, 9, 30, 12);
  final feed = FeedSource('https://example.org/rss', ResearchBranch.company);
  final agent = ResearchAgent(
    id: 'first',
    name: 'Private',
    plan: ResearchPlan(
      subscriptions: [
        (branch: feed.branch, address: feed.address, purpose: 'not public'),
      ],
    ),
  );
  PublicEvidence item(int n, {String? title, int edition = 1}) => (
    id: 'event-$n',
    version: edition,
    branch: feed.branch,
    publishedAt: date.subtract(Duration(days: n)),
    source: Uri.parse('https://example.org/post/$n'),
    fact: title ?? 'Chip update $n',
  );
  test('broad searches fill spare slots only, even if newer', () {
    final packets = {
      'dbt': [item(0)],
      'ir': [item(3)],
      'sec': [item(4)],
    };
    final ranking = CombinedSources(2, supplemental: {'dbt'});
    final checked = <String>[];
    for (final e in ranking.candidates(packets)) {
      checked.add(e.key);
      ranking.add(e.key, e.value);
    }
    expect(checked, ['ir', 'sec']);
    final scheduled = CombinedSources(2, supplemental: {'dbt'});
    packets.forEach(scheduled.add);
    expect(scheduled.selected, ['ir', 'sec']);
    final fallback = CombinedSources(2, supplemental: {'dbt'});
    for (final e in fallback.candidates(packets)) {
      if (e.key != 'ir') fallback.add(e.key, e.value);
    }
    expect(fallback.selected, ['dbt', 'sec']);
  });
  test('combined sources skip unrelated news, replace older matches and stop early', () {
    final rank = CombinedSources(2);
    final screened = <String>[];
    for (final e in rank.candidates({
      'old': [item(12)],
      'mixed': [item(0), item(9)],
      'irrelevant': [item(1)],
      'recent': [item(2)],
      'next': [item(3)],
      'tie': [item(3)],
    })) {
      screened.add(e.key);
      if (e.key != 'irrelevant') rank.add(e.key, [e.value.last]);
    }
    expect(screened, ['mixed', 'irrelevant', 'recent', 'next']);
    expect(rank.selected, ['recent', 'next']);
    final scheduled = CombinedSources(2);
    scheduled.add('old', [item(12)]);
    scheduled.add('mixed', [item(9)]);
    scheduled.add('recent', [item(2)]);
    scheduled.add('next', [item(3)]);
    scheduled.add('tie', [item(3)]);
    expect(scheduled.selected, rank.selected);
  });
  late Directory root;
  late ResearchDesk desk;
  late SqliteResearchStore store;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('explore-db-');
    store = SqliteResearchStore(directory: root);
    desk = ResearchDesk(directory: root);
    await store.save([agent]);
    await desk.load();
  });
  tearDown(() async {
    await root.delete(recursive: true);
  });

  test(
    'split storage preserves ordered inputs, stocks and historic citations',
    () async {
      final db = ResearchDatabase(root);
      final withStocks = ResearchAgent(
        id: agent.id,
        name: agent.name,
        plan: ResearchPlan(
          stocks: const [
            ResearchStock('second', 'B', 'Beta', 'alt'),
            ResearchStock('first', 'A', 'Alpha'),
          ],
        ),
      );
      await store.save([withStocks]);
      final restored = (await store.load()).single.plan.stocks;
      expect(restored.map((s) => s.id), ['second', 'first']);
      expect(restored.first.alias, 'alt');
      final sources = [
        for (final i in [2, 1])
          ResearchReport(
            date.add(Duration(seconds: i)),
            'model',
            [item(i)],
            [
              (text: 'claim $i', evidenceIds: {item(i).id}),
            ],
            sourceId: 'feed-$i',
          ),
      ];
      for (final source in sources) {
        await desk.report(agent.id, source);
      }
      final inputs = ReportSynthesis(sources);
      final combined = ResearchReport(
        date.add(const Duration(minutes: 1)),
        'model',
        inputs.events,
        [
          (text: 'summary', evidenceIds: {item(1).id, item(2).id}),
        ],
        sourceReportKeys: inputs.sourceReportKeys,
        prompts: (role: 'role', task: 'original'),
      );
      await desk.report(agent.id, combined);
      final before = await _snapshot(db, agent.id, combined.key);
      expect(
        (jsonDecode(before) as Map).keys,
        isNot(
          contains(anyOf('events', 'prompts', 'feedback', 'sourceReportKeys')),
        ),
      );
      expect(
        await db.run(
          (d) =>
              d
                      .select('SELECT preferences FROM researchers')
                      .single['preferences']
                  as String,
        ),
        isNot(contains('"stocks"')),
      );
      await desk.setFeedback(
        agent.id,
        combined,
        ReportFeedback(rating: 4, comment: 'useful', updated: date),
      );
      expect(await _snapshot(db, agent.id, combined.key), before);
      await desk.archive.clear(agent.id);
      final reopened = ResearchDesk(directory: root);
      await reopened.load();
      final history = reopened.journal(agent.id).reports;
      final saved = history.first;
      expect(saved.sourceReportKeys, sources.map((s) => s.key));
      expect(saved.prompts, combined.prompts);
      expect(saved.feedback?.comment, 'useful');
      expect(
        saved.claims.single.evidenceIds,
        combined.claims.single.evidenceIds,
      );
      await reopened.report(agent.id, history[1], remove: true);
      expect(saved.sourceReportKeys, [sources.last.key]);
      await reopened.load();
      final latest = reopened.journal(agent.id).reports.first;
      expect(latest.sourceReportKeys, [sources.last.key]);
      expect(latest.events, inputs.events);
      await store.save([]);
      expect(
        await db.run(
          (d) => [
            for (final table in [
              'agent_stocks',
              'reports',
              'report_prompts',
              'report_feedback',
              'report_evidence',
              'report_relations',
            ])
              d.select('SELECT count(*) n FROM $table').single['n'],
            d.select('PRAGMA foreign_key_check').length,
          ],
        ),
        everyElement(0),
      );
    },
  );

  test(
    'a foreign source cannot link agents or leave a partial report',
    () async {
      final source = ResearchReport(
        date,
        'model',
        [item(1)],
        [
          (text: 'a', evidenceIds: {item(1).id}),
        ],
        sourceId: feed.id,
      );
      await desk.report(agent.id, source);
      final invalid = ResearchReport(
        date.add(const Duration(minutes: 1)),
        'model',
        source.events,
        source.claims,
        sourceReportKeys: [source.key],
        prompts: (role: 'role', task: 'task'),
      );
      await expectLater(desk.report('other', invalid), throwsStateError);
      expect(
        await ResearchDatabase(root).run(
          (d) => [
            for (final table in [
              'reports',
              'report_prompts',
              'report_evidence',
              'report_relations',
            ])
              d.select('SELECT count(*) n FROM $table WHERE agent=?', [
                'other',
              ]).single['n'],
          ],
        ),
        everyElement(0),
      );
    },
  );

  test(
    'evidence links only actual citations, across revisions and restart',
    () async {
      final original = item(1);
      final changed = item(1, title: 'Revised', edition: 2);
      final other = item(2);
      final first = ResearchReport(
        date,
        'model',
        [original, other],
        [
          (text: 'Other', evidenceIds: {other.id}),
          (text: 'Specific', evidenceIds: {original.id}),
          (text: 'Same story', evidenceIds: {original.id}),
        ],
        sourceId: feed.id,
      );
      final combined = ResearchReport(
        date.add(const Duration(seconds: 1)),
        'model',
        [changed, other],
        [
          (text: 'New', evidenceIds: {changed.id}),
        ],
      );
      await desk.report(agent.id, first);
      await desk.report(agent.id, combined);
      final reopened = ResearchDesk(directory: root);
      await reopened.load();
      final journal = reopened.journal(agent.id);
      final links = journal.citationsFor(changed.id);
      expect(journal.citationCounts(), {changed.id: 2, other.id: 1});
      expect(links.map((l) => l.finding), ['New', 'Specific']);
      expect(links.map((l) => l.event.version), [2, 1]);
      expect(journal.citationsFor(other.id).single.finding, 'Other');
      expect(journal.citationsFor('absent'), isEmpty);
      expect(reopened.journal('other').citationsFor(original.id), isEmpty);
      await reopened.report(agent.id, links.first.report, remove: true);
      expect(journal.citationCounts(), {changed.id: 1, other.id: 1});
      expect(journal.citationsFor(changed.id).single.finding, 'Specific');
    },
  );

  test('report links filter the matching archive before pagination, not the review evidence', () async {
    final events = List.generate(
      80,
      (i) => item(i, title: i == 12 ? 'Other' : 'Chip update $i'),
    );
    await desk.archive.ingest(
      agent,
      feed.id,
      events,
      {},
      date.millisecondsSinceEpoch,
    );
    await desk.report(
      agent.id,
      ResearchReport(date, 'test', events, [
        (
          text: 'Linked',
          evidenceIds: {'event-0', 'event-12', 'event-52', 'event-70'},
        ),
      ]),
    );
    Future<MemoryReview> load(ReportLinkFilter filter) => desk.archive.review(
      agent,
      query: 'chip',
      days: 60,
      now: date,
      limit: 3,
      filterBy: filter,
    );
    final all = await load(ReportLinkFilter.all);
    final linked = await load(ReportLinkFilter.linked);
    final other = await load(ReportLinkFilter.unlinked);
    expect(all.current, 60);
    expect(all.linked, 2);
    expect(linked.entries.map((r) => r.event.id), ['event-0', 'event-52']);
    expect(other.entries.map((r) => r.event.id), [
      'event-1',
      'event-2',
      'event-3',
    ]);
    expect(linked.packet, all.packet);
    expect(other.packet, all.packet);
    expect(other.bins, all.bins);
    expect(other.sources, all.sources);
    expect(ReportLinkFilter.unlinked.count(other.current, other.linked), 58);
    expect(
      ResearchReport(
        date,
        'review',
        [],
        [],
        review: ReportReview(all),
      ).isCombined,
      isFalse,
    );
    expect(
      ResearchReport(date, 'source', [], [], sourceId: feed.id).isCombined,
      isFalse,
    );
    expect(ResearchReport(date, 'combined', [], []).isCombined, isTrue);
  });

  test('a worker cannot restore a removed subscription', () async {
    Future<void> commit(int n) async {
      await desk.archive.ingest(
        agent,
        feed.id,
        [item(n)],
        {},
        n,
        scheduledFeed: feed,
      );
    }

    await commit(1);
    expect((await desk.archive.load())[agent.id]?.events, hasLength(1));
    await store.save([]);
    await expectLater(commit(2), throwsA(isA<Exception>()));
    expect(await desk.archive.load(), isEmpty);
  });

  test(
    'news window is per feed and trend sampling spans sources and periods',
    () async {
      final other = FeedSource('https://other.example/rss', feed.branch);
      final a = agent.copyWith(
        plan: agent.plan.copyWith(
          sources: [
            ...agent.plan.sources,
            (address: other.address, branch: other.branch, purpose: ''),
          ],
        ),
        trendCount: 200,
        combinedSourceLimit: 5,
        reuseReports: false,
      );
      await store.save([a]);
      final saved = (await store.load()).single;
      expect(saved.trendCount, 200);
      expect(agent.combinedSourceLimit, 10);
      expect(saved.combinedSourceLimit, 5);
      expect(() => a.copyWith(combinedSourceLimit: 30), throwsFormatException);
      for (final old in [30, 50, 100]) {
        final restored = ResearchAgent.fromJson({
          ...a.toJson(),
          'combinedSourceLimit': old,
        });
        expect(restored.combinedSourceLimit, 20);
        expect(restored.trendCount, 200);
      }
      expect(
        researchTemplates([saved], (key) => key).single.combinedSourceLimit,
        5,
      );
      expect(() => a.copyWith(combinedSourceLimit: 0), throwsFormatException);
      expect(saved.reuseReports, isFalse);
      expect(
        researchTemplates([saved], (key) => key).single.reuseReports,
        isFalse,
      );
      expect(() => a.copyWith(trendCount: 0), throwsFormatException);
      final j = desk.journal(a.id);
      for (final f in [feed, other]) {
        final batch = List.generate(
          300,
          (i) => item(i + (f == feed ? 0 : 300)),
        );
        j.merge(a, f, batch, date);
        await desk.archive.ingest(
          a,
          f.id,
          batch,
          {},
          date.millisecondsSinceEpoch,
        );
      }
      final reopened = (await desk.archive.load())[a.id]!;
      for (final view in [j, reopened]) {
        expect(view.events, hasLength(500));
        for (final source in [feed, other]) {
          expect(view.visible(a, origin: source.id), hasLength(250));
        }
      }
      expect(reopened.events.keys.toSet(), j.events.keys.toSet());
      for (final cap in [20, 50, 100, 200]) {
        final review = await desk.archive.review(
          a.copyWith(trendCount: cap),
          days: 0,
          now: date,
          limit: 1,
        );
        expect(review.entries, hasLength(1));
        expect(review.packet, hasLength(cap));
        expect(
          review.packet.where(
            (e) => date.difference(e.publishedAt).inDays >= 300,
          ),
          hasLength(cap ~/ 2),
        );
        expect(
          review.packet.any((e) => date.difference(e.publishedAt).inDays > 420),
          isTrue,
        );
      }
    },
  );

  test(
    'archive beyond the 250-entry view, FTS and equal previous window',
    () async {
      final events = List.generate(360, (i) => item(i));
      await desk.archive.ingest(agent, feed.id, events, {
        'event-351': '芯片产量 Advanced Packaging',
        'event-1': 'Visible excerpt',
      }, date.millisecondsSinceEpoch);
      final reopened = ResearchDesk(directory: root);
      await reopened.load();
      expect(reopened.journal(agent.id).events, hasLength(250));
      expect(reopened.journal(agent.id).excerpts, isEmpty);
      expect(
        (await reopened.archive.versions(agent.id, 'event-1')).single.body,
        'Visible excerpt',
      );
      final summary = await reopened.archive.review(agent, days: 30, now: date);
      expect(summary.current, 31);
      expect(summary.previous, 30);
      expect(summary.bins.reduce((a, b) => a + b), summary.current);
      expect(summary.packet, hasLength(50));
      final prompt = BriefProvider.prompt(
        summary.packet,
        'en',
        boundary: summary.boundary,
      );
      expect(prompt, contains('"period":"previous"'));
      expect(prompt, contains('"period":"current"'));
      expect(prompt, isNot(contains('Private')));
      for (final query in ['芯片', 'advanced pack']) {
        final review = await reopened.archive.review(
          agent,
          query: query,
          days: 0,
        );
        expect(review.entries.single.event.id, 'event-351');
        expect(await reopened.archive.current(agent.id, review.packet), isTrue);
      }
      expect(
        (await reopened.archive.review(
          agent,
          query: '" OR 1=1 --',
          days: 0,
        )).entries,
        isEmpty,
      );
      final other = ResearchAgent(id: 'other', name: 'other');
      expect(
        (await reopened.archive.review(other, query: 'chip', days: 0)).current,
        0,
      );
    },
  );

  test(
    'archive clearing preserves notes until the separate sharing reset',
    () async {
      final event = item(2);
      final r = ResearchReport(
        date,
        'example',
        [event],
        [
          (text: 'Review', evidenceIds: {event.id}),
        ],
      );
      await desk.report(agent.id, r);
      final a = agent.copyWith(
        notes: [ResearchNote('memo', date, origin: r.key)],
      );
      await store.save([a]);
      await desk.clearMemory(agent.id);
      expect((await store.load()).single.notes.single.remember, isTrue);
      final updated = await desk.stopSharing(a);
      expect(updated.notes.single.remember, isFalse);
      final saved = (await SqliteResearchStore(directory: root).load()).single;
      expect(saved.notes.single.remember, isFalse);
      expect(saved.notes.single.text, 'memo');
      expect(saved.notes.single.revision, a.notes.single.revision);
    },
  );

  test(
    'audit compares citations within scope and counts only cited material',
    () {
      final old = ResearchReport(
        date,
        'm',
        [item(1), item(2)],
        [
          (text: 'old', evidenceIds: {'event-1', 'event-2'}),
        ],
        sourceId: 'a',
      );
      final other = ResearchReport(
        date,
        'm',
        [item(1)],
        [
          (text: 'other', evidenceIds: {'event-1'}),
        ],
        sourceId: 'b',
      );
      final current = ResearchReport(
        date.add(const Duration(hours: 1)),
        'm',
        [item(1, edition: 2), item(3), item(4)],
        [
          (text: 'new', evidenceIds: {'event-1', 'event-3'}),
        ],
        sourceId: 'a',
        coverage: 'TTO',
      );
      expect(current.previousIn([other, old]), same(old));
      expect(current.changesFrom(old), (added: 1, removed: 1, revised: 1));
      expect(ReportAudit(current, stale: false).label, 'weakEvidence');
    },
  );

  test('watch survives restart, only changed evidence increments, clear keeps reports', () async {
    final archive = desk.archive;
    final t = date.millisecondsSinceEpoch;
    await archive.ingest(agent, feed.id, [item(2)], {}, t);
    final initial = await archive.review(agent, query: 'chip', now: date);
    await archive.follow(agent.id, 'chip', initial.cursor);
    final report = ResearchReport(
      date,
      'rules',
      initial.packet,
      [],
      review: ReportReview(initial),
      topic: 'chip',
    );
    await desk.report(agent.id, report);
    await archive.ingest(agent, feed.id, [item(2)], {}, t + 1);
    expect((await archive.review(agent, now: date)).tracking.single.unread, 0);
    await archive.ingest(
      agent,
      feed.id,
      [item(2, title: 'Chip correction', edition: 2), item(1)],
      {},
      t + 2,
    );
    await archive.ingest(agent, feed.id, [item(2)], {}, t + 3);
    final next = ResearchDesk(directory: root);
    await next.load();
    final result = await next.archive.review(agent, query: 'chip', now: date);
    expect(result.sinceReport, 2);
    expect(
      await next.archive.updatedCandidates(agent.id, result.packet, date),
      (added: 1, corrected: 1),
    );
    expect(
      await next.archive.updatedCandidates(agent.id, [item(1), item(1)], date),
      (added: 1, corrected: 0),
    );
    expect(await next.archive.updatedCandidates('other', result.packet, date), (
      added: 0,
      corrected: 0,
    ));
    expect(
      await next.archive.updatedCandidates(
        agent.id,
        result.packet,
        date.add(const Duration(seconds: 1)),
      ),
      (added: 0, corrected: 0),
    );
    expect(result.revisions, 1);
    expect(result.tracking.single.unread, 2);
    expect(await archive.current(agent.id, initial.packet), isFalse);
    expect(
      (await archive.versions(agent.id, 'event-2')).map((r) => r.event.fact),
      ['Chip correction', 'Chip update 2'],
    );
    await archive.follow(agent.id, 'chip', result.cursor);
    expect((await archive.review(agent)).tracking.single.unread, 0);
    await next.clearMemory(agent.id);
    expect(await archive.current(agent.id, initial.packet), isFalse);
    expect(
      await archive.current(agent.id, initial.packet, ignoreMissing: true),
      isTrue,
    );
    expect((await archive.review(agent, days: 0)).current, 0);
    expect((await archive.review(agent)).tracking, isEmpty);
    final saved = ResearchDesk(directory: root);
    await saved.load();
    expect(
      saved.journal(agent.id).reports.single.review!.current,
      initial.current,
    );
    await saved.report(
      agent.id,
      saved.journal(agent.id).reports.single,
      remove: true,
    );
    expect((await archive.load())[agent.id]?.reports ?? [], isEmpty);
  });

  test(
    'configuration removal purges archive and tracked topics transactionally',
    () async {
      await desk.archive.ingest(
        agent,
        feed.id,
        [item(2)],
        {},
        date.millisecondsSinceEpoch,
      );
      await desk.archive.follow(agent.id, 'test', 0);
      await expectLater(store.save([agent, agent]), throwsFormatException);
      expect((await store.load()).single.name, agent.name);
      await store.save([]);
      expect((await desk.archive.review(agent, days: 0)).tracking, isEmpty);
      expect(await desk.archive.versions(agent.id, 'event-2'), isEmpty);
      expect(
        (await desk.archive.review(agent, days: 0, query: 'chip')).entries,
        isEmpty,
      );
    },
  );

  test('feed extracts only bounded text, Keychain accounts share the same model but isolate endpoints', () {
    final e = feed
        .parse(
          '<rss><channel><item><title>Chip</title><description><![CDATA[<b>New</b> <script>bad()</script>chip]]></description><link>https://example.org/test</link><pubDate>Mon, 10 Feb 2025 10:00:00 GMT</pubDate></item></channel></rss>',
        )
        .single;
    expect(feed.excerpts[e.id], 'New chip');
    ModelProfile config(String host) => ModelProfile(
      service: ModelService.custom,
      model: 'demo',
      endpoint: 'https://$host/v1',
    );
    final a = agent.copyWith(profile: config('a.org'));
    final b = ResearchAgent(id: 'b', name: 'other', profile: a.profile);
    expect(ResearchCredential(a).account, ResearchCredential(b).account);
    expect(
      ResearchCredential(a).account,
      isNot(ResearchCredential.forModel(config('b.org')).account),
    );
  });
  test('report feedback and search survive restart and stay scoped to the agent and model', () async {
    const profile = ModelProfile(
      service: ModelService.openAI,
      model: 'primary',
    );
    const other = ModelProfile(service: ModelService.openAI, model: 'other');
    for (int i = 0; i < 5; i++) {
      final event = item(i);
      final r = ResearchReport(
        date.add(Duration(minutes: i)),
        'primary',
        [event],
        [
          (text: 'Demand trend $i', evidenceIds: {event.id}),
          (text: 'Second paragraph', evidenceIds: {event.id}),
        ],
        sourceId: 'feed',
        locale: 'en',
      );
      await desk.report(agent.id, r);
      await desk.setFeedback(
        agent.id,
        r,
        ReportFeedback(
          rating: i + 1,
          comment: '核实库存 $i',
          updated: r.time,
          rememberFor: i == 4 ? null : profile,
        ),
      );
    }
    final reopened = ResearchDesk(directory: root);
    await reopened.load();
    final history = reopened.journal(agent.id);
    expect(history.reports, hasLength(5));
    final first = history.reports.first;
    expect(first.feedback!.rating, 5);
    expect(
      first.matchesHistory('核实库存 4 DEMAND chip 2026-09-30 example.org', 'feed'),
      isTrue,
    );
    expect(first.matchesHistory('核实库存 区间', 'feed'), isFalse);
    expect(history.feedbackFor(other), isEmpty);
    expect(reopened.journal('unrelated').feedbackFor(profile), isEmpty);
    final memories = history.feedbackFor(profile);
    expect(memories.map((m) => m['stars']), [4, 3, 2]);
    final source = history.reports[1];
    final current = ResearchReport(
      date,
      'primary',
      [item(6)],
      [
        (text: 'Current result', evidenceIds: {item(6).id}),
      ],
      sourceId: 'feed',
    );
    final s = ReportSynthesis([current], feedback: memories);
    final prompt = BriefProvider.prompt(s.events, 'zh', synthesis: s);
    expect(prompt, contains('Current result'));
    expect(prompt, contains('Demand trend 3'));
    expect(prompt, contains('核实库存 3'));
    expect(prompt, isNot(contains('核实库存 4')));
    expect(prompt, isNot(contains('Second paragraph')));
    expect(prompt, isNot(contains('example.org')));
    expect(BriefProvider.prompt(source.events, 'zh'), isNot(contains('核实库存')));
    await reopened.setFeedback(
      agent.id,
      source,
      ReportFeedback(rating: 0, comment: 'updated', updated: date),
    );
    expect(history.feedbackFor(profile).map((m) => m['stars']), [3, 2, 1]);
    await reopened.setFeedback(agent.id, first, null);
    final restored = (await reopened.archive.load())[agent.id]!.reports;
    expect(restored.first.feedback, isNull);
    expect(restored[1].feedback!.comment, 'updated');
    await reopened.report(agent.id, source, remove: true);
    expect((await reopened.archive.load())[agent.id]!.reports, hasLength(4));
    await reopened.clearMemory(agent.id);
    expect(history.feedbackFor(profile), isNotEmpty);
    await reopened.stopSharing(agent);
    expect(history.feedbackFor(profile), isEmpty);
    final cleared = (await reopened.archive.load())[agent.id]!;
    expect(cleared.feedbackFor(profile), isEmpty);
    expect(cleared.reports.last.feedback!.rating, 1);
    await expectLater(
      reopened.setFeedback(agent.id, source, null),
      throwsStateError,
    );
  });
}

Future<String> _snapshot(ResearchDatabase db, String id, int key) => db.run(
  (d) =>
      d.select('SELECT snapshot FROM reports WHERE agent=? AND created=?', [
            id,
            key,
          ]).single['snapshot']
          as String,
);
