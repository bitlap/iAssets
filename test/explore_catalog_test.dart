import 'dart:io';

import 'package:assets/ai/feeds/feed_catalog.dart';
import 'package:assets/ai/feeds/feed_rights.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/core/research_presets.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/utils/market_util.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_menu_selection.dart';
import 'package:assets/widgets/explore/explore_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Finder _categoryOption(String label) => find.ancestor(
  of: find.textContaining('$label · '),
  matching: find.byType(PopupMenuItem<int>),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('directory covers each supported market and has 100 distinct feeds per audit group', () async {
    final items = await CatalogFeed.load();
    final urls = items.map((i) => i.source.address).toSet();
    expect(urls, hasLength(items.length));
    expect(urls.length, greaterThan(700), reason: 'Pro source count');
    expect(
      items.expand((i) => i.markets).toSet(),
      MarketUtil.searchMarkets.toSet(),
    );
    expect(
      ResearchPlan(subscriptions: items.map((i) => i.source).toList())
          .validData,
      isTrue,
    );
    expect(researchPresets((key) => key), hasLength(3));
    for (final category in ResearchBranch.values) {
      expect(
        items.where((i) => i.source.branch == category).length,
        greaterThanOrEqualTo(30),
        reason: category.name,
      );
    }
    for (final b in ['company', 'industry', 'macro']) {
      expect(
        items.where((i) => i.auditGroup == b).length,
        greaterThanOrEqualTo(100),
      );
    }
    for (final i in items) {
      expect(i.source.purpose.length, inInclusiveRange(1, 48));
    }
    final evidence = File('docs/ai-explore/feed-check.tsv')
        .readAsLinesSync()
        .skip(1);
    final remaining = {for (final i in items) i.source.address: i.auditGroup};
    for (final row in evidence) {
      final columns = row.split('\t');
      expect(columns, hasLength(4));
      expect(remaining.remove(columns[1]), columns[0], reason: columns[1]);
      expect(int.parse(columns[2]), greaterThan(0));
      expect(DateTime.tryParse(columns[3]), isNotNull);
    }
    expect(remaining, isEmpty);
    for (final f in initialLibrary([]).values) {
      expect(
        items.singleWhere((i) => i.source.address == f.address).source.branch,
        f.branch,
      );
    }
  });
  test('every preset has a review decision and explicit restrictions stay excluded', () async {
    final items = await CatalogFeed.load();
    final pending = {for (final i in items) i.source.address: i.auditGroup};
    final seen = <String>{};
    final ledger = File('docs/ai-explore/feed-rights.tsv')
        .readAsLinesSync()
        .skip(1);
    for (final row in ledger) {
      final fields = row.split('\t');
      expect(fields, hasLength(7));
      final url = fields[1];
      expect(seen.add(url), isTrue, reason: url);
      expect(DateTime.tryParse(fields[4]), isNotNull);
      expect(fields[5], startsWith('https://'));
      if (fields[2] == 'restricted') {
        expect(
          fields[3],
          isIn([
            'personal-or-noncommercial',
            'commercial',
            'ai',
            'commercial+ai',
            'redistribution',
          ]),
        );
        expect(pending.containsKey(url), isFalse);
        continue;
      }
      expect(pending.remove(url), fields[0], reason: url);
      if (fields[2] == 'restored') {
        expect(
          fields[3],
          isIn(['no-grant', 'notice-only', 'unverified', 'review']),
        );
        expect(fields[6], '-');
        continue;
      }
      expect(fields[2], isIn(['add', 'retain']));
      final publisher = FeedRights.forFeed(Uri.parse(url))!;
      expect(fields[3], publisher.name);
      expect(fields[6], publisher.terms);
    }
    expect(pending, isEmpty);
  });

  test('restored catalog sources store only headlines', () async {
    const url = 'https://www.bis.org/doclist/all_pressrels.rss';
    expect(await CatalogFeed.contains(url), isTrue);
    expect(await CatalogFeed.contains('https://example.org/private'), isFalse);
    final feed = FeedSource(url, ResearchBranch.macro);
    const rss =
        '<rss><channel><item><title>Release</title><link>https://www.bis.org/a</link>'
        '<pubDate>Mon, 10 Feb 2025 10:00:00 GMT</pubDate><description>Body</description></item></channel></rss>';
    expect(feed.parse(rss, catalog: true).single.fact, 'Release');
    expect(feed.excerpts, isEmpty);
  });

  test('publisher scope excludes excerpts, third parties and rights overrides', () {
    const url = 'https://www.gov.uk/cma-cases.atom?keywords=Apple';
    expect(ResearchPlan.accepts(url), isTrue);
    expect(ResearchPlan.accepts('$url&api_key=test'), isFalse);
    expect(FeedRights.ogl.permitsHeadline('Board appoints Jane Doe'), isFalse);
    expect(FeedRights.ogl.permitsHeadline('Investment report'), isTrue);
    final feed = FeedSource(url, ResearchBranch.company);
    const entry =
        '<entry><title>Regulatory update</title><link href="/case"/>'
        '<updated>2025-10-01T00:00:00Z</updated><summary>Detail</summary></entry>';
    final restricted = entry.replaceFirst(
      '<entry>',
      '<entry><rights>Reserved</rights>',
    );
    final external = entry.replaceFirst('/case', 'https://example.com/case');
    expect(feed.parse('<feed>$entry$restricted$external</feed>'), hasLength(1));
    expect(feed.excerpts, isEmpty);
    expect(
      () => feed.parse('<feed><rights>Reserved</rights>$entry</feed>'),
      throwsFormatException,
    );
  });

  testWidgets(
    'large libraries group saved and unlinked choices without building 180 rows',
    (t) async {
      L10n.applyLanguage('zh');
      final catalog = (await t.runAsync(CatalogFeed.load))!;
      final library = {
        for (final item in catalog.where((c) => c.starter))
          sourceKey(item.source): item.source,
      };
      final store = MemoryResearchStore();
      final agent = ResearchAgent(id: 'sample', name: 'Test');
      await store.save([agent], library: library);
      await t.pumpWidget(MaterialApp(home: ExplorePage(store: store)));
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      final group = find.byKey(const ValueKey('library-category-company'));
      await tap(find.byKey(const ValueKey('explore-settings')));
      await tap(find.text('资讯源'));
      expect(find.byType(ExpansionTile), findsNothing);
      await tap(group);
      expect(find.byType(ExpansionTile), findsNWidgets(12));
      await tap(group);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(find.byKey(const ValueKey('agent-settings')));
      await tap(find.byKey(const ValueKey('agent-sources')));
      expect(find.text('Airbus'), findsNothing);
      await tap(group);
      expect(find.text('Airbus'), findsOneWidget);
      final choices = find.byType(ChoiceChip);
      for (int i = 0; i < 5; i++) {
        await tap(choices.at(i));
      }
      expect(find.text('5 / 5'), findsOneWidget);
      expect(t.widget<ChoiceChip>(choices.at(5)).onSelected, isNull);
      final catalogButton = find.byKey(const ValueKey('feed-catalog'));
      expect(t.widget<TextButton>(catalogButton).onPressed, isNull);
      await tap(choices.first);
      expect(find.text('4 / 5'), findsOneWidget);
      expect(t.widget<ChoiceChip>(choices.at(5)).onSelected, isNotNull);
      expect(t.widget<TextButton>(catalogButton).onPressed, isNotNull);
    },
  );

  testWidgets(
    'agent can select other categories without changing the library before save',
    (t) async {
      await t.runAsync(CatalogFeed.load);
      L10n.applyLanguage('zh');
      final store = MemoryResearchStore();
      await store.save(researchPresets(L10n.t));
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(store: store),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap(find.text('智能体设置'));
      await tap(find.byKey(const ValueKey('agent-sources')));
      expect(find.text('公司行动 · 108'), findsNothing);
      expect(find.text('推荐资讯源'), findsNothing);
      expect(find.text('CMA · Apple'), findsNothing);
      expect(
        t.getTopLeft(find.text('Federal Reserve')).dy,
        lessThan(t.getTopLeft(find.text('其他已入库')).dy),
      );
      await tap(find.byKey(const ValueKey('library-category-competition')));
      await tap(find.text('CMA · Apple'));
      expect(find.text('CMA · Apple'), findsOneWidget);
      await tap(find.byKey(const ValueKey('feed-catalog')));
      await tap(find.byKey(const ValueKey('feed-category')));
      await tap(_categoryOption('并购与竞争'));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('feed-category')),
          matching: find.textContaining('并购与竞争 · '),
        ),
        findsOneWidget,
      );
      expect(find.text('CMA · open mergers'), findsOneWidget);
      expect(find.textContaining('未入库 · 并购与竞争'), findsWidgets);
      await t.enterText(find.byKey(const ValueKey('feed-search')), 'Apple');
      await t.pumpAndSettle();
      expect(find.textContaining('已入库 · 并购与竞争'), findsOneWidget);
      expect(find.text('已关联'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('feed-search')), 'mergers');
      await t.pumpAndSettle();
      await tap(find.text('CMA · mergers'));
      await tap(find.byKey(const ValueKey('add-directory-feeds')));
      expect(
        t
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'CMA · Apple'))
            .selected,
        isTrue,
      );
      expect(
        (await store.loadLibrary(await store.load())).values
            .any((f) => f.purpose == 'CMA · mergers'),
        isFalse,
      );
      await tap(find.byKey(const ValueKey('feed-catalog')));
      await tap(find.byKey(const ValueKey('feed-category')));
      await tap(_categoryOption('公司行动'));
      await tap(find.text('Airbus'));
      await tap(find.byKey(const ValueKey('add-directory-feeds')));
      final chip = find.widgetWithText(ChoiceChip, 'Airbus');
      expect(t.widget<ChoiceChip>(chip).selected, isTrue);
      await tap(chip);
      expect(chip, findsNothing);
      expect(
        (await store.loadLibrary(await store.load())).values
            .where((f) => f.purpose == 'Airbus'),
        isEmpty,
      );
    },
  );

  testWidgets(
    'catalog selection stays local, does not subscribe, and is searchable',
    (t) async {
      await t.runAsync(CatalogFeed.load);
      L10n.applyLanguage('zh');
      final store = MemoryResearchStore();
      await store.save([]);
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(store: store),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('explore-settings')));
      await tap(find.text('资讯源'));
      expect(find.text('已入库'), findsOneWidget);
      expect(find.text('备注 · Federal Reserve'), findsOneWidget);
      expect(find.text('公司行动 · 108'), findsNothing);
      expect(find.text('预置资讯源'), findsOneWidget);
      await tap(find.byKey(const ValueKey('feed-catalog')));
      final search = find.byKey(const ValueKey('feed-search'));
      final category = find.byKey(const ValueKey('feed-category'));
      await t.binding.setSurfaceSize(const Size(320, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpAndSettle();
      await tap(category);
      final field = t.getRect(category);
      final menu = t.getRect(_categoryOption('全部'));
      expect(menu.left, closeTo(field.left, 1));
      expect(menu.width, closeTo(field.width, 1));
      await tap(_categoryOption('AI 与半导体'));
      expect(find.text('Airbus'), findsNothing);
      expect(find.text('DSIT · NVIDIA'), findsWidgets);
      await tap(category);
      await tap(_categoryOption('全部'));
      await t.enterText(search, 'DBT Samsung');
      await t.pumpAndSettle();
      await tap(find.text('DBT · Samsung'));
      final market = find.byKey(const ValueKey('feed-market'));
      expect(t.getRect(market).top, closeTo(t.getRect(category).top, .5));
      expect(t.getRect(search).bottom, lessThan(t.getRect(market).top));
      await tap(market);
      final nasdaq = MarketUtil.marketLabel(MarketUtil.exchangeNASDAQ);
      await tap(find.widgetWithText(PopupMenuItem<int>, nasdaq));
      expect(t.widget<TextField>(search).controller!.text, 'DBT Samsung');
      await tap(market);
      expect(
        t
            .widget<AppMenuSelection>(
              find.widgetWithText(AppMenuSelection, nasdaq),
            )
            .selected,
        isTrue,
      );
      await tap(
        find.widgetWithText(PopupMenuItem<int>, L10n.t('dividendAllMarkets')),
      );
      await t.enterText(search, 'Apple');
      await t.pumpAndSettle();
      expect(find.text('已入库'), findsWidgets);
      await tap(find.byKey(const ValueKey('add-directory-feeds')));
      await t.scrollUntilVisible(
        find.text('保存'),
        350,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(find.text('保存'));
      final agents = await store.load();
      final library = await store.loadLibrary(agents);
      expect(
        library.values.where((f) => f.purpose == 'DBT · Samsung'),
        hasLength(1),
      );
      expect(
        agents
            .expand((a) => a.plan.sources)
            .where((f) => f.purpose == 'DBT · Samsung'),
        isEmpty,
      );
      expect(t.takeException(), isNull);
    },
  );
}
