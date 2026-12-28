import 'dart:convert';
import 'dart:io';

import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/models/model_calls.dart';
import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/models/research_models.dart';
import 'package:assets/ai/core/research_presets.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  PublicEvidence item(int n) => (
    id: 'id$n',
    version: 1,
    branch: ResearchBranch.macro,
    publishedAt: DateTime.utc(2026, 1, n + 1),
    source: Uri.parse('https://example.org/$n'),
    fact: 'Primary headline $n',
  );
  test('note links survive edits and restart, point only to cited articles and disappear with the report', () async {
    final dir = await Directory.systemTemp.createTemp('note-links-');
    addTearDown(() => dir.delete(recursive: true));
    final store = SqliteResearchStore(directory: dir);
    final time = DateTime.utc(2026);
    final note = ResearchNote('private note', time);
    final twin = ResearchNote('private note', time);
    final agent = ResearchAgent(id: 'demo', name: 'Test', notes: [note, twin]);
    await store.save([agent]);
    final desk = ResearchDesk(directory: dir);
    await desk.load();
    final report = ResearchReport(
      time,
      'model',
      [item(1), item(2)],
      [
        (text: 'Summary', evidenceIds: {'id1'}),
      ],
      noteVersions: ResearchNote.versions([note]),
    );
    await desk.report(agent.id, report);
    expect(jsonEncode(report.toJson()), isNot(contains('private note')));
    final changed = note.edited('updated note');
    await store.save([
      agent.copyWith(notes: [twin, changed]),
    ]);
    final loaded = (await store.load()).single;
    final reopened = ResearchDesk(directory: dir);
    await reopened.load();
    final journal = reopened.journal(agent.id);
    expect(journal.reportsFor(loaded.notes.first), isEmpty);
    final saved = journal.reportsFor(loaded.notes.last).single;
    expect(saved.citations.single.source, item(1).source);
    expect(saved.noteVersions[changed.id], 1);
    expect(loaded.notes.last.revision, 2);
    expect(loaded.notes.last.id, note.id);
    await reopened.report(agent.id, saved, remove: true);
    expect(journal.reportsFor(changed), isEmpty);
    expect((await store.load()).single.notes, hasLength(2));
  });

  test(
    'origin and synthesis links stay distinct across reload and delete',
    () async {
      final dir = await Directory.systemTemp.createTemp('note-origin-');
      addTearDown(() => dir.delete(recursive: true));
      final store = SqliteResearchStore(directory: dir);
      final source = ResearchReport(
        DateTime.utc(2026),
        'model',
        [item(1), item(2)],
        [
          (text: 'First', evidenceIds: {'id1'}),
        ],
        sourceId: 'source',
      );
      final note = ResearchNote('local', DateTime.now(), origin: source.key);
      final other = ResearchNote(
        'other',
        DateTime.now(),
        origin: source.key + 1,
      );
      final agent = ResearchAgent(
        id: 'demo',
        name: 'Test',
        notes: [note, other],
      );
      await store.save([agent]);
      final desk = ResearchDesk(directory: dir);
      await desk.load();
      await desk.report(agent.id, source);
      final saved = (await store.load()).single.notes.first;
      expect(saved.remember, isTrue);
      expect(source.noteCount, 0);
      expect(
        desk.journal(agent.id).reportsFor(saved).single.citations.single.source,
        item(1).source,
      );
      expect(source.links(saved.edited('edited')), isTrue);
      await desk.report(agent.id, source, remove: true);
      expect((await store.load()).single.notes.single.id, other.id);
    },
  );

  test('each active feed has its own selection budget', () {
    final agent = researchPresets((k) => k).first;
    final ids = agent.plan.sources
        .map((f) => FeedSource(f.address, f.branch).id)
        .toList();
    final items = List.generate(12, item);
    final packets = sourcePackets(agent, items, {
      for (int i = 1; i <= 9; i++) items[i].id: ids.first,
      items.first.id: ids.last,
      items.last.id: 'disabled',
    });
    expect(packets.keys, orderedEquals(ids));
    expect(packets[ids.first], hasLength(9));
    expect(packets[ids.last], [items.first]);
    expect(sourcePackets(agent, items, {}), isEmpty);
  });
  ResearchReport report(int n, {String text = 'Source assessment'}) {
    final items = [item(n * 2), item(n * 2 + 1)];
    return ResearchReport(
      DateTime.utc(2026),
      'model',
      items,
      BriefProvider.decode(
        jsonEncode([
          {
            'text': text,
            'ids': [2],
          },
        ]),
        items,
      ),
      sourceId: 'private-$n',
      requestKey: 'key',
      locale: 'en',
    );
  }

  test('long findings split by size and multi-level reductions preserve primary citations', () async {
    for (final count in [6, 72]) {
      final levels = <int>{};
      final reports = List.generate(
        count,
        (i) => report(
          i,
          text: count == 6 ? 'Long assessment. ' * 400 : 'Assessment $i',
        ),
      );
      final result = await ReportSynthesis.reduce(
        reports,
        summarize: (batch, level, index, total) async {
          levels.add(level);
          expect(batch.inputs.length, inInclusiveRange(2, 8));
          expect(index, inInclusiveRange(1, total));
          return [
            (
              text: 'Digest',
              evidenceIds: batch.events.map((e) => e.id).toSet(),
            ),
          ];
        },
      );
      expect(levels.length, count == 6 ? 1 : 2);
      expect(result!.inputs.length, lessThanOrEqualTo(8));
      expect(result.sourceReportKeys, hasLength(count));
      expect(
        result.events.map((e) => e.id),
        List.generate(count, (i) => 'id${i * 2 + 1}'),
      );
    }
  });
  test('synthesis uses only cited findings and maps every citation to the original', () {
    final reports = List.generate(9, (i) => report(i));
    final first = ResearchReport.fromJson(
      jsonDecode(jsonEncode(reports.first.toJson())),
    );
    expect(first.sourceId, 'private-0');
    expect(first.requestKey, 'key');
    final s = ReportSynthesis([first, ...reports.skip(1)]);
    expect(
      s.events.map((e) => e.id),
      List.generate(9, (i) => 'id${2 * i + 1}'),
    );
    final prompt = BriefProvider.prompt(s.events, 'en', synthesis: s);
    expect(prompt, contains('Source assessment'));
    for (final value in ['Primary headline', 'private-', 'example.org']) {
      expect(prompt, isNot(contains(value)));
    }
    expect(
      BriefProvider.decode(
        '[{"ids":[1],"text":"Partial"}]',
        s.events,
      ).single.evidenceIds,
      {'id1'},
    );
    expect(prompt, contains('Omit irrelevant or redundant sources'));
    final claims = BriefProvider.decode(
      '[{"ids":[1,2,3,4,5,6,7,8,9],"text":"Combined findings"}]',
      s.events,
    );
    expect(claims.single.evidenceIds, contains('id17'));
    expect(() => ReportSynthesis([first, first]), throwsFormatException);
  });
  test('a different source conclusion invalidates synthesis cache', () {
    String key(String text) {
      final s = ReportSynthesis([report(0), report(1, text: text)]);
      return ModelRequest(
        const ModelProfile(service: ModelService.apple),
        s.events,
        'en',
        null,
        synthesis: s,
      ).fingerprint;
    }

    expect(key('Stable'), isNot(key('Volatile')));
  });
  test(
    'new report notes participate by default, with per-note and model controls',
    () async {
      final dir = await Directory.systemTemp.createTemp('report-notes-');
      addTearDown(() => dir.delete(recursive: true));
      final store = SqliteResearchStore(directory: dir);
      const runtime = ResearchRuntime();
      final agent = ResearchAgent(
        id: 'test',
        name: 'Test',
        notes: [
          ResearchNote('visible', DateTime.utc(2026), origin: 1),
          ResearchNote(
            'second',
            DateTime.utc(2026),
            origin: 2,
            remember: false,
          ),
        ],
        profile: const ModelProfile(service: ModelService.openAI, model: 'a'),
      );
      expect(runtime.reportNotes(agent).single.text, 'visible');
      expect(agent.notes.last.edited('edited').remember, isFalse);
      await store.save([agent]);
      final saved = (await store.load()).single;
      expect(runtime.reportNotes(saved).map((n) => n.text), ['visible']);
      expect(
        runtime.reportNotes(
          saved.copyWith(
            profile: const ModelProfile(
              service: ModelService.openAI,
              model: 'b',
            ),
          ),
        ),
        isEmpty,
      );
      expect(
        runtime.reportNotes(saved.copyWith(notes: [saved.notes.last])),
        isEmpty,
      );
      expect(
        runtime
            .reportNotes(
              agent.copyWith(
                profile: const ModelProfile(service: ModelService.apple),
              ),
            )
            .length,
        0,
      );
    },
  );
  test(
    'manual hypotheses affect only synthesis and cannot supply a citation',
    () {
      final source = report(1);
      ReportSynthesis combined(String text) => ReportSynthesis(
        [source],
        notes: [ResearchNote(text, DateTime.utc(2001))],
      );
      final s = combined('manual hypothesis');
      expect(ReportSynthesis([source]).inputs, hasLength(1));
      expect(
        BriefProvider.prompt(source.events, 'en'),
        isNot(contains('manual hypothesis')),
      );
      final prompt = BriefProvider.prompt(s.events, 'en', synthesis: s);
      expect(prompt, contains('manual hypothesis'));
      expect(prompt, contains('supports, overturns or leaves unresolved'));
      expect(prompt, contains('Never imply access to other history'));
      expect(prompt, contains('Do not browse'));
      expect(prompt, contains('headline-only'));
      expect(prompt, isNot(contains('site:<source>')));
      expect(prompt, isNot(contains('2001-01')));
      expect(s.events, hasLength(1));
      expect(
        BriefProvider.decode('[{"ids":[2],"text":"Invalid"}]', s.events),
        isEmpty,
      );
      String key(ReportSynthesis input) => ModelRequest(
        const ModelProfile(service: ModelService.apple),
        input.events,
        'en',
        null,
        synthesis: input,
      ).fingerprint;
      expect(key(s), isNot(key(combined('edited'))));
      final result = ResearchReport(
        DateTime.utc(2026),
        'model',
        s.events,
        source.claims,
        noteVersions: ResearchNote.versions(s.notes),
      );
      expect(ResearchReport.fromJson(result.toJson()).noteCount, 1);
      expect(jsonEncode(result.toJson()), isNot(contains('manual hypothesis')));
    },
  );
}
