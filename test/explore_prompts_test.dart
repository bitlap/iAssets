import 'dart:convert';
import 'dart:io';

import 'package:assets/ai/models/model_calls.dart';
import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/models/research_models.dart';
import 'package:assets/ai/core/research_presets.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:assets/ai/storage/research_database.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const profile = ModelProfile(service: ModelService.deepSeek, model: 'test');
  const defaults = AgentPrompts();
  final custom = defaults
      .change(PromptKind.role, 'my-role')
      .change(PromptKind.source, 'my-source')
      .change(PromptKind.trend, 'my-trend')
      .change(PromptKind.combined, 'my-combined');
  final events = <PublicEvidence>[
    (
      id: 'e1',
      fact: 'Example announcement',
      publishedAt: DateTime.utc(2026),
      version: 1,
      branch: ResearchBranch.company,
      source: Uri.parse('https://example.org/a'),
    ),
  ];
  final combined = ReportSynthesis([
    ResearchReport(DateTime.utc(2026), 'test', events, [
      (text: 'First finding', evidenceIds: {'e1'}),
    ], sourceId: 's'),
  ]);

  test('cross-language reading prefers current reports without modifying archived prompts', () {
    L10n.applyLanguage('zh');
    addTearDown(() => L10n.applyLanguage('zh'));
    final agent = researchPresets(L10n.t).first;
    final prompts = agent.analysisPrompts.snapshot(PromptKind.combined);
    final saved = ResearchReport(DateTime.utc(2026), 'test', events, [
      (text: '中文报告', evidenceIds: {'e1'}),
    ], prompts: prompts);
    final json = agent.prompts.resolved().toJson();
    json['source'] = '自定义资讯提示词';
    L10n.applyLanguage('en');
    final loaded = AgentPrompts.fromJson(json);
    expect(loaded.overrides, {PromptKind.source: '自定义资讯提示词'});
    expect(loaded[PromptKind.trend], L10n.t('defaultTrend'));
    expect(
      loaded.localizedSnapshot(PromptKind.combined, prompts.task),
      L10n.t('defaultCombined'),
    );
    expect(
      loaded.localizedSnapshot(PromptKind.role, prompts.role),
      researchPresets(L10n.t).first.analysisPrompts[PromptKind.role],
    );
    expect(loaded.localizedSnapshot(PromptKind.source, '自定义资讯提示词'), '自定义资讯提示词');
    expect(saved.prompts, prompts);
    expect([saved].forReading, saved);
    final english = ResearchReport(
      DateTime.utc(2025),
      'test',
      events,
      saved.claims,
    );
    expect([saved, english].forReading, english);
  });

  test('saved report keeps resolved prompts after edits, feedback and language changes', () async {
    L10n.applyLanguage('zh');
    addTearDown(() => L10n.applyLanguage('zh'));
    final dir = await Directory.systemTemp.createTemp('report-prompts-');
    addTearDown(() => dir.delete(recursive: true));
    final store = SqliteResearchStore(directory: dir);
    final agent = researchPresets(L10n.t).first;
    await store.save([agent]);
    final archive = ResearchArchive(ResearchDatabase(dir));
    final original = agent.prompts.resolved();
    final role = agent.prompts[PromptKind.role];
    final source = agent.prompts[PromptKind.source];
    final request = ModelRequest(
      profile,
      events,
      'zh',
      null,
      prompts: original,
    );
    final report = ResearchReport(
      DateTime.utc(2026),
      'test',
      events,
      [
        (text: 'Finding', evidenceIds: {'e1'}),
      ],
      sourceId: 's',
      prompts: request.promptSnapshot,
      cached: true,
    );
    await archive.report(agent.id, report, false);
    await store.save([agent.copyWith(prompts: custom)]);
    L10n.applyLanguage('en');
    expect(original[PromptKind.role], role);
    expect(agent.prompts[PromptKind.role], isNot(role));
    final previous = (await archive.load())[agent.id]!.reports.single;
    await archive.setFeedback(
      agent.id,
      previous,
      ReportFeedback(rating: 4, comment: '', updated: DateTime.utc(2026)),
    );
    final saved = (await archive.load())[agent.id]!.reports.single;
    expect(saved.prompts, (role: role, task: source));
    expect(saved.promptKind, PromptKind.source);
    expect(saved.feedback!.rating, 4);
    expect(
      ResearchReport.fromJson(saved.toJson()..remove('prompts')).prompts,
      isNull,
    );
    expect(
      jsonEncode(ReportSynthesis([saved]).inputs),
      isNot(contains(source)),
    );
    await archive.report(agent.id, saved, true);
    expect((await archive.load())[agent.id]?.reports ?? [], isEmpty);
  });

  test('each model request snapshots only its own prompts', () {
    for (final kind in [
      PromptKind.source,
      PromptKind.combined,
      PromptKind.trend,
    ]) {
      final request = ModelRequest(
        profile,
        events,
        'en',
        null,
        prompts: custom,
        synthesis: kind == PromptKind.combined ? combined : null,
        trend: kind == PromptKind.trend,
      );
      expect(request.promptSnapshot, (role: 'my-role', task: custom[kind]));
    }
  });

  test(
    'template defaults, overrides and resetting one or all survive SQLite',
    () async {
      final dir = await Directory.systemTemp.createTemp('prompt-store-');
      addTearDown(() => dir.delete(recursive: true));
      final store = SqliteResearchStore(directory: dir);
      final presets = researchPresets(L10n.t);
      expect(
        presets.map((a) => a.prompts[PromptKind.role]).toSet(),
        hasLength(3),
      );
      for (final kind in PromptKind.values) {
        for (final language in L10n.languages.keys) {
          expect(L10n.translations[language]?[kind.preset], isNotEmpty);
          expect(L10n.translations[language]?[kind.label], isNotEmpty);
        }
      }
      final a = presets.first;
      final edited = a.prompts
          .change(PromptKind.trend, 'my-trend')
          .change(PromptKind.role, 'my-role')
          .change(PromptKind.combined, 'my-combined');
      await store.save([a.copyWith(prompts: edited), presets.last]);
      final list = await store.load();
      expect(list.last.prompts.overrides, isEmpty);
      final prompts = list.first.copyWith(name: 'new').prompts;
      expect(prompts[PromptKind.role], 'my-role');
      expect(prompts[PromptKind.combined], 'my-combined');
      expect(prompts[PromptKind.trend], 'my-trend');
      final reset = prompts
          .change(PromptKind.trend, prompts.preset(PromptKind.trend))
          .change(PromptKind.role, prompts.preset(PromptKind.role));
      expect(reset[PromptKind.trend], a.prompts[PromptKind.trend]);
      expect(reset[PromptKind.role], a.prompts[PromptKind.role]);
      expect(reset[PromptKind.combined], 'my-combined');
      final restored = reset.change(
        PromptKind.combined,
        reset.preset(PromptKind.combined),
      );
      await store.save([list.first.copyWith(prompts: restored)]);
      expect((await store.load()).single.prompts.toJson(), a.prompts.toJson());
      expect(prompts.change(PromptKind.source, '  ').valid, isFalse);
    },
  );

  test(
    'only the effective stage prompt and role change each request fingerprint',
    () {
      String key(
        AgentPrompts p, {
        bool home = false,
        bool trend = false,
        DateTime? boundary,
      }) => ModelRequest(
        profile,
        events,
        'en',
        boundary,
        trend: trend,
        prompts: p,
        synthesis: home ? combined : null,
      ).fingerprint;
      final role = custom.change(PromptKind.role, 'another role');
      final source = custom.change(PromptKind.source, 'another source');
      final summary = custom.change(PromptKind.combined, 'another summary');
      final trend = custom.change(PromptKind.trend, 'another trend');
      expect(key(trend), key(custom));
      expect(key(trend, home: true), key(custom, home: true));
      for (final boundary in [null, DateTime.utc(2026)]) {
        String review(AgentPrompts p) =>
            key(p, trend: true, boundary: boundary);
        expect(review(trend), isNot(review(custom)));
        expect(review(role), isNot(review(custom)));
        expect(review(source), review(custom));
        expect(review(summary), review(custom));
        expect(review(custom), isNot(key(custom)));
      }
      expect(key(role), isNot(key(custom)));
      expect(key(role, home: true), isNot(key(custom, home: true)));
      expect(key(source), isNot(key(custom)));
      expect(key(source, home: true), key(custom, home: true));
      expect(key(summary), key(custom));
      expect(key(summary, home: true), isNot(key(custom, home: true)));
    },
  );

  test('connection probe, screening, source, combined and review prompts are isolated', () async {
    final bodies = <String>[];
    final client = MockClient((req) async {
      bodies.add(req.body);
      return http.Response(
        jsonEncode({
          'choices': [
            {
              'message': {
                'content': switch (bodies.length) {
                  1 => '[{"text":"OK","id":1}]',
                  2 => '[1]',
                  _ => '[{"text":"Supported finding","ids":[1]}]',
                },
              },
            },
          ],
        }),
        200,
      );
    });
    BriefProvider provider({
      bool home = false,
      bool review = false,
      bool all = false,
    }) => BriefProvider(
      profile.service,
      token: 'token',
      client: client,
      prompts: custom,
      synthesis: home ? combined : null,
      trend: review || all,
      boundary: review ? DateTime.utc(2026) : null,
    );
    expect(await provider().probe(profile), isTrue);
    expect(await provider().screen(profile, events), [1]);
    await provider().summarize(profile, events);
    await provider(home: true).summarize(profile, events);
    await provider(review: true).summarize(profile, events);
    await provider(all: true).summarize(profile, events);
    expect(bodies, hasLength(6));
    expect(bodies[1], contains('earnings power'));
    expect(bodies[2], contains('what changed, why it matters'));
    expect(bodies[3], contains('evidence quality, not vote count'));
    for (final body in bodies.skip(4)) {
      expect(body, contains('strengthened, weakened or reversed'));
      expect(body, contains('No trend from a single event'));
    }
    for (final body in bodies.skip(2)) {
      expect(body, contains('individual investors'));
      expect(body, contains('temporary shocks from lasting effects'));
      expect(body, contains('technology substitution'));
      expect(body, contains('rates, inflation, FX'));
      expect(body, contains('observable metric'));
    }
    expect(bodies[1], contains('unique input ids and no explanations'));
    expect(bodies[1], isNot(contains('short sentences')));
    for (final (i, body) in bodies.indexed.skip(2)) {
      expect(body, contains(i == 3 ? 'At most 4 items' : 'At most 3 items'));
      expect(body, contains('1–2 short sentences'));
      expect(body, contains('one JSON object only'));
      expect(body, contains('Do not browse'));
      expect(body, contains('Cite both sides of comparisons'));
    }
    expect(bodies[4], contains('Contrast the current and previous periods'));
    expect(
      bodies[5],
      isNot(contains('Contrast the current and previous periods')),
    );
    for (final (i, body) in bodies.indexed) {
      expect(body.contains('my-role'), i > 0);
      expect(body.contains('my-trend'), i >= 4);
      expect(body.contains('my-source'), i == 2);
      expect(body.contains('my-combined'), i == 3);
      if (i > 0) expect(body, contains('Never issue buy, sell or hold'));
    }
  });
}
