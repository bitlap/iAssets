import 'dart:io';

import 'package:assets/ai/storage/research_credential.dart';

import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:assets/ai/storage/automation_ledger.dart';
import 'package:assets/ai/storage/research_database.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'overlapping workers claim a slot once and resume interrupted scopes',
    () async {
      final dir = await Directory.systemTemp.createTemp('job-claim-');
      addTearDown(() => dir.delete(recursive: true));
      await SqliteResearchStore(directory: dir).save([
        ResearchAgent(id: 'agent', name: 'Job', plan: const ResearchPlan()),
      ]);
      AutomationLedger ledger() =>
          AutomationLedger(ResearchDatabase(dir), 'agent', ReportKind.news);
      final claims = await Future.wait([
        ledger().claim(10),
        ledger().claim(10),
      ]);
      expect(claims.nonNulls, hasLength(1));
      await ledger().success(10, 'source', 'digest');
      await ledger().release(10);
      expect(await ledger().claim(10), {'source': 'digest'});
      expect(await ledger().claim(9), isNull);
      expect(await ledger().claim(11), {'source': 'digest'});
      await ledger().release(10);
      expect(await ledger().claim(11), isNull);
    },
  );

  test(
    'only starting or changing an active report schedule requires a model',
    () {
      const empty = ResearchPlan();
      for (final kind in ReportKind.values) {
        ResearchPlan plan(ReportSchedule schedule) =>
            ResearchPlan(reports: {kind: schedule});
        const enabled = ReportSchedule(enabledSince: 1);
        final original = plan(enabled);
        expect(original.startsReportComparedTo(empty), isTrue);
        expect(
          plan(enabled.change(notify: true)).startsReportComparedTo(original),
          isFalse,
        );
        expect(
          plan(enabled.change(minute: 630)).startsReportComparedTo(original),
          isTrue,
        );
        expect(
          plan(enabled.change(weekday: 4)).startsReportComparedTo(original),
          isTrue,
        );
        expect(
          plan(enabled.change(enabled: false)).startsReportComparedTo(original),
          isFalse,
        );
      }
    },
  );

  test('independent local schedules never backfill before opt-in', () {
    final start = DateTime(2026, 12, 28, 9);
    final daily = const ReportSchedule().change(enabled: true, now: start);
    final weekly = daily.change(weekday: 1, minute: 600, now: start);
    expect(daily.due(start), isNull);
    expect(daily.due(DateTime(2026, 12, 29, 8)), DateTime(2026, 12, 29, 8));
    expect(weekly.due(start), isNull);
    expect(weekly.due(DateTime(2027, 1, 3)), DateTime(2026, 12, 28, 10));
    expect(weekly.change(notify: true).enabledSince, weekly.enabledSince);
    expect(
      weekly.change(enabled: false, notify: true).due(DateTime(2027)),
      isNull,
    );
    expect(const ResearchPlan().hasReports, isFalse);
  });
  test(
    'one report alert per pass counts only enabled agents and new reports',
    () async {
      final dir = await Directory.systemTemp.createTemp('report-alerts-');
      addTearDown(() => dir.delete(recursive: true));
      final now = DateTime.now();
      const f = (
        branch: ResearchBranch.industry,
        address: 'https://example.com/rss',
        purpose: '',
      );
      final agents = [
        for (final id in ['a', 'b', 'silent'])
          ResearchAgent(
            id: id,
            name: id,
            profile: const ModelProfile(
              service: ModelService.openAI,
              model: 'gpt-4o',
            ),
            plan: ResearchPlan(
              subscriptions: const [f],
              reports: {
                ReportKind.news: ReportSchedule(
                  enabledSince: 1,
                  notify: id != 'silent',
                ),
              },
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
      );
      for (final a in agents) {
        await desk.archive.ingest(
          a,
          FeedSource(f.address, f.branch).id,
          [
            (
              id: 'abc',
              version: 1,
              branch: f.branch,
              publishedAt: now,
              source: Uri.parse('https://example.com/abc'),
              fact: 'Story',
            ),
          ],
          {},
          now.millisecondsSinceEpoch,
        );
      }
      var calls = 0;
      Future<void> run() => desk.runReportBatch(
        agents,
        eligible: () => true,
        now: now,
        generate: (input) async {
          calls++;
          return ResearchReport(now, 'model', input.events, [
            (text: 'Summary', evidenceIds: {'abc'}),
          ], sourceId: input.scope);
        },
      );
      await run();
      expect(calls, 0);
      expect(sent, isEmpty);
      // One configuration authorizes every linked agent without consuming
      // a scheduled slot while waiting for the user's decision.
      await ResearchCredential(agents.first)
          .setReportSharing(desk.archive.db, true);
      await run();
      await run();
      expect(calls, 3);
      expect(sent.single.$1, 'reports');
      expect(sent.single.$2, endsWith('· 2'));
    },
  );

  test('SQLite persists per-kind choices, serializes jobs and skips unchanged inputs', () async {
    final dir = await Directory.systemTemp.createTemp('report-jobs-');
    addTearDown(() => dir.delete(recursive: true));
    final store = SqliteResearchStore(directory: dir);
    const f = (
      branch: ResearchBranch.industry,
      address: 'https://example.com/rss',
      purpose: '',
    );
    final now = DateTime.now();
    final a = ResearchAgent(
      id: 'a',
      name: 'Industry',
      profile: const ModelProfile(
        service: ModelService.openAI,
        model: 'gpt-4o',
      ),
      plan: ResearchPlan(
        paused: true,
        subscriptions: const [f],
        reports: {
          for (final k in ReportKind.values.reversed)
            k: ReportSchedule(enabledSince: 1, notify: k == ReportKind.trend),
        },
      ),
    );
    await store.save([a]);
    final saved = (await store.load()).single;
    expect(saved.plan.paused, isTrue);
    expect(saved.plan.schedule(ReportKind.trend).notify, isTrue);
    expect(saved.plan.schedule(ReportKind.news).notify, isFalse);
    final desk = ResearchDesk(directory: dir);
    final feed = FeedSource(f.address, f.branch);
    final e = (
      id: 'abc',
      version: 1,
      branch: f.branch,
      publishedAt: now.subtract(const Duration(hours: 1)),
      source: Uri.parse('https://example.com/abc'),
      fact: 'Example story',
    );
    await desk.archive.ingest(a, feed.id, [e], {}, now.millisecondsSinceEpoch);
    final duplicate = await desk.archive.ingest(
      a,
      feed.id,
      [e],
      {},
      now.millisecondsSinceEpoch,
    );
    expect(duplicate.updates, 0);
    final calls = <ReportKind>[];
    Future<ResearchReport?> generate(ReportInput input) async {
      calls.add(input.kind);
      final r = ResearchReport(
        now.add(Duration(milliseconds: calls.length)),
        'model',
        input.events,
        [
          (text: 'Analysis', evidenceIds: {e.id}),
        ],
        sourceId: input.kind == ReportKind.news ? input.scope : null,
        review: input.review == null ? null : ReportReview(input.review!),
        sourceReportKeys: input.existing?.map((r) => r.key).toList() ?? [],
      );
      await desk.report(a.id, r);
      return r;
    }

    await desk.runDueReports(
      a,
      eligible: () => false,
      now: now,
      generate: generate,
    );
    expect(calls, isEmpty);
    await ResearchCredential(a).setReportSharing(desk.archive.db, true);
    await desk.runDueReports(
      a,
      eligible: () => true,
      now: now,
      generate: generate,
    );
    expect(desk.automationErrors, isEmpty);
    expect(calls, ReportKind.values);
    final reopened = ResearchDesk(directory: dir);
    for (final day in [0, 1]) {
      await reopened.runDueReports(
        saved,
        eligible: () => true,
        now: now.add(Duration(days: day)),
        generate: generate,
      );
    }
    expect(reopened.automationErrors, isEmpty);
    expect(calls, ReportKind.values);
    final revision = (
      id: e.id,
      version: 2,
      branch: e.branch,
      publishedAt: e.publishedAt,
      source: e.source,
      fact: 'Updated story',
    );
    final changes = await desk.archive.ingest(
      a,
      feed.id,
      [revision],
      {},
      now.millisecondsSinceEpoch + 100,
    );
    expect(changes.updates, 1);
    expect(changes.added, 0);
    final next = now.add(const Duration(days: 2));
    final combinedOnly = a.copyWith(
      plan: ResearchPlan(
        subscriptions: const [f],
        reports: {ReportKind.combined: a.plan.schedule(ReportKind.combined)},
      ),
    );
    await store.save([combinedOnly]);
    await desk.runDueReports(
      a,
      eligible: () => true,
      now: next,
      generate: generate,
    );
    final changed = ResearchDesk(directory: dir);
    await changed.runDueReports(
      combinedOnly,
      eligible: () => true,
      now: next,
      generate: generate,
    );
    expect(changed.automationErrors, isEmpty);
    expect(
      calls,
      ReportKind.values,
      reason:
          'Stale settings and invalidated sources must not trigger generation',
    );
    await store.save([a]);
    await changed.runDueReports(
      a,
      eligible: () => true,
      now: next,
      generate: generate,
    );
    expect(calls.skip(3), [ReportKind.news, ReportKind.trend]);
    final refocused = a.copyWith(
      plan: a.plan.copyWith(description: 'Cash flow risks'),
    );
    await store.save([refocused]);
    await ResearchDesk(directory: dir).runDueReports(
      refocused,
      eligible: () => true,
      now: next.add(const Duration(days: 1)),
      generate: generate,
    );
    expect(calls.skip(5), ReportKind.values);
  });
}
