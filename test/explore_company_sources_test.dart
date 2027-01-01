import 'dart:convert';

import 'package:assets/ai/feeds/company_agents.dart';

import 'dart:io';

import 'package:assets/ai/feeds/company_search.dart';
import 'package:assets/ai/feeds/company_sources.dart';
import 'package:assets/ai/feeds/feed_catalog.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/explore/explore_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:assets/widgets/common/empty_state_widget.dart';
import 'package:assets/widgets/common/app_action_button.dart';
import 'package:material_ui/material_ui.dart';

class _ReadyStore extends MemoryResearchStore {
  @override
  Future<bool> isModelReady(ModelProfile model) async =>
      model.model == 'gpt-test';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CompanySources index;
  setUpAll(() async {
    index = await CompanySources.load();
    L10n.applyLanguage('zh');
  });

  test('同股优先单股智能体，同级优先当前，再按列表顺序，不跨市场匹配', () {
    const stock = ResearchStock('NASDAQ.MSFT', 'MSFT', 'Microsoft');
    const linked = ResearchStock('105.MSFT', 'MSFT', '微软');
    const other = ResearchStock('LSE.MSFT', 'MSFT', 'Microsoft');
    ResearchAgent agent(String id, List<ResearchStock> stocks) => ResearchAgent(
      id: id,
      name: id,
      plan: ResearchPlan(stocks: stocks),
    );
    final agents = [
      agent('group', [linked, other]),
      agent('first', [linked]),
      agent('second', [linked]),
    ];
    expect(CompanyAgent.linkedIndex(agents, stock, 0), 1);
    expect(CompanyAgent.linkedIndex(agents, stock, 2), 2);
    expect(CompanyAgent.linkedIndex([agents.first], stock, 0), 0);
    expect(CompanyAgent.linkedIndex([agents.last], other, 0), -1);
  });

  testWidgets('已关联股票直接显示对应智能体报告，重复打开不进入编辑页', (tester) async {
    final key = GlobalKey<ExplorePageState>();
    await tester.pumpWidget(
      MaterialApp(home: ExplorePage.preview(key: key, home: true)),
    );
    await tester.pumpAndSettle();
    for (final code in ['MSFT', 'NVDA', 'NVDA']) {
      final opened = await key.currentState!.openStock(
        ResearchStock('NASDAQ.$code', code, code),
        code,
        () => true,
      );
      await tester.pumpAndSettle();
      expect(opened, isTrue);
      expect(find.text(L10n.t('agentName')), findsNothing);
      expect(
        find.textContaining(
          L10n.t(code == 'MSFT' ? 'demoCompanySales' : 'demoChipOrders'),
        ),
        findsWidgets,
      );
    }
  });

  test(
    'stock shortcut resolves a company template without changing the library',
    () async {
      final library = <String, FeedSpec>{};
      const stock = ResearchStock('NASDAQ.MSFT', 'MSFT', 'Microsoft');
      final result = await CompanyAgent.forStock(stock, '微软', library);
      expect(result.prompts.template, 'us.MSFT');
      expect(result.plan.stocks.single, same(stock));
      expect(result.plan.description, contains('Azure'));
      expect(result.plan.sources, isNotEmpty);
      expect(result.plan.withinLimits, isTrue);
      expect(library, isEmpty);
      const other = ResearchStock('116.00700', '00700', 'Tencent');
      final fallback = await CompanyAgent.forStock(other, '腾讯控股', library);
      expect(fallback.name, '腾讯控股');
      expect(fallback.prompts.template, AgentPreset.company.id);
      expect(fallback.plan.stocks.single, same(other));
      expect(fallback.plan.withinLimits, isTrue);
      expect(library, isEmpty);
    },
  );

  test('an existing newsroom RSS remains linked after the switch to Atom', () {
    final stock = ResearchStock(
      '177.373220',
      '373220',
      'LG Energy Solution',
      '',
    );
    final current = index.suggest([stock], {}).first.feed;
    expect(current.address, 'https://news.lgensol.com/feed/atom/');
    final saved = (
      branch: current.branch,
      address: 'https://news.lgensol.com/feed/',
      purpose: 'My subscription',
    );
    final match = index.suggest([stock], {'old': saved}).first;
    expect(match.feed, saved);
    expect(match.inLibrary, isTrue);
    expect(
      index.suggest([stock], {}, exclude: {saved.address}).map((m) => m.kind),
      isNot(contains(MatchKind.issuer)),
    );
  });

