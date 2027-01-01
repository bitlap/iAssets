import 'dart:io';

import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/core/research_presets.dart';
import 'package:assets/ai/feeds/starter_agents.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final feeds = <FeedSpec>[
    for (int i = 0; i < 6; i++)
      (
        branch: ResearchBranch.company,
        address: 'https://example.org/$i',
        purpose: 'feed $i',
      ),
  ];
  final stocks = [
    for (int i = 0; i < 11; i++) ResearchStock('id$i', 'S$i', 'Stock $i'),
  ];
  test('agent limits are independent of global library capacity', () {
    final ok = ResearchPlan(
      subscriptions: feeds.take(5).toList(),
      stocks: stocks.take(10).toList(),
    );
    expect(ok.valid, isTrue);
    expect(ResearchPlan(subscriptions: feeds).valid, isFalse);
    expect(ResearchPlan(stocks: stocks).valid, isFalse);
    expect(
      () => ResearchAgent(
        id: 'tooMany',
        name: 'invalid',
        plan: ResearchPlan(subscriptions: feeds),
      ),
      throwsFormatException,
    );
    validateLibrary(
      [ResearchAgent(id: 'ok', name: 'ok', plan: ok)],
      {for (final f in feeds) sourceKey(f): f},
    );
  });
  test('older selections survive round trips, copies and active jobs respect limits', () async {
    final root = await Directory.systemTemp.createTemp('research-limits');
    addTearDown(() => root.delete(recursive: true));
    final store = SqliteResearchStore(directory: root);
    final previous = ResearchAgent(id: 'old', name: 'old');
    final legacy = ResearchAgent.fromJson({
      ...previous.toJson(),
      'combinedSourceLimit': 10,
      'plan': ResearchPlan(subscriptions: feeds, stocks: stocks).toJson(),
    });
    await store.save(
      [legacy],
      library: {for (final f in feeds) sourceKey(f): f},
    );
    final loaded = (await store.load()).single;
    expect(loaded.plan.savedSources, hasLength(6));
    expect(loaded.plan.savedStocks, hasLength(11));
    expect(loaded.plan.sources, feeds.take(5));
    expect(
      loaded.plan.stocks.map((s) => s.id),
      stocks.take(10).map((s) => s.id),
    );
    expect(loaded.combinedSourceLimit, 5);
    final copy = researchTemplates([loaded], (k) => k).single;
    expect(copy.plan.savedSources, hasLength(5));
    expect(copy.plan.savedStocks, hasLength(10));
    await store.save([loaded.copyWith(name: 'renamed')]);
    expect((await store.load()).single.plan.savedSources, hasLength(6));
  });
  test(
    'all starter and optional templates fit without truncation on save',
    () async {
      for (final a in [...await starterAgents(), ...await agentTemplates()]) {
        expect(a.plan.withinLimits, isTrue, reason: a.id);
        expect(a.plan.sources, isNotEmpty, reason: a.id);
      }
    },
  );
}
