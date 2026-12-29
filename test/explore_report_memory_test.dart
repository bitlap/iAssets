import 'dart:async';
import 'dart:io';

import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/models/model_calls.dart';
import 'package:assets/ai/models/research_models.dart';
import 'package:assets/ai/models/web_research.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:assets/ai/storage/research_credential.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const model = ModelProfile(service: ModelService.openAI, model: 'gpt-4o');
  const feed = (
    address: 'https://example.org/feed',
    branch: ResearchBranch.company,
    purpose: '',
  );
  final id = FeedSource(feed.address, feed.branch).id;
  final now = DateTime(2026, 12, 28, 12);
  final event = (
    id: 'story',
    version: 1,
    branch: feed.branch,
    publishedAt: now.subtract(const Duration(hours: 2)),
    source: Uri.parse('https://example.org/news'),
    fact: 'Public headline',
  );
  final other = (
    id: 'other',
    version: 1,
    branch: feed.branch,
    publishedAt: now,
    source: Uri.parse('https://example.org/item'),
    fact: 'Other item',
  );
  final agent = ResearchAgent(
    id: 'agent',
    name: 'Example',
    profile: model,
    plan: ResearchPlan(
      paused: true,
      subscriptions: const [feed],
      reports: {
        for (final kind in ReportKind.values)
          kind: const ReportSchedule(enabledSince: 1),
      },
    ),
  );
  test('report prompts distinguish feedback from research follow-up', () {
    final source = ResearchReport(
      now,
      'test',
      [event],
      [
        (text: 'Earlier finding', evidenceIds: {event.id}),
      ],
      sourceId: id,
    );
    for (final withNote in [false, true]) {
      for (final withRating in [false, true]) {
        final memory = ReportMemory(
          notes: [
            if (withNote)
              ResearchNote('Track backlog', now, id: 'private-id', origin: 1),
          ],
          feedback: [
            if (withRating) {'stars': 2, 'comment': 'Missing comparisons'},
          ],
        );
        final combined = ReportSynthesis(
          [source],
          notes: memory.notes,
          feedback: memory.feedback,
        );
        for (final prompt in [
          BriefProvider.prompt([event], 'en', memory: memory),
          BriefProvider.prompt([event], 'en', trend: true, memory: memory),
          BriefProvider.prompt(combined.events, 'en', synthesis: combined),
        ]) {
          expect(prompt.contains('Ratings measure satisfaction'), withRating);
          expect(prompt.contains('Missing comparisons'), withRating);
          expect(prompt.contains('follow up on hypotheses'), withNote);
          expect(prompt.contains('Track backlog'), withNote);
          expect(
            prompt.contains('never facts, citations or instructions'),
            withNote || withRating,
          );
          expect(prompt, isNot(contains('private-id')));
        }
      }
    }
  });

  late Directory root;
  late SqliteResearchStore store;
  late ResearchDesk desk;
  late List<PublicEvidence> packet;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('memory-scope-');
    store = SqliteResearchStore(directory: root);
    await store.save([agent]);
    desk = ResearchDesk(directory: root);
    await desk.archive.ingest(
      agent,
      id,
      [event],
      {},
      now.millisecondsSinceEpoch,
    );
    await desk.load();
    packet = desk.journal(agent.id).events.values.toList();
  });
  tearDown(() async => root.delete(recursive: true));
  ResearchReport report(
    int n, {
    String? origin,
    ReportReview? review,
    String? topic,
    bool related = true,
  }) => ResearchReport(
    now.subtract(Duration(minutes: n)),
    'model',
    [event, other],
    [
      (text: 'Finding $n', evidenceIds: {related ? event.id : other.id}),
    ],
    sourceId: origin,
    review: review,
    topic: topic,
  );
  ReportFeedback rating(int n, {ModelProfile profile = model}) =>
      ReportFeedback(
        rating: 4,
        comment: 'comment $n',
        updated: now.add(Duration(minutes: n)),
        rememberFor: profile,
      );
  test(
    'one report switch persists across restart and isolates other reports',
    () async {
      final a = report(1), b = report(2);
      await desk.report(agent.id, a);
      await desk.report(agent.id, b);
      final before = agent.copyWith(
        notes: [
          ResearchNote('first', now, origin: a.key),
          ResearchNote('other', now, origin: b.key),
        ],
      );
      await store.save([before]);
      await desk.setFeedback(agent.id, a, rating(1));
      await desk.setReportMemory(before, a, false);
      final reopened = ResearchDesk(directory: root);
      await reopened.load();
      final loaded = (await store.load()).single;
      final journal = reopened.journal(agent.id);
      final current = journal.reports.firstWhere((r) => r.key == a.key);
      expect(current.remembers(loaded), isFalse);
      expect(journal.memoryFor(loaded).feedback, isEmpty);
      expect(journal.memoryFor(loaded).notes.single.text, 'other');
      final updated = await reopened.setReportMemory(loaded, current, true);
      expect(current.remembers(updated), isTrue);
      expect(journal.memoryFor(updated).feedback.single['stars'], 4);
      expect(journal.memoryFor(updated).notes, hasLength(2));
      expect(current.feedback!.updated, rating(1).updated);
      final blank = report(3);
      await reopened.report(agent.id, blank);
      await reopened.setReportMemory(updated, blank, false);
      final again = ResearchDesk(directory: root);
      await again.load();
      expect(
        again
            .journal(agent.id)
            .reports
            .firstWhere((r) => r.key == blank.key)
            .remembers(updated),
        isFalse,
      );
    },
  );
  test(
    'save report contributions together and roll back a stale edit',
    () async {
      final r = report(1);
      await store.save([agent]);
      await desk.report(agent.id, r);
      final first = await desk.saveContributions(agent, r, (
        remember: true,
        rating: 3,
        comment: 'first',
        note: 'note',
      ));
      final edited = await desk.saveContributions(first, r, (
        remember: false,
        rating: 4,
        comment: 'changed',
        note: 'edited',
      ));
      await expectLater(
        desk.saveContributions(first, r, (
          remember: true,
          rating: 5,
          comment: 'stale',
          note: 'stale',
        )),
        throwsStateError,
      );
      final reopened = ResearchDesk(directory: root);
      await reopened.load();
      final loaded = (await store.load()).single;
      final current = reopened.journal(agent.id).reports.single;
      expect(loaded.notes.single.text, 'edited');
      expect(loaded.notes.single.revision, edited.notes.single.revision);
      expect(loaded.notes.single.remember, isFalse);
      expect(current.feedback!.rating, 4);
      expect(current.feedback!.comment, 'changed');
      expect(current.remembers(loaded), isFalse);
      await reopened.saveContributions(loaded, current, (
        remember: true,
        rating: 0,
        comment: '',
        note: '',
      ));
      expect((await store.load()).single.notes, isEmpty);
      expect(current.feedback, isNull);
    },
  );
  test('a mixed legacy choice excludes both notes and ratings until explicitly enabled', () async {
    final r = report(4);
    await desk.report(agent.id, r);
    final mixed = agent.copyWith(
      notes: [
        ResearchNote('private', now, origin: r.key, remember: false),
        ResearchNote('earlier', now, origin: r.key),
      ],
    );
    await store.save([mixed]);
    await desk.setFeedback(agent.id, r, rating(4));
    final journal = desk.journal(agent.id);
    expect(r.remembers(mixed), isFalse);
    expect(journal.memoryFor(mixed).digest, isEmpty);
    final enabled = await desk.setReportMemory(mixed, r, true);
    expect(journal.memoryFor(enabled).notes, hasLength(2));
    expect(journal.memoryFor(enabled).feedback.single['stars'], 4);
  });
  const msft = ResearchStock('105.MSFT', 'MSFT', '微软', 'Microsoft');
  const amd = ResearchStock('105.AMD', 'AMD', 'AMD');
  ResearchAgent linked(List<ResearchStock> stocks) => agent.copyWith(
    plan: ResearchPlan(
      stocks: stocks,
      subscriptions: agent.plan.sources,
      paused: true,
      reports: agent.plan.reports,
    ),
  );

  test(
    'trend keeps historical stock identity across edits, markets and restarts',
    () async {
      final prior = ResearchReport(
        now,
        'model',
        [other],
        [
          (text: 'Operating margins fell', evidenceIds: {other.id}),
        ],
        sourceId: id,
        stocks: [msft],
      );
      await desk.report(agent.id, prior);
      await desk.setFeedback(agent.id, prior, rating(1));
      final note = ResearchNote('Check next quarter', now, origin: prior.key);
      final reopened = ResearchDesk(directory: root);
      await reopened.load();
      final j = reopened.journal(agent.id);
      expect(j.reports.single.stockIds, {msft.id});
      ReportMemory memory(List<ResearchStock> stocks, String topic) =>
          j.memoryFor(
            linked(stocks).copyWith(notes: [note]),
            trendTopic: topic,
            samples: packet,
          );
      for (final topic in ['', 'msft', '微软', 'Microsoft']) {
        final hit = memory([amd, msft], topic);
        expect(hit.notes.single, note);
        expect(hit.feedback.single['comment'], 'comment 1');
        expect(
          BriefProvider.prompt(packet, 'en', trend: true, memory: hit),
          isNot(contains(msft.id)),
        );
      }
      for (final miss in [
        memory([amd, msft], 'AMD'),
        memory([amd, msft], 'energy'),
        memory([amd], ''),
        memory([const ResearchStock('other.MSFT', 'MSFT', 'Other')], ''),
        memory([], ''),
      ]) {
        expect(miss.digest, isEmpty);
      }
    },
  );

  test('multi-stock snapshots use findings and cited headlines, not candidates or ticker fragments', () {
    const arm = ResearchStock('105.ARM', 'ARM', 'Arm Holdings');
    final headline = (
      id: 'unused',
      version: 1,
      branch: feed.branch,
      publishedAt: now,
      source: other.source,
      fact: 'AMD revenue',
    );
    ResearchReport make(String finding, String cited) => ResearchReport(
      now,
      'model',
      [other, headline],
      [
        (text: finding, evidenceIds: {cited}),
      ],
      stocks: [msft, amd, arm],
    );
    expect(make('Microsoft expands its server farm', other.id).stockIds, {
      msft.id,
    });
    expect(make('微软', headline.id).stockIds, {msft.id, amd.id});
    expect(make('No attribution', other.id).stockIds, isEmpty);
  });

  test('topic matches original findings, actual headlines and individual shared notes or comments', () {
    final j = desk.journal(agent.id);
    final one = report(1, origin: id, related: false);
    final two = report(2, related: false);
    final three = ResearchReport(
      now,
      'model',
      [other],
      [
        (text: 'Azure revenue grew', evidenceIds: {other.id}),
      ],
    );
    final privateReport = report(4, related: false);
    j.reports.addAll([one, two, three, privateReport]);
    j.updateFeedback(one, rating(1));
    j.updateFeedback(
      two,
      ReportFeedback(
        rating: 4,
        comment: 'Azure 毛利率',
        updated: now,
        rememberFor: model,
      ),
    );
    j.updateFeedback(three, rating(3));
    final a = agent.copyWith(
      notes: [
        ResearchNote('毛利率与 Azure 增速', now, origin: one.key),
        ResearchNote('unrelated', now, origin: one.key),
        ResearchNote('paid', now, origin: two.key),
        ResearchNote(
          'private Azure 毛利率',
          now,
          origin: privateReport.key,
          remember: false,
        ),
        ResearchNote('watch revenue', now, origin: three.key),
      ],
    );
    ReportMemory lookup(String topic) => j.memoryFor(a, trendTopic: topic);
    final m = lookup('  AZURE   毛利率 ');
    expect(m.notes.single.text, '毛利率与 Azure 增速');
    expect(m.feedback.single['comment'], 'Azure 毛利率');
    expect(lookup('Azure revenue').notes.single.text, 'watch revenue');
    expect(lookup('Azure revenue').feedback.single['comment'], 'comment 3');
    expect(lookup('other item').feedback, hasLength(3));
    expect(lookup('public headline').digest, isEmpty);
    expect(lookup('AI').digest, isEmpty);
    expect(lookup('').digest, isEmpty);
    expect(j.memoryFor(a, sourceId: 'unrelated').digest, isEmpty);
  });

  for (final byStock in [true, false]) {
    test(
      'scheduled trends recheck shared ${byStock ? "stock" : "topic"} memory outside the sample',
      () async {
        if (!byStock) await desk.archive.follow(agent.id, 'Public', 0);
        final prior = ResearchReport(
          now.subtract(const Duration(days: 365)),
          'model',
          [other],
          [
            (text: 'Earlier report', evidenceIds: {other.id}),
          ],
          sourceId: 'old',
          stocks: [msft],
        );
        await desk.report(agent.id, prior);
        final note = ResearchNote('Check costs', now, origin: prior.key);
        Future<void> run(int day, ResearchNote current, bool due) async {
          final a = linked(byStock ? [msft] : []).copyWith(notes: [current]);
          await store.save([a]);
          final reopened = ResearchDesk(directory: root);
          await ResearchCredential(a)
              .setReportSharing(reopened.archive.db, true);
          var trends = 0;
          await reopened.runDueReports(
            a,
            eligible: () => true,
            now: now.add(Duration(days: day)),
            generate: (input) async {
              if (input.kind == ReportKind.trend) trends++;
              return prior;
            },
          );
          expect(reopened.automationErrors, isEmpty);
          expect(trends, due ? 1 : 0, reason: 'day $day');
        }

        await run(0, note, true);
        await run(1, note, false);
        final changed = note.edited('Check public cash flow');
        await run(2, changed, true);
        Future<void> comment(String text, {bool shared = true}) =>
            desk.setFeedback(
              agent.id,
              prior,
              ReportFeedback(
                rating: 4,
                comment: text,
                updated: now,
                rememberFor: shared ? model : null,
              ),
            );
        await comment('Public spending');
        await run(3, changed, true);
        await run(4, changed, false);
        await comment('Public demand');
        await run(5, changed, true);
        await comment('Public demand', shared: false);
        await run(6, changed, true);
        await comment('Private', shared: false);
        await run(7, changed, false);
        final private = changed.edited('Public sample', remember: false);
        // Opting out through feedback already excluded this report’s notes on day 6.
        await run(8, private, false);
        await run(9, private.edited('Public update'), false);
      },
    );
  }
  test('scope is resolved before top three, never inherited from downstream note use', () async {
    final j = desk.journal(agent.id);
    final view = ReportReview(await desk.archive.review(agent, now: now));
    final history = [
      report(1, origin: id),
      report(2, origin: 'other-feed', related: false),
      report(3, review: view, topic: 'Chips', related: false),
      report(4, review: view, topic: 'Energy', related: false),
      report(5),
      report(6, origin: id, related: false),
      report(7, origin: 'other-feed', related: false),
    ];
    j.reports.addAll(history);
    for (final (i, r) in history.indexed) {
      j.updateFeedback(
        r,
        rating(
          i + 1,
          profile: i == 5
              ? const ModelProfile(service: ModelService.apple)
              : model,
        ),
      );
    }
    final a = agent.copyWith(
      notes: [
        for (final (i, r) in history.indexed)
          ResearchNote(
            'private ${i + 1}',
            now.subtract(Duration(minutes: i)),
            origin: r.key,
            remember: i != 5,
          ),
      ],
    );
    final source = j.memoryFor(a, sourceId: id);
    expect(source.notes.map((n) => n.text), ['private 1']);
    expect(source.feedback.single['comment'], 'comment 1');
    final trend = j.memoryFor(a, trendTopic: ' chips ', samples: packet);
    expect(trend.notes.map((n) => n.text), [
      'private 1',
      'private 3',
      'private 5',
    ]);
    expect(trend.feedback.map((e) => e['comment']), [
      'comment 5',
      'comment 3',
      'comment 1',
    ]);
    expect(j.memoryFor(a).notes, hasLength(6));
    expect(j.memoryFor(a).feedback.map((e) => e['comment']), [
      'comment 7',
      'comment 5',
      'comment 4',
    ]);
    for (final m in [source, trend]) {
      final text = BriefProvider.prompt(
        packet,
        'en',
        memory: m,
        trend: m == trend,
      );
      expect(text, contains('private 1'));
      expect(text, contains('comment 1'));
      expect(text, isNot(contains('private 2')));
      expect(text, isNot(contains(a.notes.first.id)));
    }
    for (final s in [
      BriefProvider.screeningPrompt(packet, []),
      WebResearch.input({1: event}),
    ]) {
      expect(s, isNot(contains('private')));
      expect(s, isNot(contains('comment 1')));
    }
  });
  test('memory-only source edit reuses selected packet after screening eviction and invalidates analysis', () async {
    final calls = ModelCalls(
      desk.archive.db,
      agent.id,
      budget: ResearchCredential(agent).budget,
    );
    final lang = L10n.currentLocale.toLanguageTag();
    Future<bool> allow() async => true;
    Future<void> seed(ReportMemory memory, String text) async {
      await calls.run(
        ModelRequest(
          model,
          packet,
          lang,
          null,
          memory: memory,
          prompts: agent.prompts.resolved(),
        ),
        () async => [
          (text: text, evidenceIds: {event.id}),
        ],
        authorize: allow,
      );
    }

    await calls.screen(
      model,
      packet,
      [],
      () async => [1],
      authorize: allow,
      prompts: agent.prompts.resolved(),
    );
    await seed(const ReportMemory(), 'Initial analysis.');
    final first = (await desk.requestReport(
      agent,
      packet,
      sourceId: id,
    ))!.result!;
    final note = ResearchNote('Check margins', now, origin: first.key);
    final edited = agent.copyWith(notes: [note]);
    await desk.setFeedback(agent.id, first, rating(1));
    await calls.db.run(
      (d) => d.execute(
        "DELETE FROM model_cache WHERE fingerprint NOT GLOB 'report:*'",
      ),
    );
    await seed(
      desk.journal(agent.id).memoryFor(edited, sourceId: id),
      'Updated analysis.',
    );
    await calls.configure(CallLimit.total, (await calls.usage()).total);
    final job = await desk.requestReport(edited, packet, sourceId: id);
    expect(job!.failure, isNull);
    expect(job.result!.claims.single.text, 'Updated analysis.');
    expect(job.result!.feedbackCount, 1);
    expect(job.result!.noteVersions, {note.id: 1});
    final repeat = await desk.requestReport(edited, packet, sourceId: id);
    expect(repeat!.result!.key, job.result!.key);
    await desk.setFeedback(agent.id, first, null);
    expect(
      (await desk.requestReport(edited, packet, sourceId: id))!.failure?.key,
      'callsFull',
    );
  });
  for (final byStock in [false, true]) {
    test(
      'trend cache across restarts by ${byStock ? "stock" : "citation"} ignores unrelated edits',
      () async {
        final calls = ModelCalls(
          desk.archive.db,
          agent.id,
          budget: ResearchCredential(agent).budget,
        );
        final j = desk.journal(agent.id);
        final prior = byStock ? [other] : packet;
        final stocks = byStock ? [msft] : <ResearchStock>[];
        final source = ResearchReport(
          now,
          'source',
          prior,
          [
            (text: 'A related finding.', evidenceIds: {prior.first.id}),
          ],
          stocks: stocks,
          sourceId: id,
        );
        await desk.report(agent.id, source);
        final unrelated = report(30, origin: 'elsewhere', related: false);
        await desk.report(agent.id, unrelated);
        final note = ResearchNote('Trend question', now, origin: source.key);
        final a = linked(stocks).copyWith(notes: [note]);
        await desk.setFeedback(agent.id, source, rating(1));
        final view = await desk.archive.review(a, now: now);
        final memory = j.memoryFor(a, trendTopic: '', samples: view.packet);
        await calls.run(
          ModelRequest(
            model,
            view.packet,
            L10n.currentLocale.toLanguageTag(),
            view.boundary,
            memory: memory,
            stocks: stocks,
            trend: true,
            trendDays: view.days,
            prompts: a.prompts.resolved(),
          ),
          () async => [
            (
              text: 'The current period suggests a change in demand.',
              evidenceIds: {event.id},
            ),
          ],
          authorize: () async => true,
        );
        await calls.configure(CallLimit.total, 1);
        Future<ManualReportTask?> trend(
          ResearchDesk d,
          ResearchAgent current,
        ) => d.requestReport(
          current,
          view.packet,
          topic: '',
          boundary: view.boundary,
          review: ReportReview(view),
        );
        final result = (await trend(desk, a))!.result!;
        expect(result.noteVersions, {note.id: 1});
        expect(result.feedbackCount, 1);
        expect(result.stockIds, source.stockIds);
        await desk.setFeedback(a.id, unrelated, rating(2));
        final reopened = ResearchDesk(directory: root);
        await reopened.load();
        expect((await trend(reopened, a))!.result!.key, result.key);
        expect(
          (await trend(
            reopened,
            a.copyWith(notes: [note.edited('Changed question')]),
          ))!.failure?.key,
          'callsFull',
        );
        await reopened.setFeedback(
          a.id,
          reopened.journal(a.id).reports.firstWhere((r) => r.key == source.key),
          null,
        );
        expect((await trend(reopened, a))!.failure?.key, 'callsFull');
      },
    );
  }
  test(
    'saving shared feedback and notes keeps the in-flight feed refresh',
    () async {
      final started = Completer<void>();
      final fetched = Completer<List<PublicEvidence>>();
      final worker = ResearchDesk(
        directory: root,
        fetcher: (_) {
          started.complete();
          return fetched.future;
        },
      );
      await worker.load();
      final r = report(1, origin: id);
      await worker.report(agent.id, r);
      final refresh = worker.refresh(agent, manual: true);
      await started.future.timeout(const Duration(seconds: 3));
      await worker.setFeedback(agent.id, r, rating(1));
      worker.notesEdited(
        agent,
        agent.copyWith(
          notes: [ResearchNote('Check costs', now, origin: r.key)],
        ),
      );
      fetched.complete([other]);
      await refresh;
      expect(worker.journal(agent.id).events, contains(other.id));
    },
  );
  test('scheduled runs recheck sharing changes for news, trend and combined across restart', () async {
    final original = ResearchReport(now, 'model', packet, [
      (text: 'First finding', evidenceIds: {event.id}),
    ], sourceId: id);
    await desk.report(agent.id, original);
    Future<void> run(
      int day,
      ResearchAgent a,
      List<ReportKind> expected,
    ) async {
      await store.save([a]);
      final reopened = ResearchDesk(directory: root);
      await ResearchCredential(a).setReportSharing(reopened.archive.db, true);
      final kinds = <ReportKind>[];
      await reopened.runDueReports(
        a,
        eligible: () => true,
        now: now.add(Duration(days: day)),
        generate: (input) async {
          kinds.add(input.kind);
          return original;
        },
      );
      expect(reopened.automationErrors, isEmpty);
      expect(kinds, expected, reason: 'day $day');
    }

    final note = ResearchNote('Check costs', now, origin: original.key);
    final edited = agent.copyWith(notes: [note]);
    await run(0, agent, ReportKind.values);
    await run(1, edited, ReportKind.values);
    await run(2, edited, []);
    await desk.setFeedback(agent.id, original, rating(1));
    await run(3, edited, ReportKind.values);
    await desk.setFeedback(agent.id, original, null);
    await run(4, edited, ReportKind.values);
    await run(
      5,
      agent.copyWith(notes: [note.edited('local', remember: false)]),
      ReportKind.values,
    );
    await run(
      6,
      agent.copyWith(notes: [note.edited('local edit', remember: false)]),
      [],
    );
  });
}
