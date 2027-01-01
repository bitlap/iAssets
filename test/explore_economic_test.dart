import 'dart:io';

import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/core/research_presets.dart';
import 'package:assets/ai/feeds/feed_rights.dart';
import 'package:assets/ai/feeds/official_data.dart';
import 'package:assets/ai/feeds/market_data.dart';
import 'package:assets/ai/feeds/feed_catalog.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/feeds/starter_agents.dart';
import 'package:assets/ai/feeds/sec_filings.dart';
import 'package:assets/ai/storage/research_database.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'opt-in US themes resolve real filings and catalog links locally',
    () async {
      addTearDown(() => L10n.applyLanguage('zh'));
      final templates = await agentTemplates();
      expect(templates, hasLength(21));
      final macro = templates
          .where((a) => AgentPreset.byId(a.id)!.category == AgentCategory.macro)
          .toList();
      expect(macro.map((a) => a.id).toSet(), hasLength(11));
      expect(macro.map((a) => a.plan.description).toSet(), hasLength(11));
      expect(
        macro.expand((a) => a.plan.sources).map((f) => f.branch).toSet().length,
        greaterThan(3),
      );
      expect(
        (await starterAgents()).where(
          (a) => AgentPreset.byId(a.id)!.category == AgentCategory.macro,
        ),
        hasLength(5),
      );
      final library = {
        for (final item in await CatalogFeed.load())
          if (item.starter) sourceKey(item.source): item.source,
      };
      final counts = {
        AgentPreset.liquidity: 5,
        AgentPreset.institutions: 4,
        AgentPreset.oil: 5,
        AgentPreset.rates: 5,
        AgentPreset.credit: 5,
        AgentPreset.jobs: 5,
        AgentPreset.inflation: 5,
        AgentPreset.growth: 5,
        AgentPreset.treasuries: 5,
        AgentPreset.trade: 5,
        AgentPreset.dollar: 5,
        AgentPreset.banks: 5,
        AgentPreset.energy: 5,
        AgentPreset.industrials: 5,
        AgentPreset.etfs: 5,
      };
      for (final entry in counts.entries) {
        final preset = entry.key;
        final agent = templates.singleWhere((a) => a.id == preset.id);
        final plan = sectorTemplate(agent, library).plan;
        expect(plan.valid, isTrue);
        expect(
          plan.sources.map((f) => f.address).toSet(),
          hasLength(entry.value),
          reason: preset.id,
        );
        expect(plan.stocks.map((s) => s.code), preset.codes);
        expect(
          plan.sources.where((s) => SecFilings.matches(Uri.parse(s.address))),
          hasLength(preset.codes.length),
        );
        expect(plan.sources.any((s) => s.address.contains('gdelt')), isFalse);
        for (final lang in L10n.languages.keys) {
          L10n.applyLanguage(lang);
          final translated = localizedAgents([agent]).single;
          expect(translated.name, L10n.t(preset.nameKey));
          expect(
            translated.analysisPrompts[PromptKind.role],
            contains(L10n.t(preset.descriptionKey)),
          );
        }
      }
      expect(library, hasLength(192));
      expect(await starterAgents(), hasLength(5));
    },
  );

  test('labor source matches both agency and indicator searches', () async {
    final dol = (await CatalogFeed.load()).singleWhere(
      (f) => f.source.address == FeedRights.dolReleases,
    );
    for (final term in ['劳工部', '初请失业金', 'jobless claims', 'dol']) {
      expect(dol.matches('', term.split(' ')), isTrue);
    }
  });
  const claims = 'Unemployment Insurance Weekly Claims Report';
  String item(String url, {String title = claims}) =>
      '''
  <item><title>$title</title><link>$url</link>
  <description>Initial claims were &lt;b&gt;181,000&lt;/b&gt;.</description>
  <pubDate>Wed, 23 Dec 26 12:00:00 +0000</pubDate></item>''';
  String rss(String items) => '<rss><channel>$items</channel></rss>';
  const release = 'http://www.dol.gov/newsroom/releases/eta/eta20261223';
  test('only official DOL weekly releases retain a clean RSS excerpt', () {
    final feed = FeedSource(FeedRights.dolReleases, ResearchBranch.economic);
    final events = feed.parse(
      rss(
        [
          item(release),
          item('$release-1', title: 'Department announcement'),
          item('http://www.dol.gov/other'),
          item('http://www.dol.gov.evil.test/newsroom/releases/eta/test'),
          item('http://user@www.dol.gov/newsroom/releases/eta/test'),
          item('http://www.dol.gov:8888/newsroom/releases/eta/test'),
        ].join(),
      ),
      catalog: true,
    );
    expect(events, hasLength(2));
    expect(events.first.source.scheme, 'https');
    expect(events.first.publishedAt.toUtc(), DateTime.utc(2026, 12, 23, 12));
    expect(feed.excerpts, {events.first.id: 'Initial claims were 181,000.'});
    expect(
      () => FeedSource(
        'https://www.dol.gov/other.xml',
        ResearchBranch.economic,
      ).parse(rss(item(release))),
      throwsFormatException,
    );
  });
  test(
    'Fed release IDs remain distinct without allowing arbitrary fragments',
    () {
      const base = 'http://www.federalreserve.gov/feeds/H15.html';
      final feed = FeedSource(
        'https://www.federalreserve.gov/feeds/h15.xml',
        ResearchBranch.economic,
      );
      final events = feed.parse(
        rss(
          [
            item('$base#1'),
            item('$base#2'),
            item('$base#token'),
            item('http://www.federalreserve.gov/feeds/H8.html#1'),
          ].join(),
        ),
        catalog: true,
      );
      expect(events.map((e) => e.source.fragment), ['1', '2']);
      expect(events.map((e) => e.id).toSet(), hasLength(2));
      expect(ResearchPlan.accepts(events.first.source.toString()), isFalse);
      expect(feed.excerpts, isEmpty);
    },
  );
  test('US data is seeded once and defaults follow the app language', () async {
    addTearDown(() => L10n.applyLanguage('zh'));
    L10n.applyLanguage('zh');
    expect(await starterAgents(), hasLength(5));
    final agents = await starterAgents();
    final agent = agents.singleWhere((a) => a.id == AgentPreset.economic.id);
    expect(agent.plan.sources.map((f) => f.address), [
      OfficialData.cpi,
      OfficialData.payroll,
      OfficialData.jobless,
      MarketData.gdp,
      FeedRights.dolReleases,
    ]);
    final template = (await agentTemplates()).singleWhere(
      (a) => a.id == agent.id,
    );
    expect(agent.plan.sources, template.plan.sources);
    expect(agent.plan.sources, hasLength(5));
    expect(
      agent.plan.sources.map((f) => f.address),
      contains(FeedRights.dolReleases),
    );
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      final current = localizedAgents([agent]).single;
      expect(current.name, L10n.t('exploreUSEconomic'));
      expect(current.plan.description, L10n.t('researchEconomicDesc'));
      expect(
        current.prompts.preset(PromptKind.role),
        contains(current.plan.description),
      );
      expect(current.plan.sources, agent.plan.sources);
    }
  });
  test(
    'v1 upgrade adds only new URLs once, including across categories',
    () async {
      final dir = await Directory.systemTemp.createTemp('economic-test-');
      addTearDown(() => dir.delete(recursive: true));
      final store = SqliteResearchStore(directory: dir);
      const user = (
        branch: ResearchBranch.jobs,
        address: FeedRights.dolReleases,
        purpose: 'My own name',
      );
      await store.save([], library: {'custom': user});
      await ResearchDatabase(dir).run(
        (db) => db.execute(
          "UPDATE settings SET key='library-starters-v1' WHERE key='library-starters-v2'",
        ),
      );
      final library = await store.loadLibrary([]);
      expect(library, hasLength(12));
      expect(library['custom'], user);
      final template = (await agentTemplates()).singleWhere(
        (a) => a.id == AgentPreset.economic.id,
      );
      expect(sectorTemplate(template, library).plan.sources, contains(user));
      expect(
        library.values.where((f) => f.branch == ResearchBranch.economic),
        hasLength(11),
      );
      await store.save([], library: {});
      expect(await store.loadLibrary([]), isEmpty);
    },
  );
}
