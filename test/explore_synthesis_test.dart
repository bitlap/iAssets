import 'dart:convert';
import 'dart:io';

import 'package:assets/ai/feed_source.dart';
import 'package:assets/ai/model_calls.dart';
import 'package:assets/ai/research_agent.dart';
import 'package:assets/ai/research_desk.dart';
import 'package:assets/ai/research_models.dart';
import 'package:assets/ai/research_presets.dart';
import 'package:assets/ai/research_runtime.dart';
import 'package:assets/ai/research_store.dart';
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
      s.coversAll(
        BriefProvider.decode('[{"ids":[1],"text":"Partial"}]', s.events),
      ),
      isFalse,
    );
    final claims = BriefProvider.decode(
      '[{"ids":[1,2,3,4,5,6,7,8,9],"text":"Combined findings"}]',
      s.events,
    );
    expect(s.coversAll(claims), isTrue);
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
    'external note sharing is opt-in, stored per agent and scoped to the model',
    () async {
      final dir = await Directory.systemTemp.createTemp('report-notes-');
      addTearDown(() => dir.delete(recursive: true));
      final store = SqliteResearchStore(directory: dir);
      const runtime = ResearchRuntime();
      final agent = researchPresets((k) => k).first.copyWith(
        notes: [
          ResearchNote('visible', DateTime.utc(2026)),
          ResearchNote('second', DateTime.utc(2026)),
        ],
        profile: const ModelProfile(service: ModelService.openAI, model: 'a'),
      );
      expect(runtime.reportNotes(agent), isEmpty);
      await store.save([agent.copyWith(shareReportNotes: true)]);
      final saved = (await store.load()).single;
      expect(
        runtime.reportNotes(saved).map((n) => n.text),
        unorderedEquals(['visible', 'second']),
      );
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
        runtime.reportNotes(saved.copyWith(shareReportNotes: false)),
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
        2,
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
        noteCount: 1,
      );
      expect(ResearchReport.fromJson(result.toJson()).noteCount, 1);
      expect(jsonEncode(result.toJson()), isNot(contains('manual hypothesis')));
    },
  );
}
