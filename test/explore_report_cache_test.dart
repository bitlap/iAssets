import 'dart:io';

import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_failure.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/models/model_calls.dart';
import 'package:assets/ai/models/research_models.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/storage/research_credential.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'all report types survive restart, request eviction and exhausted quota',
    () async {
      L10n.applyLanguage('en');
      addTearDown(() => L10n.applyLanguage('zh'));
      final dir = await Directory.systemTemp.createTemp('report-cache-');
      addTearDown(() => dir.delete(recursive: true));
      const f = (
        branch: ResearchBranch.industry,
        address: 'https://example.com/rss',
        purpose: '',
      );
      const profile = ModelProfile(
        service: ModelService.openAI,
        model: 'gpt-4o',
      );
      const stocks = [ResearchStock('ex', 'EX', 'Example')];
      final a = ResearchAgent(
        id: 'a',
        name: 'Industry',
        profile: profile,
        webResearch: false,
        plan: const ResearchPlan(
          paused: true,
          stocks: stocks,
          subscriptions: [f],
        ),
      );
      await SqliteResearchStore(directory: dir).save([a]);
      final origin = FeedSource(f.address, f.branch).id;
      final desk = ResearchDesk(directory: dir);
      final now = DateTime.now();
      final e = (
        id: 'abc',
        version: 1,
        branch: f.branch,
        publishedAt: now.subtract(const Duration(hours: 1)),
        source: Uri.parse('https://example.com/abc'),
        fact: 'Example story',
      );
      await desk.archive.ingest(a, origin, [e], {}, now.millisecondsSinceEpoch);
      await desk.load();
      final packet = desk.journal(a.id).events.values.toList();
      final calls = ModelCalls(
        desk.archive.db,
        a.id,
        budget: ResearchCredential(a).budget,
      );
      final denied = await desk.requestReport(a, packet, sourceId: origin);
      expect(
        denied!.failure,
        isA<ResearchFailure>().having((e) => e.key, 'reason', 'modelSharing'),
      );
      expect((await calls.usage()).total, 0);
      expect(desk.manualReport(a.id), same(denied));
      final prompts = a.prompts.resolved();
      final language = L10n.currentLocale.toLanguageTag();
      Future<bool> allow() async => true;
      Future<void> seed(ModelRequest request) async {
        await calls.run(
          request,
          () async => BriefProvider.decode(
            '{"items":[{"text":"A material change for the industry.","ids":[1]}],"stockImpacts":[{"stock":1,"symbol":"EX","direction":"positive","severity":2,"reason":"Higher orders","ids":[1]}]}',
            request.events,
            stocks: stocks,
          ),
          authorize: allow,
        );
      }

      await calls.screen(
        profile,
        packet,
        a.plan.stocks,
        () async => [1],
        authorize: allow,
        prompts: prompts,
      );
      await seed(
        ModelRequest(
          profile,
          packet,
          language,
          null,
          stocks: stocks,
          prompts: prompts,
        ),
      );
      final first = await desk.requestReport(a, packet, sourceId: origin);
      expect(first!.failure, isNull);
      final source = first.result!;
      expect(desk.manualReport(a.id), isNull);
      final syn = ReportSynthesis([source]);
      await seed(
        ModelRequest(
          profile,
          syn.events,
          language,
          null,
          prompts: prompts,
          stocks: stocks,
          synthesis: syn,
        ),
      );
      final combined = await desk.requestReport(a, packet);
      expect(combined!.failure, isNull);
      expect(desk.manualReport(a.id), isNull);
      final view = await desk.archive.review(a, days: 30, now: now);
      await seed(
        ModelRequest(
          profile,
          view.packet,
          language,
          view.boundary,
          stocks: stocks,
          trend: true,
          trendDays: view.days,
          prompts: prompts,
        ),
      );
      final trend = await desk.requestReport(
        a,
        view.packet,
        review: ReportReview(view),
        boundary: view.boundary,
        topic: '',
      );
      expect(trend!.failure, isNull);
      expect(desk.manualReport(a.id), isNull);

      final before = (await calls.usage()).total;
      expect(
        await desk.cachedReport(a, packet, sourceId: origin),
        same(source),
      );
      expect(await desk.cachedReport(a, packet), same(combined.result));
      expect(
        await desk.cachedReport(a, view.packet, trend: view, topic: ''),
        same(trend.result),
      );
      final edited = a.copyWith(
        name: 'PRIVATE',
        plan: a.plan.copyWith(description: 'Cloud margins'),
      );
      expect(
        edited.analysisPrompts.snapshot(PromptKind.source).role,
        contains('Cloud margins'),
      );
      expect(
        BriefProvider.instructions(edited.analysisPrompts),
        isNot(contains('PRIVATE')),
      );
      expect(await desk.cachedReport(edited, packet, sourceId: origin), isNull);
      expect(await desk.cachedReport(edited, packet), isNull);
      expect(
        await desk.cachedReport(edited, view.packet, trend: view, topic: ''),
        isNull,
      );
      expect(
        await desk.cachedReport(a.copyWith(reuseReports: false), packet),
        isNull,
      );
      expect((await calls.usage()).total, before);
      final audit = ReportAudit(trend.result!, stale: false);
      expect(audit.comparable, isFalse);
      expect(audit.label, 'weakEvidence');
      expect(source.changesFrom(source), (added: 0, removed: 0, revised: 0));

      // Keep both levels of cache populated. Manual regeneration must check
      // quota instead of returning the old report or the cached model answer.
      expect(a.reuseReports, isTrue);
      final fresh = a.copyWith(reuseReports: false);
      await calls.configure(CallLimit.total, (await calls.usage()).total);
      final forced = [
        await desk.requestReport(fresh, packet, sourceId: origin),
        await desk.requestReport(fresh, packet),
        await desk.requestReport(
          fresh,
          view.packet,
          review: ReportReview(view),
          boundary: view.boundary,
          topic: '',
        ),
      ];
      expect(forced.map((job) => job!.failure?.key), everyElement('callsFull'));
      expect(desk.journal(a.id).reports, hasLength(3));
      final phases = <String>[];
      await expectLater(
        desk.generateReport(
          fresh,
          packet,
          isActive: () => true,
          combine: true,
          sources: {origin: packet},
          regenerate: true,
          progress: (key, _) => phases.add(key),
        ),
        throwsA(isA<LimitReached>()),
      );
      expect(phases, ['reportCombining']);
      expect(
        (await desk.generateReport(
          fresh,
          packet,
          isActive: () => true,
          existing: [source],
        ))!.key,
        combined.result!.key,
      );
      expect((await desk.requestReport(a, packet))!.reused, isTrue);

      await calls.db.run(
        (d) => d.execute(
          "DELETE FROM model_cache WHERE fingerprint NOT GLOB 'report:*'",
        ),
      );
      await calls.db.run((d) => d.execute('UPDATE model_cache SET created=0'));
      final total = (await calls.usage()).total;
      await calls.configure(CallLimit.total, total);
      final reopened = ResearchDesk(directory: dir);
      await reopened.load();
      final saved = reopened.journal(a.id).reports;
      expect(saved, hasLength(3));
      for (final task in [first, combined, trend]) {
        expect(
          reopened.reportTaskTarget([a], task.requestId)?.report?.key,
          task.result!.key,
        );
      }
      for (final r in saved) {
        expect(r.impacts.single.stock.code, 'EX');
        expect(r.impacts.single.ids, [e.id]);
      }
      final later = await reopened.archive.review(
        a,
        days: 30,
        now: now.add(const Duration(days: 2)),
      );
      final again = [
        await reopened.requestReport(a, packet, sourceId: origin),
        await reopened.requestReport(a, packet),
        await reopened.requestReport(
          a,
          later.packet,
          review: ReportReview(later),
          boundary: later.boundary,
          topic: '',
        ),
      ];
      expect(again.map((t) => t!.failure), everyElement(isNull));
      expect(again.map((t) => t!.reused), everyElement(isTrue));
      expect(again.map((t) => t!.result!.key), [
        source.key,
        combined.result!.key,
        trend.result!.key,
      ]);
      final week = await reopened.archive.review(a, days: 7, now: now);
      expect(week.sinceReport, isNull);
      expect(week.packet, later.packet);
      final differentRange = await reopened.requestReport(
        a,
        week.packet,
        review: ReportReview(week),
        boundary: week.boundary,
        topic: '',
      );
      expect(differentRange!.failure?.key, 'callsFull');
      final scheduled = await reopened.generateReport(
        a,
        packet,
        existing: [source],
        isActive: () => true,
      );
      expect(scheduled!.key, combined.result!.key);
      expect(reopened.journal(a.id).reports, hasLength(3));
      expect((await calls.usage()).total, total);
      await expectLater(
        reopened.generateReport(
          a.copyWith(
            notes: [ResearchNote('Check demand', now, origin: source.key)],
          ),
          packet,
          existing: [source],
          isActive: () => true,
        ),
        throwsA(isA<LimitReached>()),
      );
      final changed = a.copyWith(webResearch: true);
      expect(
        (await reopened.requestReport(
          changed,
          packet,
          sourceId: origin,
        ))!.failure,
        isNotNull,
      );
      await calls.clearCache();
      await calls.configure(CallLimit.total, total + 1);
      await calls.screen(
        profile,
        packet,
        a.plan.stocks,
        () async => [],
        authorize: allow,
        prompts: prompts,
      );
      Future<String?> emptyResult() async {
        final job = (await reopened.requestReport(
          a,
          packet,
          sourceId: origin,
        ))!;
        if (job.notice != null) expect(job.failure, isNull);
        return job.notice ?? job.failure?.key;
      }

      expect(await emptyResult(), 'exploreEmptyFeed');
      await calls.db.run(
        (d) => d.execute(
          "DELETE FROM model_cache WHERE fingerprint NOT GLOB 'report:*'",
        ),
      );
      expect(await emptyResult(), 'exploreEmptyFeed');
      await calls.clearCache();
      expect(await emptyResult(), 'callsFull');
    },
  );
  test('combined runs only reanalyze sources with changed selections', () async {
    final dir = await Directory.systemTemp.createTemp('source-reuse-');
    addTearDown(() => dir.delete(recursive: true));
    const feeds = [
      (
        branch: ResearchBranch.industry,
        address: 'https://alpha.example/rss',
        purpose: '',
      ),
      (
        branch: ResearchBranch.industry,
        address: 'https://beta.example/rss',
        purpose: '',
      ),
    ];
    const profile = ModelProfile(service: ModelService.openAI, model: 'gpt-4o');
    final agent = ResearchAgent(
      id: 'agent',
      name: 'Industry',
      profile: profile,
      webResearch: false,
      plan: const ResearchPlan(paused: true, subscriptions: feeds),
    );
    await SqliteResearchStore(directory: dir).save([agent]);
    final desk = ResearchDesk(directory: dir);
    final calls = ModelCalls(
      desk.archive.db,
      agent.id,
      budget: ResearchCredential(agent).budget,
    );
    final prompts = agent.prompts.resolved();
    final language = L10n.currentLocale.toLanguageTag();
    final now = DateTime.now();
    final origins = [for (final f in feeds) FeedSource(f.address, f.branch).id];
    final items = [
      for (final id in ['alpha', 'beta', 'extra', 'update'])
        (
          id: id,
          version: 1,
          branch: ResearchBranch.industry,
          publishedAt: now.subtract(const Duration(hours: 1)),
          source: Uri.https('example.org', '/$id'),
          fact: 'News about $id',
        ),
    ];
    Future<bool> allow() async => true;
    Future<void> prime(ModelRequest req) async {
      await calls.run(
        req,
        () async => [
          (
            text: 'Analysis of ${req.events.first.fact}',
            evidenceIds: {req.events.first.id},
          ),
        ],
        authorize: allow,
      );
    }

    for (var i = 0; i < items.length; i++) {
      await desk.archive.ingest(
        agent,
        origins[i == 1 ? 1 : 0],
        [items[i]],
        {},
        now.millisecondsSinceEpoch,
      );
    }
    await desk.load();
    final events = desk.journal(agent.id).events;
    final packet = [for (final e in items) events[e.id]!];
    Future<void> screen(List<int> indices) async {
      await calls.screen(
        profile,
        [for (final i in indices) packet[i]],
        agent.plan.stocks,
        () async => [1],
        authorize: allow,
        prompts: prompts,
      );
    }

    // A structured abstention is a normal outcome, even after a restart.
    await screen([2]);
    final weak = ModelRequest(
      profile,
      [packet[2]],
      language,
      null,
      prompts: prompts,
    );
    await expectLater(
      calls.run(
        weak,
        () async => throw const InsufficientEvidence(),
        authorize: allow,
      ),
      throwsA(isA<InsufficientEvidence>()),
    );
    final before = (await calls.usage()).total;
    final reopened = ResearchDesk(directory: dir);
    await reopened.load();
    for (final id in [origins.first, null]) {
      final job = await reopened.requestReport(agent, [
        packet[2],
      ], sourceId: id);
      expect(job!.notice, 'weakEvidence');
      expect(job.failure, isNull);
      expect(job.result, isNull);
    }
    expect((await calls.usage()).total, before);
    expect(reopened.journal(agent.id).reports, isEmpty);
    final reports = <ResearchReport>[];
    for (var i = 0; i < 2; i++) {
      await screen([i]);
      final one = [packet[i]];
      await prime(
        ModelRequest(profile, one, language, null, prompts: prompts)
          ..coverage = 'S',
      );
      reports.add(
        (await desk.requestReport(agent, one, sourceId: origins[i]))!.result!,
      );
    }
    // Backdate all request entries and source indexes, then prime only the
    // final analysis. The changed candidate list still selects the same story.
    await calls.db.run((d) => d.execute('UPDATE model_cache SET created=1'));
    await screen([0, 2]);
    final syn = ReportSynthesis(reports);
    await prime(
      ModelRequest(
        profile,
        syn.events,
        language,
        null,
        prompts: prompts,
        synthesis: syn,
      ),
    );
    final total = (await calls.usage()).total;
    await calls.configure(CallLimit.total, total);
    final batch = packet.take(3).toList();
    final first = await desk.requestReport(agent, batch);
    expect(first!.failure, isNull);
    expect(first.result!.sourceReportKeys, reports.map((r) => r.key));
    expect(first.result!.selection, (
      candidates: 2,
      selected: 2,
      originals: 0,
      summaries: 2,
    ));
    expect(desk.journal(agent.id).reports, hasLength(3));
    await calls.db.run(
      (d) => d.execute(
        "DELETE FROM model_cache WHERE fingerprint NOT GLOB 'report:*'",
      ),
    );
    final repeated = await desk.requestReport(agent, batch);
    expect(repeated!.result, same(first.result));
    expect((await calls.usage()).total, total);

    // New selected evidence requires new analysis of alpha only. The final
    // synthesis has no quota, so its retry must keep the completed source.
    await calls.configure(CallLimit.total, total + 2);
    await screen([3, 0, 2]);
    await prime(
      ModelRequest(profile, [packet[3]], language, null, prompts: prompts),
    );
    final changed = [packet[3], ...batch];
    final pending = await desk.requestReport(agent, changed);
    expect(pending!.failure?.key, 'callsFull');
    final history = desk.journal(agent.id).reports;
    expect(history, hasLength(4));
    expect(history.first.sourceId, origins.first);
    expect(history.first.events.single.id, 'update');
    await calls.configure(CallLimit.total, total + 3);
    final updated = ReportSynthesis([history.first, reports.last]);
    await prime(
      ModelRequest(
        profile,
        updated.events,
        language,
        null,
        prompts: prompts,
        synthesis: updated,
      ),
    );
    final retry = await desk.requestReport(agent, changed);
    expect(retry!.result!.sourceReportKeys, updated.sourceReportKeys);
    expect(history, hasLength(5));

    // A tighter cap reuses the winning source and only changes synthesis.
    final limited = agent.copyWith(combinedSourceLimit: 1);
    final one = ReportSynthesis([history[1]]);
    await calls.configure(CallLimit.total, total + 4);
    await prime(
      ModelRequest(
        profile,
        one.events,
        language,
        null,
        prompts: prompts,
        synthesis: one,
      ),
    );
    final capped = await desk.requestReport(limited, changed);
    expect(capped!.failure, isNull);
    expect(capped.result!.sourceReportKeys, one.sourceReportKeys);
    expect(await desk.cachedReport(limited, changed), same(capped.result));
    expect(history, hasLength(6));
  });
  test(
    'batch retries, source edits and note edits reuse unaffected digests',
    () async {
      final dir = await Directory.systemTemp.createTemp('batch-cache-');
      addTearDown(() => dir.delete(recursive: true));
      const profile = ModelProfile(
        service: ModelService.openAI,
        model: 'gpt-4o',
      );
      final a = ResearchAgent(id: 'a', name: 'Markets', profile: profile);
      await SqliteResearchStore(directory: dir).save([a]);
      final desk = ResearchDesk(directory: dir);
      final calls = ModelCalls(
        desk.archive.db,
        a.id,
        budget: ResearchCredential(a).budget,
      );
      final language = L10n.currentLocale.toLanguageTag();
      final now = DateTime.now();
      final reports = <ResearchReport>[];
      for (var i = 0; i < 16; i++) {
        final e = (
          id: 'news$i',
          version: 1,
          branch: ResearchBranch.industry,
          publishedAt: DateTime.fromMillisecondsSinceEpoch(
            now.millisecondsSinceEpoch,
          ),
          source: Uri.https('example.org', '/$i'),
          fact: 'News $i',
        );
        await desk.archive.ingest(
          a,
          'origin$i',
          [e],
          {},
          now.millisecondsSinceEpoch,
        );
        final report = ResearchReport(
          now.subtract(Duration(seconds: i + 1)),
          'model',
          [e],
          [
            (text: 'Assessment $i', evidenceIds: {e.id}),
          ],
          sourceId: 'origin$i',
        );
        await desk.report(a.id, report);
        reports.add(report);
      }
      final notes = [
        ResearchNote('Private research note', now, origin: reports.first.key),
      ];
      var sends = 0;
      var interrupted = true;
      Future<ReportSynthesis?> reduce() => ReportSynthesis.reduce(
        reports,
        notes: notes,
        summarize: (batch, level, index, total) async {
          expect(batch.notes, isEmpty);
          expect(batch.feedback, isEmpty);
          expect(batch.intermediate, isTrue);
          final prompt = BriefProvider.prompt(
            batch.events,
            language,
            synthesis: batch,
          );
          expect(prompt, contains('Intermediate digest only'));
          expect(prompt, contains('At most 3 items'));
          expect(batch.inputs, hasLength(8));
          if (index == 2 && interrupted) return null;
          return calls.run(
            ModelRequest(
              profile,
              batch.events,
              language,
              null,
              synthesis: batch,
              prompts: a.prompts.resolved(),
            ),
            () async {
              sends++;
              return [
                (text: 'Digest $sends', evidenceIds: {batch.events.first.id}),
              ];
            },
            authorize: () async => true,
          );
        },
      );
      expect(await reduce(), isNull);
      expect(sends, 1);
      interrupted = false;
      final result = (await reduce())!;
      expect(sends, 2);
      expect(result.sourceReportKeys, reports.map((r) => r.key));
      expect(result.events.map((e) => e.id), ['news0', 'news8']);
      expect(result.notes, notes);
      notes[0] = notes.first.edited('Different private note');
      await reduce();
      expect(sends, 2);
      final first = reports.first;
      reports[0] = ResearchReport(now, 'model', first.events, [
        (text: 'New analysis', evidenceIds: {first.events.single.id}),
      ], sourceId: first.sourceId);
      await desk.report(a.id, reports.first);
      final revised = (await reduce())!;
      expect(sends, 3);
      await calls.run(
        ModelRequest(
          profile,
          revised.events,
          language,
          null,
          synthesis: revised,
          prompts: a.prompts.resolved(),
        ),
        () async => [
          (text: 'Final analysis', evidenceIds: {'news8'}),
        ],
        authorize: () async => true,
      );
      await calls.configure(CallLimit.total, 4);
      Future<ResearchReport?> generate() => desk.generateReport(
        a.copyWith(notes: notes),
        [],
        existing: reports,
        isActive: () => true,
      );
      final saved = await generate();
      expect(saved!.sourceReportKeys, revised.sourceReportKeys);
      expect(saved.claims.single.evidenceIds, {'news8'});
      expect(saved.noteCount, 1);
      await calls.db.run(
        (d) => d.execute(
          "DELETE FROM model_cache WHERE fingerprint NOT GLOB 'report:*'",
        ),
      );
      expect(await generate(), same(saved));
      expect((await calls.usage()).total, 4);
      expect(
        desk.journal(a.id).reports.where((r) => r.isCombined),
        hasLength(1),
      );
    },
  );
}
