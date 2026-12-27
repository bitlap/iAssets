import 'dart:io';

import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/core/research_presets.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final presets = researchPresets(L10n.t);
  test('templates have independent stock contexts', () {
    expect(presets.every((p) => p.plan.description.isNotEmpty), isTrue);
    expect(presets.first.plan.stocks, isEmpty);
    expect(presets[1].plan.stocks.map((s) => s.code), contains('KO'));
    expect(presets.last.plan.stocks.map((s) => s.code), contains('NVDA'));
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
      await archive.ingest(agent, origin, [], {}, time - 1000, 0);
      final result = await archive.ingest(
        agent,
        origin,
        batch,
        {'story1': 'NVIDIA update'},
        time,
        0,
      );
      expect(result.alert, isTrue);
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