  test(
    'each market has at least 100 distinct companies with actionable feeds',
    () async {
      final rows = jsonDecode(
        File('assets/explore/companies.json').readAsStringSync(),
      ) as Json;
      final directory = await CatalogFeed.load();
      final byName = {for (final i in directory) i.source.purpose: i.source};
      expect(byName.length, directory.length);
      const ids = {
        'US': '105',
        'HK': '116',
        'JP': '176',
        'KR': '177',
        'UK': '155',
        'CN': '1',
      };
      for (final region in ids.keys) {
        final queries = <String>{};
        for (final key in rows.keys.where(
          (key) => key.startsWith('$region:'),
        )) {
          final row = rows[key] as Json;
          final code = key.split(':').last;
          final prefix = region == 'CN' && !code.startsWith('6')
              ? '0'
              : ids[region];
          final stock = ResearchStock(
            '$prefix.$code',
            code,
            'private name',
            'private alias',
          );
          final matches = index.suggest([stock], {});
          expect(
            matches.map((m) => m.kind),
            containsAll([
              MatchKind.search,
              MatchKind.industry,
              MatchKind.market,
            ]),
            reason: key,
          );
          expect(matches.last.kind, MatchKind.search);
          if (region == 'US') {
            final filing = matches.singleWhere(
              (m) => m.kind == MatchKind.filing,
            );
            final url = Uri.parse(filing.feed.address);
            expect(url.host, 'www.sec.gov');
            expect(
              matches.any((m) => m.kind == MatchKind.facts),
              row['noUsdFacts'] != true,
              reason: key,
            );
            expect(url.queryParameters['CIK'], row['cik']);
            expect(filing.publisherLabel, 'sourceRegulator');
            expect(
              matches.first.kind,
              row['issuer'] == null ? MatchKind.filing : MatchKind.issuer,
            );
          }
          final picks = matches.map((m) => m.feed).toList();
          expect(
            ResearchPlan(subscriptions: picks).validData,
            isTrue,
            reason: key,
          );
          expect(picks.map((f) => f.address).toSet(), hasLength(picks.length));
          final query = matches
              .singleWhere((m) => m.kind == MatchKind.search)
              .feed;
          expect(
            Uri.parse(query.address).queryParameters['query'],
            '"${row['query']}"',
          );
          expect(query.address, isNot(contains('private')));
          expect(queries.add(query.address), isTrue, reason: key);
          for (final m in matches.where(
            (m) =>
                m.kind != MatchKind.search &&
                m.kind != MatchKind.filing &&
                m.kind != MatchKind.facts &&
                m.kind != MatchKind.ownership,
          )) {
            expect(byName[m.feed.purpose], m.feed);
          }
          for (final kind in ['issuer', 'topic']) {
            for (final name in row[kind] ?? []) {
              expect(picks, contains(byName[name]), reason: key);
            }
          }
        }
        expect(queries.length, greaterThanOrEqualTo(100));
      }
    },
  );

  test(
    'published membership snapshot resolves in rank order without omissions',
    () {
      final rows = jsonDecode(
        File('assets/explore/companies.json').readAsStringSync(),
      ) as Json;
      final members = <String, Set<String>>{};
      for (final line in File(
        'docs/ai-explore/market-coverage.tsv',
      ).readAsLinesSync().skip(1)) {
        final fields = line.split('\t');
        expect(fields, hasLength(8));
        final codes = members.putIfAbsent(fields.first, () => {});
        expect(codes.add(fields[2]), isTrue);
        expect(int.parse(fields[1]), codes.length);
        final row = rows['${fields.first}:${fields[2]}'] as Json;
        expect(fields[3], row['query']);
        expect(fields[4], row['issuer']?.join(' | ') ?? '-');
        expect(fields[5], row['topic']?.join(' | ') ?? '-');
        expect(fields[6], row['industry']);
        expect(fields[7], row['market']);
      }
      expect(
        members.keys,
        unorderedEquals(['US', 'HK', 'CN', 'UK', 'KR', 'JP']),
      );
      for (final codes in members.values) {
        expect(codes, hasLength(100));
      }
    },
  );

