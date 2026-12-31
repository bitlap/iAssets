import 'dart:io';

import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/previous_macro_defaults.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/core/research_presets.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:assets/ai/storage/research_database.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final presets = researchPresets(L10n.t);
  test(
    'saved presets follow every app language without changing settings',
    () async {
      addTearDown(() => L10n.applyLanguage('zh'));
      L10n.applyLanguage('zh');
      final dir = await Directory.systemTemp.createTemp('agent-locale-');
      addTearDown(() => dir.delete(recursive: true));
      final store = SqliteResearchStore(directory: dir);
      final saved = researchPresets(L10n.t, alerts: true);
      saved[0] = saved.first.copyWith(
        profile: const ModelProfile(
          service: ModelService.openAI,
          model: 'gpt-test',
        ),
        notes: [ResearchNote('笔记', DateTime.utc(2026))],
      );
      await store.save(saved);
      for (final lang in [...L10n.languages.keys, 'zh']) {
        L10n.applyLanguage(lang);
        final agents = await store.load();
        final expected = researchPresets(L10n.t);
        expect(
          agents.map((a) => a.name),
          expected.map((a) => a.name),
          reason: lang,
        );
        expect(
          agents.map((a) => a.plan.description),
          expected.map((a) => a.plan.description),
          reason: lang,
        );
        expect(agents.first.notes.single.text, '笔记');
        expect(agents.first.plan.alerts, isTrue);
        final templates = researchTemplates(agents, L10n.t);
        expect(templates.map((a) => a.name), expected.map((a) => a.name));
        expect(templates.first.profile.model, 'gpt-test');
        expect(templates.first.notes, isEmpty);
      }
    },
  );

  test(
    'custom text is preserved and only offered in its own language',
    () async {
      addTearDown(() => L10n.applyLanguage('zh'));
      L10n.applyLanguage('zh');
      final store = MemoryResearchStore();
      final agents = researchPresets(L10n.t);
      agents[0] = agents.first.copyWith(language: 'zh', name: '我的研究');
      agents[1] = agents[1].copyWith(
        language: 'zh',
        plan: agents[1].plan.copyWith(description: '我的说明'),
      );
      agents.add(ResearchAgent(id: 'custom', name: '芯片跟踪'));
      agents.add(ResearchAgent(id: 'legacy', language: '', name: '美股宏观 2'));
      L10n.applyLanguage('en');
      agents.add(ResearchAgent(id: 'english', name: 'My equities'));
      await store.save(
        agents.map((a) => ResearchAgent.fromJson(a.toJson())).toList(),
      );
      final loaded = await store.load();
      expect(loaded[0].name, '我的研究');
      expect(loaded[0].plan.description, L10n.t('researchMacroDesc'));
      expect(loaded[1].name, L10n.t('exploreCompany'));
      expect(loaded[1].plan.description, '我的说明');
      expect(
        researchTemplates(loaded, L10n.t).map((a) => a.name),
        unorderedEquals(['My equities', L10n.t('exploreAIChips')]),
      );
      L10n.applyLanguage('zh');
      expect(researchTemplates(loaded, L10n.t).map((a) => a.name), [
        '我的研究',
        '公司分析',
        'AI 半导体',
        '芯片跟踪',
        '美股宏观 2',
      ]);
    },
  );

  test(
    'previous macro defaults migrate across languages and numbered copies',
    () async {
      addTearDown(() => L10n.applyLanguage('zh'));
      L10n.applyLanguage('en');
      final dir = await Directory.systemTemp.createTemp('macro-upgrade-');
      addTearDown(() => dir.delete(recursive: true));
      final store = SqliteResearchStore(directory: dir);
      expect(
        previousMacroDescriptions.keys,
        unorderedEquals(L10n.translations.keys),
      );
      final original = researchPresets(L10n.t).first;
      final agents = <ResearchAgent>[];
      for (final entry in L10n.translations.entries) {
        final oldName =
            previousMacroNames[entry.key] ?? entry.value['exploreUSMacro']!;
        final oldDesc = previousMacroDescriptions[entry.key]!;
        final oldRole = '${entry.value["defaultRole"]} $oldDesc';
        agents.add(
          ResearchAgent(
            id: 'copy-${entry.key}',
            name: '$oldName ${agents.length + 2}',
            plan: original.plan.copyWith(description: oldDesc),
            prompts: AgentPrompts(
              template: AgentPreset.macro.id,
              overrides: {PromptKind.role: oldRole},
            ),
          ),
        );
        expect(
          original.prompts.localizedSnapshot(PromptKind.role, oldRole),
          oldRole,
        );
      }
      await store.save(agents);
      final loaded = await store.load();
      for (final (i, agent) in loaded.indexed) {
        expect(agent.name, 'US Macro ${i + 2}');
        expect(agent.plan.description, original.plan.description);
        expect(agent.plan.sources, original.plan.sources);
        expect(agent.prompts.overrides, isEmpty);
        expect(
          agent.analysisPrompts[PromptKind.role],
          contains(original.plan.description),
        );
      }
      await store.save(loaded);
      L10n.applyLanguage('zh');
      expect((await store.load()).first.name, '美国宏观 2');
    },
  );

  test(
    'macro upgrade preserves edited fields, custom roles and unrelated agents',
    () {
      addTearDown(() => L10n.applyLanguage('zh'));
      L10n.applyLanguage('zh');
      final macro = researchPresets(L10n.t).first;
      final old = macro.copyWith(
        name: '美股宏观',
        plan: macro.plan.copyWith(description: '跟踪美联储政策、美国经济增长与通胀。'),
      );
      final custom = old.copyWith(
        name: '我的宏观',
        prompts: old.prompts.change(PromptKind.role, '只关注利率风险'),
      );
      final edited = old.copyWith(plan: old.plan.copyWith(description: '只看债市'));
      final other = old.copyWith(prompts: const AgentPrompts());
      final updated = localizedAgents([
        old,
        ResearchAgent.fromJson(custom.toJson()),
        edited,
        other,
      ]);
      expect(updated.first.name, '美国宏观');
      expect(updated[1].name, custom.name);
      expect(updated[1].plan.description, macro.plan.description);
      expect(updated[1].prompts[PromptKind.role], '只关注利率风险');
      expect(updated[2].name, macro.name);
      expect(updated[2].plan.description, '只看债市');
      expect(
        updated[2].analysisPrompts[PromptKind.role],
        isNot(contains(macro.plan.description)),
      );
      expect(updated.last, same(other));
    },
  );

  test('templates have independent stock contexts', () {
    expect(presets.every((p) => p.plan.description.isNotEmpty), isTrue);
    expect(presets.first.plan.stocks, isEmpty);
    expect(presets[1].plan.stocks.map((s) => s.code), contains('KO'));
    expect(presets.last.plan.stocks.map((s) => s.code), contains('NVDA'));
  });

  test(
    'each category starts with 12 feeds, separate from subscriptions',
    () async {
      final dir = await Directory.systemTemp.createTemp('feed-starters-');
      addTearDown(() => dir.delete(recursive: true));
      final store = SqliteResearchStore(directory: dir);
      final library = await store.loadLibrary(presets);
      expect(library.values.map((f) => f.address).toSet(), hasLength(192));
      for (final b in ResearchBranch.values) {
        expect(
          library.values.where((f) => f.branch == b),
          hasLength(12),
          reason: b.name,
        );
      }
      validateLibrary(presets, library);
      expect(presets.expand((a) => a.plan.sources), hasLength(8));
      expect(presets.every((a) => a.webResearch), isTrue);
      final removed = library.keys.last;
      library.remove(removed);
      await store.save(presets, library: library);
      expect(await store.loadLibrary(presets), library);
      expect((await store.load()).every((agent) => agent.webResearch), isTrue);
    },
  );

  test('upgrade extends the library once without changing agent preferences or restoring deleted starters', () async {
    final dir = await Directory.systemTemp.createTemp('old-feeds-');
    addTearDown(() => dir.delete(recursive: true));
    final store = SqliteResearchStore(directory: dir);
    final original = presets.first.copyWith(webResearch: false);
    final previous = initialLibrary([original]);
    final removed = previous.keys.last;
    previous.remove(removed);
    const user = (
      branch: ResearchBranch.tech,
      address: 'https://example.org/feed',
      purpose: 'custom',
    );
    previous['user-1'] = user;
    await store.save([original], library: previous);
    await ResearchDatabase(dir).run(
      (db) => db.execute(
        "DELETE FROM settings WHERE key LIKE 'library-starters-%'",
      ),
    );
    final agents = await store.load();
    final upgraded = await store.loadLibrary(agents);
    expect(upgraded, hasLength(192));
    expect(upgraded[removed], isNull);
    expect(upgraded['user-1'], user);
    expect((await store.load()).single.toJson(), original.toJson());
    expect(await store.loadLibrary(agents), upgraded);
  });

  test('global source changes reach linked researchers only and persist without any agents', () async {
    final dir = await Directory.systemTemp.createTemp('library-');
    addTearDown(() => dir.delete(recursive: true));
    final store = SqliteResearchStore(directory: dir);
    final macro = presets.first;
    final agents = [
      ...presets,
      ResearchAgent(id: 'extra', name: 'extra', plan: macro.plan),
    ];
    final initial = await store.loadLibrary(agents);
    final first = sourceKey(macro.plan.sources.first);
    const changed = (
      branch: ResearchBranch.macro,
      address: 'https://example.org/changed',
      purpose: 'new',
    );
    const spare = (
      branch: ResearchBranch.macro,
      address: 'https://example.org/spare',
      purpose: 'spare',
    );
    final library = {...initial, first: changed, 'unused': spare}
      ..remove(sourceKey(macro.plan.sources.last));
    final updated = rebindSources(agents, initial, library);
    await store.save(updated, library: library);
    final restored = await store.load();
    expect(restored.first.plan.sources, [changed]);
    expect(restored.last.plan.sources, [changed]);
    expect(restored[1].plan.toJson(), presets[1].plan.toJson());
    expect(resolveTemplate(macro, library).plan.sources, [changed]);
    expect(restored.any((a) => a.plan.sources.contains(spare)), isFalse);
    await expectLater(
      store.save(agents, library: library),
      throwsFormatException,
    );
    expect((await store.load()).first.plan.sources, [changed]);
    await store.save([], library: library);
    expect(await store.loadLibrary([]), library);
    await store.save([], library: {});
    expect(await store.loadLibrary([]), isEmpty);
  });

  test('same feed, different stocks: archive, watch, alerts and timeline agree after restart', () async {
    final dir = await Directory.systemTemp.createTemp('stock-filter-');
    addTearDown(() => dir.delete(recursive: true));
    final now = DateTime.now();
    final feed = presets.last.plan.sources.last;
    final origin = FeedSource(feed.address, feed.branch).id;
    ResearchAgent make(String id, List<ResearchStock> stocks) => ResearchAgent(
      id: id,
      name: id,
      plan: ResearchPlan(subscriptions: [feed], alerts: true, stocks: stocks),
    );
    final a = make('a', presets.last.plan.stocks),
        b = make('b', presets[1].plan.stocks),
        all = make('all', []);
    PublicEvidence news(int n, String title) => (
      id: 'story$n',
      version: 1,
      branch: feed.branch,
      publishedAt: now,
      source: Uri.parse('https://example.org/$n'),
      fact: title,
    );
    final batch = [
      news(1, 'New GPU'),
      news(2, 'GPU market growth'),
      news(3, 'NVDA revenue'),
    ];
    final archive = ResearchDesk(directory: dir).archive;
    final time = now.millisecondsSinceEpoch;
    for (final agent in [a, b, all]) {
      await archive.follow(agent.id, 'GPU', 0);
      await archive.ingest(agent, origin, [], {}, time - 1000);
      final result = await archive.ingest(agent, origin, batch, {
        'story1': 'NVIDIA update',
      }, time);
      expect(result.stories, isNotEmpty);
      const count = 3;
      final review = await archive.review(agent);
      expect(review.current, count);
      expect(review.tracking.single.unread, 2);
      expect((await archive.review(agent, query: 'GPU')).current, 2);
      final restored = await archive.load();
      expect(restored[agent.id]!.visible(agent), hasLength(count));
    }
  });
}