  test('matching respects markets, share classes, custom labels and URL deduplication', () {
    ResearchStock stock(String id) =>
        ResearchStock(id, id.substring(id.indexOf('.') + 1), '');
    List<SourceMatch> picks(String id) => index.suggest([stock(id)], {});
    expect(picks('150.005930'), isEmpty);
    expect(picks('1.000001'), isEmpty);
    for (final pair in [
      ('105.GOOG', '105.GOOGL'),
      ('106.BRK_B', '106.BRK.A'),
      ('116.700', '116.00700'),
      ('155.BT-A', '155.BT.A'),
      ('177.005935', '177.005930'),
    ]) {
      expect(picks(pair.$1), isNotEmpty);
      expect(
        picks(pair.$1).map((p) => p.feed),
        picks(pair.$2).map((p) => p.feed),
      );
    }
    expect(
      picks('105.MARA').first.feed.address,
      startsWith('https://ir.mara.com/'),
    );
    expect(
      Uri.parse(picks('105.PEP').first.feed.address).queryParameters['CIK'],
      '0000077476',
    );
    expect(picks('176.7203').first.kind, MatchKind.issuer);
    final old = picks('105.NVDA')
        .singleWhere((m) => m.kind == MatchKind.industry)
        .feed;
    final renamed = (
      branch: old.branch,
      address: old.address,
      purpose: 'Renamed',
    );
    final library = {'my-id': renamed};
    final matches = index.suggest([
      stock('105.NVDA'),
      stock('105.AMD'),
    ], library);
    final shared = matches.singleWhere((m) => m.kind == MatchKind.industry);
    expect(shared.codes, ['NVDA', 'AMD']);
    expect(shared.feed, renamed);
    expect(shared.inLibrary, isTrue);
    expect(shared.publisherLabel, 'sourceIndustryMedia');
    expect(matches.where((m) => m.inLibrary), hasLength(1));
    expect(picks('105.NVDA').map((m) => m.publisherLabel), [
      'sourceRegulator',
      'sourceRegulator',
      'sourceRegulator',
      'sourceIndustryMedia',
      'sourceRegulator',
      'sourceGovernment',
      'sourceNewsSearch',
    ]);
    final google = picks('105.GOOGL');
    expect(google.first.kind, MatchKind.issuer);
    expect(google.last.kind, MatchKind.search);
    expect(google[google.length - 2].feed.purpose, 'DBT · Google');
    expect(picks('105.AAPL').first.publisherLabel, 'sourceRegulator');
    expect(CompanySources.extend(library, [shared.feed]), library);
    final stocks = [stock('105.AAPL'), stock('105.MSFT'), stock('106.KO')];
    final linked = {
      for (final m in index.suggest(stocks, {}))
        if (m.feed.purpose.startsWith('CMA ·')) m.feed.address,
    };
    expect(linked, hasLength(3));
    final remaining = index.suggest(stocks, {}, exclude: linked);
    expect(remaining.any((m) => linked.contains(m.feed.address)), isFalse);
    expect(remaining.take(3).expand((m) => m.codes).toSet(), {
      'AAPL',
      'MSFT',
      'KO',
    });
  });

  test('company search excludes restricted publishers and does not collect article bodies', () {
    for (final line in File(
      'docs/ai-explore/feed-rights.tsv',
    ).readAsLinesSync().skip(1)) {
      final row = line.split('\t');
      if (row[2] == 'restricted') {
        expect(
          CompanySearch.permits(Uri.parse(row[1]).host),
          isFalse,
          reason: row[1],
        );
      }
    }
    final f = FeedSource(
      CompanySearch.url('Toyota Motor').toString(),
      ResearchBranch.company,
    );
    String item(String host) =>
        '<item><title>Vehicles</title><link>https://$host/article</link><description>private</description><pubDate>27 Oct 2025 02:30:00 +0000</pubDate></item>';
    final events = f.parse(
      '<rss><channel>${item("news.apple.com")}${item("example.com")}</channel></rss>',
    );
    expect(events.single.source.host, 'example.com');
    expect(f.excerpts, isEmpty);
  });

  test('a removed suggestion cannot send a queued company query', () async {
    var sent = false;
    final source = FeedSource(
      CompanySearch.url('Example').toString(),
      ResearchBranch.company,
      client: MockClient((_) async {
        sent = true;
        throw StateError('Unexpected request');
      }),
    );
    await expectLater(
      source.fetch((topicId: '', cursor: null), stillLinked: () => false),
      throwsStateError,
    );
    expect(sent, isFalse);
  });

  testWidgets('linked stock search centers idle, loading and empty states', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await http.runWithClient(
      () async {
        final store = _ReadyStore();
        await store.save([ResearchAgent(id: 'empty', name: 'Research')]);
        await t.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(Brightness.light),
            home: ExplorePage(store: store),
          ),
        );
        await t.pumpAndSettle();
        for (final target in [
          find.byKey(const ValueKey('agent-settings')),
          find.text(L10n.t('addStockBySearch')),
        ]) {
          await t.ensureVisible(target);
          await t.pumpAndSettle();
          await t.tap(target);
          await t.pumpAndSettle();
        }
        final field = find.byType(TextField);
        final save = find.byType(AppActionButton);
        final prompt = find.descendant(
          of: find.byType(EmptyStateWidget),
          matching: find.byType(Row),
        );
        void centered(Finder f) {
          final center = t.getCenter(f);
          expect(center.dx, closeTo(t.getCenter(field).dx, 1));
          expect(
            center.dy,
            closeTo((t.getBottomLeft(field).dy + t.getTopLeft(save).dy) / 2, 1),
          );
        }

        expect(find.text(L10n.t('searchInitHint')), findsOneWidget);
        centered(prompt);
        await t.enterText(field, 'no-stock-match');
        await t.pump();
        expect(find.byType(LinearProgressIndicator), findsNothing);
        final spinner = find.byType(CircularProgressIndicator);
        centered(spinner);
        final size = t.getSize(spinner);
        await t.binding.setSurfaceSize(const Size(320, 568));
        t.view.viewInsets = FakeViewPadding(
          bottom: 280 * t.view.devicePixelRatio,
        );
        addTearDown(t.view.resetViewInsets);
        await t.pump();
        centered(spinner);
        expect(t.getSize(spinner), size);
        await t.pump(const Duration(milliseconds: 400));
        await t.pumpAndSettle();
        expect(find.text(L10n.t('searchNotFound')), findsOneWidget);
        centered(prompt);
        await t.enterText(field, 'retry');
        await t.pump(const Duration(milliseconds: 400));
        await t.pumpAndSettle();
        expect(find.text(L10n.t('analysisRetry')), findsOneWidget);
        await t.enterText(field, '');
        await t.pumpAndSettle();
        expect(find.text(L10n.t('searchInitHint')), findsOneWidget);
      },
      () => MockClient(
        (req) async => http.Response(
          '{}',
          req.url.queryParameters['input'] == 'retry' ? 400 : 200,
        ),
      ),
    );
  });

  testWidgets(
    'suggestions are opt-in and saved together with the agent and library',
    (t) async {
      const model = ModelProfile(
        service: ModelService.openAI,
        model: 'gpt-test',
      );
      final store = _ReadyStore();
      final a = ResearchAgent(
        id: 'a',
        name: 'Analyst',
        profile: model,
        plan: const ResearchPlan(
          stocks: [ResearchStock('176.7203', '7203', 'Toyota')],
          paused: true,
        ),
      );
      await store.save([a], library: {}, models: [model]);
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
      final sources = find.byKey(const ValueKey('agent-sources'));
      await tap(sources);
      expect(find.text('推荐资讯源'), findsOneWidget);
      await tap(find.byKey(const ValueKey('discover-feeds')));
      expect(find.text(L10n.t('discoveryHint')), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('discovery-url')),
        'https://127.0.0.1/',
      );
      await t.pumpAndSettle();
      await tap(find.byKey(const ValueKey('scan-site')));
      expect(find.text(L10n.t('discoveryUnavailable')), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(await store.loadLibrary([a]), isEmpty);
      final name = find.text('Newsroom Toyota Europe');
      final available = find.text('未入库 · 公司发布 · 7203');
      expect(available, findsOneWidget);
      await tap(name);
      expect(available, findsNothing);
      expect(name, findsOneWidget);
      expect(
        find.widgetWithText(ChoiceChip, 'Newsroom Toyota Europe'),
        findsOneWidget,
      );
      expect(await store.loadLibrary([a]), isEmpty);
      expect((await store.load()).single.plan.sources, isEmpty);
      await t.scrollUntilVisible(
        find.text('保存'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(find.text('保存'));
      final agents = await store.load();
      expect(
        agents.single.plan.sources.single.purpose,
        'Newsroom Toyota Europe',
      );
      expect(
        (await store.loadLibrary(agents)).values.single,
        agents.single.plan.sources.single,
      );
      await tap(find.text('智能体设置'));
      await tap(sources);
      final added = find.text('已入库 · 公司发布 · 7203');
      expect(added, findsNothing);
      expect(name, findsOneWidget);
      await tap(name);
      expect(name, findsOneWidget);
      expect(find.text('其他已入库'), findsNothing);
      expect(added, findsOneWidget);
      await t.scrollUntilVisible(
        find.text('保存'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(find.text('保存'));
      expect(find.text(L10n.t('unlinkAgentSources')), findsOneWidget);
      await tap(find.text('保存').last);
      final updated = await store.load();
      expect(updated.single.plan.sources, isEmpty);
      expect(
        (await store.loadLibrary(updated)).values.single.purpose,
        'Newsroom Toyota Europe',
      );
      expect(t.takeException(), isNull);
    },
  );
}
