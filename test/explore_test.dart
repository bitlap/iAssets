import 'package:assets/ai/feeds/feed_source.dart' show FeedSource;
import 'package:assets/ai/research/research_desk.dart';

import 'dart:async';
import 'dart:io';

import 'package:assets/ai/feeds/company_agents.dart';
import 'package:assets/ai/feeds/starter_agents.dart';
import 'package:assets/ai/feeds/company_sources.dart';

import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:assets/ai/core/research_presets.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/services/pro_service.dart';
import 'package:assets/widgets/explore/stock_explore_action.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/data_load_status.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/form_sheet.dart'
    show AppFormSpacing, appInputDecoration;
import 'package:assets/widgets/explore/explore_page.dart';
import 'package:assets/widgets/pro/pro_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'package:assets/widgets/common/demo_scope.dart';
import 'package:assets/services/demo/demo_portfolio.dart';

import 'support/pro_fixtures.dart';

class _TestedStore extends MemoryResearchStore {
  @override
  Future<bool> isModelReady(ModelProfile model) async =>
      model.model == 'gpt-test';
}

class _Source implements ResearchSource {
  @override
  String get id => 'demo';
  @override
  Future<SourcePage> fetch(SourceQuery query) async {
    final first = query.cursor == null;
    return (
      events: [
        (
          id: 'news',
          version: first ? 1 : 2,
          branch: ResearchBranch.company,
          publishedAt: DateTime.utc(2026),
          source: Uri.parse('https://example.org/news'),
          fact: first ? 'Initial' : 'Correction',
        ),
      ],
      nextCursor: first ? 'next' : null,
    );
  }
}

class _Provider implements ResearchProvider {
  int calls = 0;
  @override
  ModelService get service => ModelService.custom;
  @override
  Future<bool> available(ModelProfile profile) async => true;
  @override
  Future<List<ResearchClaim>> summarize(
    ModelProfile profile,
    List<PublicEvidence> evidence,
  ) async {
    calls++;
    return [
      (
        text: evidence.single.fact,
        evidenceIds: {calls == 1 ? 'news' : 'invented'},
      ),
    ];
  }
}

class _PullDesk extends ResearchDesk {
  final pulls = <String>[];
  final firstRefresh = Completer<void>();
  @override
  Future<void> load() async {}
  @override
  Future<void> refreshWorkspace(ResearchAgent agent) async {
    pulls.add(agent.id);
    if (pulls.length == 1) await firstRefresh.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await initializeDateFormatting();
    await CompanyAgent.load();
  });
  Future<MemoryResearchStore> seeded() async {
    final store = MemoryResearchStore();
    await store.save(researchPresets(L10n.t));
    return store;
  }

  tearDown(() {
    PrivacyService.instance.hideAmounts.value = false;
    L10n.applyLanguage('zh');
  });
  final base = ResearchAgent(id: 'one', name: 'First');
  const runtime = ResearchRuntime();

  testWidgets('投研首页下拉只刷新当前智能体，切换时同步更新时间', (t) async {
    final store = MemoryResearchStore();
    final desk = _PullDesk();
    final key = GlobalKey<ExplorePageState>();
    desk.journal('one').checked['first'] = 100;
    desk.journal('two').checked['second'] = 200;
    await store.save([base, ResearchAgent(id: 'two', name: 'Second')]);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExplorePage(key: key, home: true, store: store, desk: desk),
        ),
      ),
    );
    await t.pumpAndSettle();
    final pull = find.byKey(const ValueKey('research-pull-refresh'));
    await t.drag(pull, const Offset(0, 420));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    expect(desk.pulls, ['one']);
    final spinner = find.byType(CircularProgressIndicator);
    expect(spinner, findsOneWidget);
    expect(t.getCenter(spinner), t.getCenter(pull));
    expect(
      t.widget<DataLoadStatus>(find.byType(DataLoadStatus)).phase,
      DataLoadPhase.refreshing,
    );
    desk.firstRefresh.complete();
    await t.pumpAndSettle();
    expect(spinner, findsNothing);
    expect(key.currentState!.lastUpdatedAt?.millisecondsSinceEpoch, 100);
    await t.tap(find.byKey(const ValueKey('agent-choice-two')));
    await t.pumpAndSettle();
    expect(key.currentState!.lastUpdatedAt?.millisecondsSinceEpoch, 200);
    await t.drag(pull, const Offset(0, 420));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    await t.pump(const Duration(milliseconds: 250));
    expect(spinner, findsOneWidget);
    expect(t.getCenter(spinner), t.getCenter(pull));
    await t.pumpAndSettle();
    expect(spinner, findsNothing);
    expect(desk.pulls, ['one', 'two']);
  });

  testWidgets('投研首页只从底部打开添加面板，重复点击只打开一次', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    t.view.display.size = const Size(390, 844);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.display.resetSize);
    final key = GlobalKey<ExplorePageState>();
    final store = MemoryResearchStore();
    await store.save([base]);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExplorePage(key: key, home: true, store: store),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('new-researcher')), findsNothing);
    final first = key.currentState!.addAgent();
    final second = key.currentState!.addAgent();
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byKey(const ValueKey('agent-copy')), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await Future.wait([first, second]);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets(
    'changing app language updates the open editor and template choices',
    (tester) async {
      L10n.applyLanguage('zh');
      final store = MemoryResearchStore();
      await store.save([
        ...researchPresets(L10n.t),
        ResearchAgent(id: 'cn', name: '中文跟踪'),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(store: store),
        ),
      );
      await tester.pumpAndSettle();
      final settings = find.byKey(const ValueKey('agent-settings'));
      await tester.scrollUntilVisible(
        settings,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(settings);
      await tester.pumpAndSettle();
      L10n.applyLanguage('en');
      await tester.pumpAndSettle();
      expect(find.text('US Macro'), findsOneWidget);
      expect(find.text(L10n.t('researchMacroDesc')), findsOneWidget);
      expect(find.text('美国宏观'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('new-researcher')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('agent-from-preset')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('agent-entry-saved.preset.us-macro')),
        findsNothing,
      );
      expect(find.text('US Macro'), findsWidgets);
      expect(find.text('中文跟踪'), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('agent-entry-preset.us-macro')),
      );
      await tester.pumpAndSettle();
      expect(find.text('US Macro 2'), findsOneWidget);
      L10n.applyLanguage('zh');
      await tester.pumpAndSettle();
      expect(find.text('美国宏观 2'), findsOneWidget);
      expect(find.text('中文跟踪'), findsNothing);
      expect(find.text('US Macro'), findsNothing);
    },
  );

  test(
    '100 distinct US companies have independent, targeted research plans',
    () async {
      final index = await CompanySources.load();
      final companies = await CompanyAgent.load();
      final expected = File('docs/ai-explore/market-coverage.tsv')
          .readAsLinesSync()
          .where((s) => s.startsWith('US\t'))
          .map((s) => s.split('\t')[2])
          .toSet();
      expect(companies, hasLength(100));
      expect(companies.map((c) => c.stock.code).toSet(), expected);
      for (final c in companies) {
        final a = ResearchAgent.fromJson(c.build(index, {}).toJson());
        expect(a.plan.stocks.single.code, c.stock.code);
        expect(
          a.plan.sources.any((s) => CompanySources.broadSearch(s.address)),
          isFalse,
        );
        expect(
          a.plan.sources.where((s) => s.purpose.startsWith('SEC EDGAR')),
          hasLength(1),
        );
        expect(
          a.plan.sources.length,
          greaterThanOrEqualTo(2),
          reason: c.stock.code,
        );
        expect(a.plan.hasReports, isFalse);
        expect(a.prompts.resolved()[PromptKind.role], contains(c.focus));
      }
    },
  );

  test('SQLite retains independent edits, focus and shared feed links after deleting one copy', () async {
    L10n.applyLanguage('zh');
    final dir = await Directory.systemTemp.createTemp('company-agent-');
    addTearDown(() => dir.delete(recursive: true));
    final store = SqliteResearchStore(directory: dir);
    final index = await CompanySources.load();
    final c = (await CompanyAgent.load()).first;
    final original = c.build(index, {});
    ResearchAgent copy(String id) => ResearchAgent(
      id: id,
      name: id,
      plan: original.plan,
      prompts: original.prompts,
    );
    final library = CompanySources.extend({}, original.plan.sources);
    await store.save([copy('a'), copy('b')], library: library);
    final entries = await store.load();
    final edited = entries.first.copyWith(
      name: '我的研究',
      plan: entries.first.plan.copyWith(description: '只关注服务业务'),
    );
    await store.save([edited, entries.last], library: library);
    L10n.applyLanguage('en');
    final restored = await store.load();
    final copies = researchTemplates(restored, L10n.t);
    expect(copies.map((a) => a.name), ['我的研究', 'b']);
    expect(copies.first.plan.description, '只关注服务业务');
    expect(
      copies.last.plan.description,
      contains(L10n.t('researchCompanyDesc')),
    );
    expect(restored.first.name, '我的研究');
    expect(restored.first.plan.description, '只关注服务业务');
    expect(
      restored.last.plan.description,
      contains(L10n.t('researchCompanyDesc')),
    );
    await store.save([restored.last], library: library);
    final remaining = (await store.load()).single;
    expect(remaining.id, 'b');
    expect(remaining.prompts[PromptKind.role], contains(c.focus));
    expect(remaining.plan.sources, original.plan.sources);
    expect(c.build(index, library).plan.sources, original.plan.sources);
  });

  test('new workspace seeds once and retains changes across languages and empty saves', () async {
    L10n.applyLanguage('zh');
    final dir = await Directory.systemTemp.createTemp('starter-agents-');
    addTearDown(() => dir.delete(recursive: true));
    final store = SqliteResearchStore(directory: dir);
    expect(await store.initialized(), isFalse);
    final agents = await starterAgents(alerts: true);
    expect(agents.map((a) => a.name), [
      '美国经济数据',
      '美国宏观',
      '美联储与利率',
      '美国就业市场',
      '美国通胀',
    ]);
    expect(agents.every((a) => a.plan.stocks.isEmpty), isTrue);
    for (final a in agents) {
      expect(a.plan.sources, isNotEmpty);
      expect(a.plan.alerts, isTrue);
      expect(a.plan.hours, 3);
      expect(a.plan.hasReports, isFalse);
      expect(a.profile.remote, isFalse);
      expect(a.webResearch, isTrue);
    }
    final sectors = (await agentTemplates()).where(
      (a) => [
        AgentPreset.chips,
        AgentPreset.tech,
        AgentPreset.consumer,
        AgentPreset.health,
      ].contains(AgentPreset.byId(a.id)),
    );
    expect(sectors, hasLength(4));
    for (final a in sectors) {
      expect(
        a.plan.sources.any((s) => s.address.contains('gdeltproject.org')),
        isFalse,
      );
      expect(
        a.plan.sources.where((s) => s.purpose.startsWith('SEC EDGAR')).length,
        a.plan.stocks.length,
      );
      final fromOldLibrary = sectorTemplate(a, {});
      expect(
        fromOldLibrary.plan.sources.where(
          (f) => f.address.contains('sec.gov/'),
        ),
        hasLength(
          a.plan.sources.where((s) => s.address.contains("sec.gov/")).length,
        ),
      );
      expect(resolveTemplate(a, {}).plan.sources, isEmpty);
      expect(a.plan.stocks.length, greaterThanOrEqualTo(2));
      expect(a.plan.stocks.every((s) => s.id.startsWith('105.')), isTrue);
    }
    final library = CompanySources.extend(
      await store.loadLibrary([]),
      agents.expand((a) => a.plan.sources),
    );
    Future<void> install() =>
        store.save(agents, library: library, onlyIfNew: true);
    await install();
    expect(await store.initialized(), isTrue);
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      final restored = await store.load();
      final expected = await starterAgents(alerts: true);
      expect(
        restored.map((a) => a.name),
        expected.map((a) => a.name),
        reason: lang,
      );
      expect(
        restored.map((a) => a.plan.description),
        expected.map((a) => a.plan.description),
        reason: lang,
      );
      expect(researchTemplates(restored, L10n.t), hasLength(5));
    }
    await store.save([agents.last.copyWith(name: 'Personal')]);
    await install();
    expect((await store.load()).single.name, 'Personal');
    await store.save([]);
    await install();
    expect(await store.load(), isEmpty);
  });

  testWidgets('first visit shows starters, deleted agents stay deleted', (
    t,
  ) async {
    L10n.applyLanguage('zh');
    final store = MemoryResearchStore();
    Future<void> open() async {
      await t.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(store: store),
        ),
      );
      await t.pumpAndSettle();
    }

    await open();
    expect(find.text('美国宏观'), findsOneWidget);
    expect(find.text('美国经济数据'), findsOneWidget);
    expect(find.text('获取资讯'), findsOneWidget);
    expect(find.text('暂无资讯，获取资讯后即可生成报告。'), findsOneWidget);
    expect(find.text('生成综合报告'), findsNothing);
    expect(find.text('公司分析'), findsNothing);
    expect(await store.load(), hasLength(5));
    await store.save([]);
    await open();
    expect(find.text('美国宏观'), findsNothing);
    await t.tap(find.text('添加智能体'));
    await t.pumpAndSettle();
    expect(find.text('从预置模板创建'), findsOneWidget);
    expect(find.text('复制已有智能体'), findsOneWidget);
    await t.tap(find.text('自定义'));
    await t.pumpAndSettle();
    expect(find.text('智能体名称'), findsOneWidget);
    expect(find.text('智能体模板'), findsNothing);
    expect(await store.load(), isEmpty);
  });

  testWidgets(
    'Chinese company agents can be copied after switching to English',
    (t) async {
      L10n.applyLanguage('zh');
      addTearDown(() => L10n.applyLanguage('zh'));
      final index = await CompanySources.load();
      final saved = [
        for (final c in await CompanyAgent.load())
          if (['AAPL', 'NVDA'].contains(c.stock.code))
            ResearchAgent.fromJson({
              ...c.build(index, {}).toJson(),
              'id': 'my-${c.stock.code}',
            }),
      ];
      final store = MemoryResearchStore();
      await store.save(
        saved,
        library: CompanySources.extend(
          {},
          saved.expand((a) => a.plan.sources).toList(),
        ),
      );
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(store: store),
        ),
      );
      await t.pumpAndSettle();
      L10n.applyLanguage('en');
      await t.pumpAndSettle();
      Finder key(String id) => find.byKey(ValueKey(id));
      for (final id in ['new-researcher', 'agent-copy']) {
        await t.tap(key(id));
        await t.pumpAndSettle();
      }
      expect(key('agent-entry-saved.my-AAPL'), findsOneWidget);
      await t.enterText(key('agent-search'), 'NVDA');
      await t.pumpAndSettle();
      await t.tap(key('agent-entry-saved.my-NVDA'));
      await t.pumpAndSettle();
      expect(find.text('Nvidia 2'), findsOneWidget);
      expect(find.text('Nvidia'), findsOneWidget);
      expect(find.textContaining('Nvidia (NVDA)'), findsWidgets);
      expect(find.textContaining(L10n.t('researchCompanyDesc')), findsWidgets);
      L10n.applyLanguage('zh');
      await t.pumpAndSettle();
      expect(find.text('英伟达'), findsOneWidget);
      expect(find.text('英伟达 2'), findsOneWidget);
      expect(find.textContaining('英伟达 (NVDA)'), findsWidgets);
      L10n.applyLanguage('en');
      await t.pumpAndSettle();
      final save = find.text(L10n.t('btnSave'));
      await t.scrollUntilVisible(
        save,
        280,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(save);
      await t.pumpAndSettle();
      L10n.applyLanguage('zh');
      await t.pumpAndSettle();
      expect(find.text('英伟达 2'), findsWidgets);
      final copies = researchTemplates(await store.load(), L10n.t);
      expect(copies, hasLength(3));
      final original = copies.singleWhere((a) => a.id == 'saved.my-NVDA');
      final duplicate = copies.singleWhere((a) => a.name == 'Nvidia 2');
      expect(duplicate.id, isNot(original.id));
      expect(duplicate.plan.sources, original.plan.sources);
      expect(duplicate.plan.description, original.plan.description);
      expect(
        duplicate.plan.description,
        contains(L10n.t('researchCompanyDesc')),
      );
    },
  );

  testWidgets(
    'company directory is opt in, searchable and independent after removal',
    (t) async {
      L10n.applyLanguage('zh');
      final store = MemoryResearchStore();
      await store.save([]);
      await t.binding.setSurfaceSize(const Size(375, 812));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.dark),
          home: ExplorePage(store: store),
        ),
      );
      await t.pumpAndSettle();
      Finder key(String id) => find.byKey(ValueKey(id));
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      Future<void> company() async {
        expect(key('agent-settings'), findsNothing);
        expect(find.text('美国宏观'), findsNothing);
        await tap(key('new-researcher'));
        expect(
          t
              .widget<ListTile>(
                find.descendant(
                  of: key('agent-copy'),
                  matching: find.byType(ListTile),
                ),
              )
              .enabled,
          isFalse,
        );
        await tap(key('agent-from-preset'));
        await tap(key('agent-group-agentMacro'));
        expect(find.text('宏观经济 · 11'), findsOneWidget);
        await t.enterText(key('agent-search'), '关税');
        await t.pumpAndSettle();
        expect(key('agent-entry-preset.us-trade'), findsOneWidget);
        expect(key('agent-entry-preset.us-banks'), findsNothing);
        await t.enterText(key('agent-search'), '');
        await t.pumpAndSettle();
        await tap(key('agent-group-marketUS'));
        await t.enterText(key('agent-search'), '英伟达');
        await t.pumpAndSettle();
        expect(key('agent-entry-AAPL'), findsNothing);
        await tap(key('agent-entry-NVDA'));
        expect(find.text(L10n.t('researchTemplate')), findsNothing);
        expect(
          find.descendant(of: key('智能体名称'), matching: find.text('英伟达')),
          findsOneWidget,
        );
        expect(find.text('NVDA'), findsWidgets);
      }

      Future<void> action(String label) async {
        final button = find.text(label);
        await t.scrollUntilVisible(
          button,
          280,
          scrollable: find.byType(Scrollable).first,
        );
        await tap(button);
      }

      await company();
      await t.pageBack();
      await t.pumpAndSettle();
      expect(await store.load(), isEmpty);
      await company();
      await t.enterText(key('智能体名称'), '我的芯片研究');
      await t.pumpAndSettle();
      await action('保存');
      final copy = (await store.load()).single;
      expect(copy.name, '我的芯片研究');
      expect(copy.plan.stocks.single.code, 'NVDA');
      expect(copy.plan.sources.length, greaterThanOrEqualTo(2));
      expect(copy.id, isNot('us.NVDA'));
      await tap(key('find-agent'));
      await t.enterText(key('agent-search'), 'nvda');
      await t.pumpAndSettle();
      expect(key('agent-entry-AAPL'), findsNothing);
      expect(key('agent-entry-${copy.id}'), findsOneWidget);
      await t.enterText(key('agent-search'), '英伟达');
      await t.pumpAndSettle();
      await tap(key('agent-entry-${copy.id}'));
      await tap(key('agent-settings'));
      await action('删除');
      await tap(find.text('删除').last);
      expect(await store.load(), isEmpty);
      await company();
      expect(find.text('我的芯片研究'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('agent catalog fits narrow layouts and live language changes', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final store = MemoryResearchStore();
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.4)),
          child: child!,
        ),
        home: ExplorePage(store: store),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('new-researcher')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('agent-from-preset')));
    await t.pumpAndSettle();
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      await t.pumpAndSettle();
      expect(find.text(L10n.t('researchTemplate')), findsWidgets, reason: lang);
      expect(t.takeException(), isNull, reason: lang);
    }
    expect(await store.load(), hasLength(5));
  });

  testWidgets('creation menu fits narrow screens in every language', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final store = await seeded();
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.4)),
          child: child!,
        ),
        home: ExplorePage(store: store),
      ),
    );
    await t.pumpAndSettle();
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('new-researcher')));
      await t.pumpAndSettle();
      for (final key in ['marketCustom', 'createFromPreset', 'copyAgent']) {
        expect(find.text(L10n.t(key)), findsOneWidget, reason: lang);
      }
      expect(t.takeException(), isNull, reason: lang);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
    }
  });

  test('researcher has no portfolio scope', () {
    expect(base.toJson().containsKey('scopes'), isFalse);
  });

  test(
    'presets refresh every three hours with automatic reports off',
    () async {
      L10n.applyLanguage('zh');
      final presets = researchPresets(L10n.t);
      expect(presets.map((p) => p.name), ['美国宏观', '公司分析', 'AI 半导体']);
      for (final p in presets) {
        expect(p.webResearch, isTrue);
        expect(p.plan.hours, 3);
        expect(p.plan.reports, isEmpty);
        expect(p.plan.alerts, isFalse);
        expect(p.plan.sources, isNotEmpty);
        expect(p.toJson(), isNot(contains('branches')));
      }
      final dir = await Directory.systemTemp.createTemp('preset-');
      addTearDown(() => dir.delete(recursive: true));
      final store = SqliteResearchStore(directory: dir);
      expect(await store.load(), isEmpty);
      final custom = base.copyWith(name: '公司分析');
      await store.save([custom]);
      expect((await store.load()).single.id, custom.id);
      await store.save([]);
      expect(await store.load(), isEmpty);
    },
  );

  test('source corrections supersede earlier branches before matching', () {
    PublicEvidence item(int v, ResearchBranch b) => (
      id: 'A',
      version: v,
      branch: b,
      publishedAt: DateTime.utc(2026, 1, v),
      source: Uri.parse('https://example.com/a'),
      fact: 'v$v',
    );
    final old = item(1, ResearchBranch.company);
    final newer = item(2, ResearchBranch.industry);
    expect(runtime.select([newer, old, newer]), [newer]);
    expect(runtime.select([old, newer]), [newer]);
  });

  test(
    'invalid endpoints and credentials are not accepted as configuration',
    () {
      for (final url in [
        'http://example.org',
        'https://secret@example.org',
        'https://example.org/?token=x',
        'https://example.org/#secret',
      ]) {
        expect(
          ModelProfile(
            service: ModelService.custom,
            model: 'a',
            endpoint: url,
          ).valid,
          isFalse,
        );
      }
      expect(
        const ModelProfile(
          service: ModelService.openAI,
          model: 'sk-test',
        ).valid,
        isFalse,
      );
    },
  );

  test('SQLite configuration and notes round trip', () async {
    final dir = await Directory.systemTemp.createTemp('research-');
    addTearDown(() => dir.delete(recursive: true));
    final store = SqliteResearchStore(directory: dir);
    final agent = base.copyWith(
      profile: const ModelProfile(
        service: ModelService.custom,
        model: 'test/1',
        endpoint: 'https://example.org/v1',
      ),
      notes: [ResearchNote('note', DateTime.utc(2026))],
    );
    await store.save([agent]);
    final saved = (await store.load()).single;
    expect(saved.toJson(), agent.toJson());
    expect(runtime.notes(saved).single.text, 'note');
    expect(saved.notes.single.toJson(), isNot(contains('branch')));
    await store.save([base]);
    expect(
      await File('${dir.path}/explore/v4/research.sqlite').exists(),
      isTrue,
    );
  });

  test('public adapter pipeline authorizes each packet and rejects invented citations', () async {
    final provider = _Provider();
    final runtime = PublicResearch(sources: [_Source()], providers: [provider]);
    const profile = ModelProfile(
      service: ModelService.custom,
      model: 'model',
      endpoint: 'https://example.org',
    );
    final agent = base.copyWith(
      profile: profile,
      notes: [ResearchNote('private', DateTime.now())],
    );
    final first = await runtime.fetch(sourceId: 'demo', topicId: 'catalog');
    final next = await runtime.fetch(
      sourceId: 'demo',
      topicId: 'catalog',
      cursor: first.nextCursor,
      previous: first.events,
    );
    expect(next.events.single.version, 2);
    expect(next.nextCursor, isNull);
    Future<List<ResearchClaim>> run(bool allow) => runtime.summarize(
      profile: agent.profile,
      events: next.events,
      authorize: (p, events) async {
        expect(events.single.fact, 'Correction');
        expect(() => events.clear(), throwsUnsupportedError);
        return allow;
      },
    );
    expect(await run(false), isEmpty);
    expect(provider.calls, 0);
    expect((await run(true)).single.text, 'Correction');
    expect(await run(false), isEmpty);
    expect(provider.calls, 1);
    expect(await run(true), isEmpty);
  });

  testWidgets(
    'feed notification opens its source after loading, even when read',
    (t) async {
      final store = await seeded();
      final agents = await store.load();
      final desk = ResearchDesk(transient: true);
      String source(ResearchAgent agent) {
        final f = agent.plan.sources.first;
        return FeedSource(f.address, f.branch).id;
      }

      final owner = agents.last;
      final other = agents.first;
      final key = researchSourceKey(owner.id, source(owner));
      desk.journal(other.id).unread[source(other)] = 20;
      expect(desk.notificationTarget(agents, key)?.agentId, owner.id);
      expect(desk.notificationTarget(agents, '')?.agentId, other.id);
      expect(desk.notificationTarget([other], key)?.agentId, other.id);
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(
            store: store,
            desk: desk,
            alert: (reports: false, key: key),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text(L10n.t('exploreNews')), findsWidgets);
      final navigator = t.state<NavigatorState>(find.byType(Navigator).first);
      expect(navigator.canPop(), isTrue);
      expect(desk.journal(other.id).unread[source(other)], 20);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(navigator.canPop(), isFalse);
      expect(find.byType(ExplorePage), findsOneWidget);
    },
  );

  testWidgets(
    'report alerts open the matching saved report despite unread news',
    (t) async {
      final store = await seeded();
      final agents = await store.load();
      final desk = ResearchDesk(transient: true);
      final other = agents.first;
      final owner = agents.last;
      final f = other.plan.sources.first;
      final feed = FeedSource(f.address, f.branch).id;
      desk.journal(other.id).unread[feed] = 20;
      final report = ResearchReport(DateTime(2026), 'model', [], [
        (text: 'Notification target', evidenceIds: <String>{}),
      ], manualTaskId: 'report-123-1');
      desk.journal(owner.id).reports.add(report);
      final key = researchReportKey(owner.id, report.key);
      expect(desk.reportAlertTarget(agents, '')?.report, report);
      expect(desk.reportAlertTarget([other], key), isNull);
      final deleted = researchReportKey(owner.id, report.key - 1);
      expect(desk.reportAlertTarget(agents, deleted), (
        agentId: owner.id,
        report: null,
      ));
      expect(parseResearchAlert('explore:other:key'), isNull);
      expect(parseResearchAlert('explore:task:report-123-1/extra'), isNull);
      for (final id in ['report-123-1', 'report-123-2']) {
        await t.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: AppTheme.data(Brightness.light),
            home: ExplorePage(
              store: store,
              desk: desk,
              alert: parseResearchAlert('explore:task:$id'),
            ),
          ),
        );
        await t.pumpAndSettle();
        if (id == report.manualTaskId) {
          expect(find.textContaining('Notification target'), findsWidgets);
        } else {
          expect(find.textContaining('Notification target'), findsNothing);
          expect(find.text(L10n.t('profitNoData')), findsOneWidget);
        }
      }
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(
            store: store,
            desk: desk,
            alert: parseResearchAlert('explore:reports:$key'),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Notification target'), findsWidgets);
      expect(desk.journal(other.id).unread[feed], 20);
      for (final target in [key, deleted]) {
        await t.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: AppTheme.data(Brightness.light),
            home: const Scaffold(body: Text('Original page')),
          ),
        );
        final nav = t.state<NavigatorState>(find.byType(Navigator).first);
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => ExplorePage(
              store: store,
              desk: desk,
              destinationOnly: true,
              alert: parseResearchAlert('explore:reports:$target'),
            ),
          ),
        );
        await t.pumpAndSettle();
        if (target == key) {
          expect(find.textContaining('Notification target'), findsWidgets);
        } else {
          expect(find.byKey(const ValueKey('history-search')), findsOneWidget);
        }
        await t.pageBack();
        await t.pumpAndSettle();
        expect(find.text('Original page'), findsOneWidget);
        expect(desk.journal(other.id).unread[feed], 20);
      }
    },
  );

  testWidgets('stock research badge and destination follow Pro access', (
    t,
  ) async {
    final desk = ResearchDesk.shared;
    desk.journal('test').unread['feed'] = 1;
    addTearDown(() async {
      desk.journal('test').unread.clear();
      await setTestPro(enabled: false);
    });
    await setTestPro(enabled: false);
    const entry = StockExploreAction([]);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: entry)));
    final dot = find.byKey(const ValueKey('stock-explore-unread'));
    expect(dot, findsNothing);
    await setTestPro();
    await t.pump();
    expect(dot, findsOneWidget);
    expect(find.descendant(of: dot, matching: find.text('1')), findsOneWidget);
    expect(
      t.getSize(find.byKey(const ValueKey('stock-explore'))).height,
      greaterThanOrEqualTo(56),
    );
    await entry.openExplore(
      t.element(find.byType(StockExploreAction)),
      present: (page) {
        expect((page as ExplorePage).initialNews, (
          agentId: 'test',
          sourceId: 'feed',
        ));
        return true;
      },
    );
  });

  testWidgets('stock shortcut fits narrow cards with a large unread count', (
    t,
  ) async {
    await setTestPro();
    final unread = ResearchDesk.shared.journal('many').unread;
    addTearDown(() async {
      unread.clear();
      await setTestPro(enabled: false);
    });
    for (var i = 0; i < 100; i++) {
      unread['feed-$i'] = i + 1;
    }
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: SizedBox(width: 78, child: StockExploreAction([])),
          ),
        ),
      ),
    );
    expect(find.text('99+'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final result in ['lifetime', 'free', 'left']) {
    testWidgets('research waits for pending Pro verification: $result', (
      tester,
    ) async {
      await setTestPro(enabled: false);
      final reply = Completer<Map<String, dynamic>>();
      var requests = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ProService.channel, (call) {
            requests++;
            return reply.future;
          });
      addTearDown(() => setTestPro(enabled: false));
      final refresh = ProService.instance.refresh();
      var active = true;
      final opened = <Widget>[];
      const entry = StockExploreAction([]);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: const Scaffold(body: entry),
        ),
      );
      final opening = entry.openExplore(
        tester.element(find.byType(StockExploreAction)),
        isActive: () => active,
        present: (page) {
          opened.add(page);
          return true;
        },
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ProPage), findsNothing);
      expect(opened, isEmpty);
      expect(requests, 1);
      active = result != 'left';
      reply.complete({
        'kind': result == 'free' ? 'free' : 'lifetime',
        'legacyVerified': true,
      });
      await tester.pumpAndSettle();
      await refresh;
      if (result == 'free') {
        expect(find.byType(ProPage), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
      } else {
        expect(find.byType(ProPage), findsNothing);
        expect(requests, 1);
      }
      await opening;
      expect(opened, result == 'lifetime' ? [isA<ExplorePage>()] : isEmpty);
    }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
  }

  testWidgets(
    'free users see Pro before research and can dismiss it',
    (tester) async {
      await setTestPro(enabled: false);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: const Scaffold(body: StockExploreAction([])),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('stock-explore')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<ProPage>(find.byType(ProPage)).reason,
        ProReason.explore,
      );
      expect(find.text(L10n.t('proExploreCatalog')), findsOneWidget);
      expect(find.text(L10n.t('proReasonExplore')), findsOneWidget);
      expect(find.byType(ExplorePage, skipOffstage: false), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('stock-explore')), findsOneWidget);
      expect(find.byType(ExplorePage), findsNothing);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets(
    'free demo portfolio opens isolated research with local holding markers and returns',
    (tester) async {
      await setTestPro(enabled: false);
      final portfolio = DemoPortfolio(DateTime(2026, 1, 1));
      final stock = (await portfolio.loadStockSnapshot()).stocks.first.copyWith(
        shares: 5,
        companyName: '持仓原名',
        englishName: 'Verified holding name',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: DemoScope(
            portfolio: portfolio,
            child: Scaffold(
              body: Align(
                alignment: Alignment.topRight,
                child: StockExploreAction([
                  stock,
                  stock,
                  stock.copyWith(symbol: 'closed', shares: 0),
                  stock.copyWith(
                    isCustom: true,
                    symbol: 'private-id',
                    companyName: 'Private',
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('stock-explore')), findsOneWidget);
      await tester.tap(find.text('AI 投研'));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byType(ExplorePage), findsOneWidget);
      final held = tester
          .widget<ExplorePage>(find.byType(ExplorePage))
          .holdingName!;
      expect(
        held(ResearchStock(stock.secid, stock.symbol, 'different')),
        stock.companyName,
      );
      L10n.applyLanguage('en');
      expect(
        held(ResearchStock(stock.secid, stock.symbol, 'different')),
        'Verified holding name',
      );
      L10n.applyLanguage('zh');
      expect(
        held(ResearchStock(stock.secid, stock.symbol, 'different')),
        '持仓原名',
      );
      await tester.pumpAndSettle();
      expect(held(const ResearchStock('unknown', 'ZZZ', 'Unknown')), isNull);
      await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('stock-explore')), findsOneWidget);
      expect(find.byType(ExplorePage), findsNothing);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets('all localized screens fit narrow layouts with enlarged text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final locale in L10n.languages.keys) {
      L10n.applyLanguage(locale);
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(locale),
          theme: AppTheme.data(Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.4)),
            child: Directionality(
              textDirection: ['ar', 'he'].contains(locale)
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: child!,
            ),
          ),
          home: ExplorePage(store: await seeded()),
        ),
      );
      await tester.pumpAndSettle();
      final settings = find.byKey(const ValueKey('agent-settings'));
      await tester.scrollUntilVisible(
        settings,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(settings);
      await tester.pumpAndSettle();
      for (final key in ['researchSourcesHint', 'demoHint', 'promptNotice']) {
        final hint = find.text(L10n.t(key));
        await tester.scrollUntilVisible(
          hint,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(hint.hitTestable(), findsOneWidget, reason: locale);
      }
      final heading = find.text(L10n.t('researchOptions'));
      await tester.ensureVisible(heading);
      await tester.pumpAndSettle();
      await tester.tap(heading);
      await tester.pumpAndSettle();
      for (final key in [
        'reportScheduleFee',
        'feedFrequencyHint',
        'feedAlertsHint',
        'autoNewsHint',
        'reportAlertHint',
      ]) {
        final help = find.text(L10n.t(key));
        await tester.ensureVisible(help);
        await tester.pumpAndSettle();
        expect(help.hitTestable(), findsOneWidget, reason: locale);
      }
      expect(tester.takeException(), isNull, reason: locale);
      await tester.pageBack();
      await tester.pumpAndSettle();
      for (final key in ['exploreFeed', 'exploreModel']) {
        await tester.tap(find.byKey(const ValueKey('explore-settings')));
        await tester.pumpAndSettle();
        final link = find.text(L10n.t(key));
        expect(link.hitTestable(), findsOneWidget, reason: locale);
        final style = tester.widget<Text>(link).style!;
        final icon = tester.widget<Icon>(
          find.byIcon(
            key == 'exploreFeed' ? Icons.rss_feed : Icons.hub_outlined,
          ),
        );
        expect(icon.color, style.color);
        expect(icon.size, 20);
        expect(style.fontSize, 15);
        expect(style.fontWeight, FontWeight.w400);
        await tester.tap(link);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey("new-researcher")),
          findsNothing,
          reason: locale,
        );
        if (key == 'exploreModel') {
          final guide = find.text(L10n.t('modelUsageGuide'));
          expect(find.text(L10n.t('modelUsageWhen')), findsNothing);
          await tester.ensureVisible(guide);
          await tester.pumpAndSettle();
          await tester.tap(guide);
          await tester.pumpAndSettle();
          for (final item in [
            'modelUsageWhen',
            'modelUsageFree',
            'modelUsageSave',
            'callsInfo',
          ]) {
            final row = find.text(L10n.t(item));
            await tester.ensureVisible(row);
            await tester.pumpAndSettle();
            expect(row, findsOneWidget, reason: locale);
          }
        }
        expect(tester.takeException(), isNull, reason: locale);
        await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
        await tester.pumpAndSettle();
      }
    }
  });

  test(
    'multiple models survive SQLite reload and independent removal',
    () async {
      final directory = await Directory.systemTemp.createTemp('model-list-');
      addTearDown(() => directory.delete(recursive: true));
      final store = SqliteResearchStore(directory: directory);
      const first = ModelProfile(service: ModelService.openAI, model: 'first');
      const second = ModelProfile(
        service: ModelService.gemini,
        model: 'second',
      );
      final a = ResearchAgent(
        id: 'one',
        name: 'one',
        profile: first,
        notes: [ResearchNote('memo', DateTime.now(), remember: true)],
      );
      await store.save([a], models: [first, second]);
      expect((await store.loadModels()).map((m) => m.model), [
        'first',
        'second',
      ]);
      final restored = (await store.load()).single;
      expect(restored.profile.model, 'first');
      final switched = restored.copyWith(profile: second);
      expect(switched.notes.single.remember, isFalse);
      await store.save([switched]);
      expect((await store.loadModels()).length, 2);
      await store.save([], models: [second]);
      expect((await store.loadModels()).single.model, 'second');
    },
  );

  testWidgets(
    'agent settings select a shared model and deletion unlinks all users',
    (tester) async {
      final store = _TestedStore();
      const p = ModelProfile(service: ModelService.openAI, model: 'gpt-test');
      await store.save(
        [
          ResearchAgent(id: 'a', name: 'Alpha'),
          ResearchAgent(id: 'b', name: 'Beta', profile: p),
        ],
        models: [p],
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(store: store),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        if (f.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            f,
            280,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.text('智能体设置'));
      await tap(find.text('使用模型'));
      expect(find.text('AI 模型'), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      await tap(find.text('gpt-test'));
      expect(find.text('OpenAI · gpt-test'), findsOneWidget);
      expect((await store.load()).first.profile.service, ModelService.rules);
      await tap(find.text('保存'));
      expect((await store.load()).every((a) => a.profile.matches(p)), isTrue);
      await tap(find.byKey(const ValueKey('explore-settings')));
      await tap(find.text('AI 模型'));
      expect(find.text('Alpha'), findsNothing);
      expect(find.text('gpt-test'), findsOneWidget);
      await tap(find.byIcon(Icons.delete_outline));
      expect(find.text('OpenAI · gpt-test'), findsOneWidget);
      expect(find.text('删除模型'), findsOneWidget);
      expect(find.text('同时删除 API 密钥，包括已同步的副本。'), findsOneWidget);
      expect(find.text('Alpha，Beta'), findsOneWidget);
      expect(find.text('仅解除关联'), findsOneWidget);
      await tap(find.text('取消'));
      expect(await store.loadModels(), hasLength(1));
      await tap(find.byIcon(Icons.delete_outline));
      await tap(find.text('删除').last);
      expect((await store.load()).map((a) => a.id), ['a', 'b']);
      expect(await store.loadModels(), isEmpty);
      expect(
        (await store.load()).every(
          (a) => a.profile.service == ModelService.rules,
        ),
        isTrue,
      );
    },
  );

  testWidgets('long subscription URLs wrap and notes stay outside the border', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.4)),
          child: child!,
        ),
        home: ExplorePage(store: await seeded()),
      ),
    );
    await tester.pumpAndSettle();
    for (final f in [
      find.byKey(const ValueKey('explore-settings')),
      find.text('资讯源'),
      find.byKey(const ValueKey('feed-manual')),
      find.text('公司行动'),
    ]) {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }
    final field = find.byKey(const ValueKey('feed-company')).last;
    final url = 'https://example.com/${'company-research/' * 12}news.xml';
    await tester.enterText(field, url);
    await tester.pumpAndSettle();
    final input = tester.widget<TextField>(
      find.descendant(of: field, matching: find.byType(TextField)),
    );
    expect(input.controller!.text, url);
    expect(find.text('备注 · —'), findsOneWidget);
    expect(input.maxLines, 3);
    expect(input.decoration!.labelText, isNull);
    final note = tester.widget<TextField>(
      find.byWidgetPredicate((w) => w is TextField && w.maxLength == 48),
    );
    final standard = appInputDecoration();
    for (final field in [input, note]) {
      final decoration = field.decoration!;
      expect(decoration.enabledBorder, standard.enabledBorder);
      expect(decoration.focusedBorder, standard.focusedBorder);
      expect(decoration.errorBorder, standard.errorBorder);
      expect(decoration.focusedErrorBorder, standard.focusedErrorBorder);
    }
    await tester.enterText(field, 'http://example.com/feed');
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('operationInvalidData')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'model comes first, stocks follow description, grouped sources start collapsed',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(store: await seeded()),
        ),
      );
      await tester.pumpAndSettle();
      final settings = find.text('智能体设置');
      await tester.ensureVisible(settings);
      await tester.tap(settings);
      await tester.pumpAndSettle();
      final sources = find.text('关联资讯源');
      for (final name in ['智能体名称', '研究目标']) {
        final input = find.descendant(
          of: find.byKey(ValueKey(name)),
          matching: find.byType(TextField),
        );
        final field = tester.widget<TextField>(input);
        expect(field.style, TextStyles.inputText);
        expect(field.decoration!.labelText, isNull);
        expect(
          field.decoration!.enabledBorder,
          appInputDecoration().enabledBorder,
        );
        final label = find.text(name);
        expect(
          tester.getTopLeft(input).dx,
          closeTo(tester.getTopLeft(label).dx, 0.5),
        );
        expect(
          tester.getTopLeft(input).dy - tester.getBottomLeft(label).dy,
          closeTo(AppFormSpacing.label, 0.5),
        );
      }
      final branches = find.text('研究分支');
      final stocks = find.text('关联股票');
      final refresh = find.text('自动化与提醒');
      final prompts = find.byKey(const ValueKey('agent-prompts'));
      expect(
        tester.getTopLeft(sources).dy,
        lessThan(tester.getTopLeft(refresh).dy),
      );
      expect(
        tester.getTopLeft(refresh).dy,
        lessThan(tester.getTopLeft(prompts).dy),
      );
      expect(branches, findsNothing);
      expect(
        tester.getTopLeft(stocks).dy,
        lessThan(tester.getTopLeft(sources).dy),
      );
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('研究目标'))).dy,
        lessThan(tester.getTopLeft(stocks).dy),
      );
      final model = find.byKey(const ValueKey('choose-model'));
      final heading = find.text('使用模型');
      expect(
        tester.getTopLeft(heading).dx,
        closeTo(tester.getTopLeft(stocks).dx, 0.5),
      );
      expect(find.text('请选择已通过测试的模型'), findsOneWidget);
      expect(find.text('已关闭'), findsNothing);
      expect(
        tester.getTopLeft(model).dy,
        lessThan(tester.getTopLeft(find.byKey(const ValueKey('智能体名称'))).dy),
      );
      final reuse = find.byKey(const ValueKey('reuse-reports'));
      expect(tester.widget<SwitchListTile>(reuse).value, isTrue);
      expect(find.byType(Switch), findsOneWidget);
      expect(find.text('Federal Reserve'), findsNothing);
      final sourceHint = find.text(L10n.t('researchSourcesHint'));
      expect(sourceHint, findsOneWidget);
      await tester.ensureVisible(sources);
      await tester.pumpAndSettle();
      await tester.tap(sources);
      await tester.pumpAndSettle();
      expect(sourceHint, findsOneWidget);
      for (final title in [
        '已关联',
        'Federal Reserve',
        'U.S. BEA',
        '其他已入库',
        '并购与竞争',
        'AI 与半导体',
      ]) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text('DSIT · NVIDIA'), findsNothing);
      expect(find.text('资讯源 · 3'), findsAtLeastNWidgets(2));
      await tester.ensureVisible(find.text('AI 与半导体'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('AI 与半导体'));
      await tester.pumpAndSettle();
      expect(find.text('DSIT · NVIDIA'), findsOneWidget);
      expect(find.byType(Switch), findsOneWidget);
      expect(tester.widget<SwitchListTile>(reuse).value, isTrue);
      expect(find.text('自动刷新资讯'), findsNothing);
      await tester.ensureVisible(refresh);
      await tester.pumpAndSettle();
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('demoHint')), findsOneWidget);
      final panel = find.byKey(const ValueKey('refresh-reminders'));
      final intervals = tester.widgetList<ChoiceChip>(
        find.descendant(of: panel, matching: find.byType(ChoiceChip)),
      );
      expect(intervals.where((chip) => chip.selected), hasLength(1));
      expect(intervals.where((chip) => !chip.selected), isNotEmpty);
      for (final chip in intervals) {
        expect(chip.backgroundColor, AppColors.surfaceMuted);
        expect(chip.selectedColor, AppColors.primaryButton);
        expect(
          chip.labelStyle!.color,
          chip.selected ? AppColors.onAccent : AppColors.textPrimary,
        );
        expect(chip.side, BorderSide.none);
      }
      expect(
        find.descendant(of: panel, matching: find.text('自动刷新资讯')),
        findsOneWidget,
      );
      expect(find.descendant(of: panel, matching: branches), findsNothing);
      expect(
        find.descendant(of: panel, matching: find.byType(Switch)),
        findsNWidgets(4),
      );
      Finder row(String label) => find.byKey(ValueKey(label));
      Switch control(String label) => tester.widget<Switch>(
        find.descendant(of: row(label), matching: find.byType(Switch)),
      );
      Future<void> change(String label) async {
        await Scrollable.ensureVisible(
          tester.element(row(label)),
          alignment: .45,
        );
        await tester.pumpAndSettle();
        await tester.tap(row(label));
        await tester.pumpAndSettle();
      }

      await change('feedAlerts');
      await change('autoFeeds');
      expect(control('feedAlerts').value, isTrue);
      expect(row('feed-hours-1'), findsNothing);
      double topOffset(String kind, Finder child) {
        final tile = row('auto-$kind');
        return tester
                .getTopLeft(find.descendant(of: tile, matching: child))
                .dy -
            tester.getTopLeft(tile).dy;
      }

      final title = find.text(L10n.t('autoReport'));
      final toggle = find.byType(Switch);
      final titleY = topOffset('news', title);
      final switchY = topOffset('news', toggle);
      void checkAnchors(String kind) {
        expect(topOffset(kind, title), closeTo(titleY, 0.01));
        expect(topOffset(kind, toggle), closeTo(switchY, 0.01));
      }

      await change('auto-news');
      await change('notify-news');
      await change('repeat-true');
      await change('report-day-1');
      await change('automation-combined');
      checkAnchors('combined');
      expect(control('auto-combined').value, isFalse);
      await change('notify-combined');
      await change('automation-trend');
      checkAnchors('trend');
      expect(control('notify-trend').value, isFalse);
      await change('auto-trend');
      await change('automation-news');
      expect(control('auto-news').value, isTrue);
      expect(control('notify-news').value, isTrue);
      expect(tester.widget<ChoiceChip>(row('report-day-1')).selected, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'new agents save without credentials; explicit opt-out survives reload',
    (t) async {
      L10n.applyLanguage('zh');
      final store = MemoryResearchStore();
      final presets = researchPresets(L10n.t, alerts: true);
      for (final p in presets) {
        expect(p.plan.alerts, isTrue);
        expect(p.plan.hours, 3);
        expect(p.plan.paused, isFalse);
        expect(p.plan.hasReports, isFalse);
      }
      await store.save(presets);
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(store: store),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        if (f.evaluate().isEmpty) {
          await t.scrollUntilVisible(
            f,
            250,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await Scrollable.ensureVisible(t.element(f), alignment: .45);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('agent-settings')));
      await tap(find.text(L10n.t('researchOptions')));
      await tap(find.byKey(const ValueKey('feedAlerts')));
      await tap(find.text(L10n.t('btnSave')));
      expect((await store.load()).first.plan.alerts, isFalse);
      await tap(find.byKey(const ValueKey('new-researcher')));
      await tap(find.byKey(const ValueKey('agent-entry-blank')));
      expect(find.text(L10n.t('researchTemplate')), findsNothing);
      await t.enterText(find.byKey(ValueKey(L10n.t('agentName'))), '未绑定模型');
      await t.pumpAndSettle();
      await tap(find.text(L10n.t('btnSave')));
      final saved = await store.load();
      expect(saved.last.name, '未绑定模型');
      expect(saved.last.profile.remote, isFalse);
      expect(saved.last.plan.hasReports, isFalse);
      expect(saved.first.plan.alerts, isFalse);
    },
  );

  testWidgets('智能体角标按网址独立计数，切换和再次点击只清除当前智能体', (tester) async {
    final desk = ResearchDesk(transient: true);
    final store = _TestedStore();
    await store.save([
      ResearchAgent(id: 'alpha', name: 'Alpha'),
      ResearchAgent(id: 'beta', name: 'Beta'),
    ]);
    final a = desk.journal('alpha'), b = desk.journal('beta');
    a.unread.addAll({'a': 1, 'alias': 2, 'other': 3});
    a.feedKeys.addAll({'a': 'shared', 'alias': 'shared'});
    b.unread['b'] = 4;
    b.feedKeys['b'] = 'shared';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.dark),
        home: ExplorePage(store: store, desk: desk),
      ),
    );
    await tester.pumpAndSettle();
    Finder badge(String id) => find.byKey(ValueKey('agent-unread-$id'));
    Finder count(String id, String n) =>
        find.descendant(of: badge(id), matching: find.text(n));
    expect(count('alpha', '2'), findsOneWidget);
    expect(count('beta', '1'), findsOneWidget);
    expect(desk.unreadSourceCount, 2);
    Finder choice(String id) => find.byKey(ValueKey('agent-choice-$id'));
    final alphaRect = tester.getRect(choice('alpha'));
    final betaRect = tester.getRect(choice('beta'));
    void expectStableButtons() {
      expect(tester.getRect(choice('alpha')), alphaRect);
      expect(tester.getRect(choice('beta')), betaRect);
    }

    await tester.tap(badge('beta'), warnIfMissed: false);
    await tester.pump();
    expectStableButtons();
    await tester.pumpAndSettle();
    expect(badge('beta'), findsNothing);
    expect(count('alpha', '2'), findsOneWidget);
    expect(desk.unreadSourceCount, 2);
    expect(find.byKey(const ValueKey('researcher-beta')), findsOneWidget);
    b.unread.addAll({for (var i = 0; i < 100; i++) 'feed-$i': i + 10});
    await desk.markSourceRead('alpha', 'alias', 2);
    await tester.pumpAndSettle();
    expect(count('beta', '99+'), findsOneWidget);
    expectStableButtons();
    await tester.tap(find.byKey(const ValueKey('agent-choice-beta')));
    await tester.pumpAndSettle();
    expect(badge('beta'), findsNothing);
    expect(count('alpha', '2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agent-choice-alpha')));
    await tester.pumpAndSettle();
    expect(badge('alpha'), findsNothing);
    expect(desk.unreadSourceCount, 0);
    expectStableButtons();
  });

  test(
    'batch deletion preserves newer agents and never reseeds an empty store',
    () async {
      final dir = await Directory.systemTemp.createTemp('agent-delete-');
      addTearDown(() => dir.delete(recursive: true));
      final store = SqliteResearchStore(directory: dir);
      final agents = [
        for (final id in ['first', 'second', 'new'])
          ResearchAgent(id: id, name: id),
      ];
      await store.save(agents, library: initialLibrary(agents));
      final library = await store.loadLibrary(agents);
      await store.deleteAgents({'first', 'second'});
      expect((await store.load()).single.id, 'new');
      await store.deleteAgents({'new'});
      expect(await store.load(), isEmpty);
      expect(await store.initialized(), isTrue);
      expect(await store.loadLibrary([]), library);
    },
  );

  testWidgets(
    'agent selection clears on search and only confirmed agents are removed',
    (t) async {
      L10n.applyLanguage('zh');
      final store = _TestedStore();
      await store.save([
        for (var i = 0; i < 3; i++) ResearchAgent(id: 'a$i', name: '项目$i'),
      ]);
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.dark),
          home: ExplorePage(store: store),
        ),
      );
      await t.pumpAndSettle();
      Finder key(String id) => find.byKey(ValueKey(id));
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap(key('find-agent'));
      await tap(key('select-agents'));
      await tap(key('agent-entry-a0'));
      await t.enterText(key('agent-search'), '项目1');
      await t.pumpAndSettle();
      expect(t.widget<TextButton>(key('delete-agents')).onPressed, isNull);
      await t.enterText(key('agent-search'), '');
      await t.pumpAndSettle();
      await tap(key('agent-entry-a0'));
      await tap(key('agent-entry-a2'));
      await tap(key('delete-agents'));
      expect(find.text(L10n.t('deleteAgentsWarning')), findsOneWidget);
      await tap(find.text(L10n.t('btnCancel')).last);
      expect(await store.load(), hasLength(3));
      await tap(key('delete-agents'));
      await tap(find.text(L10n.t('btnDelete')).last);
      expect((await store.load()).single.id, 'a1');
      expect(key('researcher-a1'), findsOneWidget);
    },
  );

  testWidgets(
    'agents scroll horizontally and require taps, templates reuse settings without notes',
    (tester) async {
      L10n.applyLanguage('zh');
      await tester.binding.setSurfaceSize(const Size(375, 812));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = _TestedStore();
      const model = ModelProfile(
        service: ModelService.openAI,
        model: 'gpt-test',
      );
      final plan = researchPresets(L10n.t).last.plan;
      final source = ResearchAgent(
        id: 'custom',
        name: '芯片跟踪',
        profile: model,
        webResearch: true,
        prompts: const AgentPrompts(overrides: {PromptKind.role: '芯片研究员'}),
        notes: [ResearchNote('private', DateTime.utc(2026), origin: 1)],
        plan: ResearchPlan(
          stocks: plan.stocks,
          subscriptions: plan.sources,
          description: '测试说明',
          hours: 6,
          alerts: true,
          reports: const {
            ReportKind.combined: ReportSchedule(enabledSince: 1, notify: true),
          },
          paused: true,
        ),
      );
      await store.save(
        [
          for (var i = 0; i < 6; i++) ResearchAgent(id: 'a$i', name: '研究项目$i'),
          source,
        ],
        models: [model],
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(store: store),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> swipe(int dx) async {
        await tester.dragFrom(const Offset(180, 355), Offset(dx.toDouble(), 0));
        await tester.pumpAndSettle();
      }

      await swipe(-120);
      expect(find.byKey(const ValueKey('researcher-a0')), findsOneWidget);
      final first = find.byKey(const ValueKey('agent-choice-a0'));
      final last = find.byKey(const ValueKey('agent-choice-custom'));
      expect(tester.getTopLeft(last).dy, tester.getTopLeft(first).dy);
      await tester.drag(first, const Offset(-640, 0));
      await tester.pumpAndSettle();
      expect(last.hitTestable(), findsOneWidget);
      expect(find.byKey(const ValueKey('researcher-a0')), findsOneWidget);
      final visible = find.byKey(const ValueKey('agent-choice-a5'));
      final original = tester.getRect(visible);
      final element = tester.element(visible);
      await tester.tap(visible);
      await tester.pump();
      expect(tester.getRect(visible), original);
      await tester.pumpAndSettle();
      expect(tester.element(visible), same(element));
      expect(tester.getRect(visible), original);
      await tester.tap(find.text(source.name));
      await tester.pumpAndSettle();
      expect(tester.getRect(visible), original);
      await swipe(-120);
      expect(find.byKey(const ValueKey('researcher-custom')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('new-researcher')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('agent-copy')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('agent-entry-preset.us-macro')),
        findsNothing,
      );
      expect(find.text(L10n.t('researchTemplateHint')), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('agent-search')),
        source.name,
      );
      await tester.pumpAndSettle();
      final chip = find.byKey(const ValueKey('agent-entry-saved.custom'));
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(find.text('芯片跟踪 2'), findsOneWidget);
      expect(find.text(L10n.t('researchTemplate')), findsNothing);
      final save = find.text('保存');
      await tester.scrollUntilVisible(
        save,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      final agents = await store.load();
      expect(agents, hasLength(8));
      final copy = agents.last;
      expect(copy.id, isNot(source.id));
      expect(copy.plan.sources, source.plan.sources);
      expect(copy.plan.description, source.plan.description);
      expect(copy.plan.stocks, source.plan.stocks);
      expect(copy.plan.hours, 6);
      expect(copy.plan.paused, isTrue);
      expect(copy.plan.alerts, isFalse);
      expect(copy.plan.reports, isEmpty);
      expect(agents[6].plan.hasReports, isTrue);
      expect(copy.profile.matches(model), isTrue);
      expect(copy.webResearch, isTrue);
      expect(copy.prompts[PromptKind.role], '芯片研究员');
      expect(copy.notes, isEmpty);
      expect(agents[6].notes.single.text, 'private');
      expect(
        find.byKey(ValueKey('agent-choice-${copy.id}')).hitTestable(),
        findsOneWidget,
      );
    },
  );

  testWidgets('local agent privacy, model preference, notes and isolation', (
    tester,
  ) async {
    final store = _TestedStore();
    const model = ModelProfile(service: ModelService.openAI, model: 'gpt-test');
    await store.save(
      researchPresets(L10n.t),
      models: [
        model,
        const ModelProfile(service: ModelService.openAI, model: 'unverified'),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.dark),
        home: ExplorePage(store: store),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder f) async {
      if (f.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          f,
          250,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> save() => tap(find.text('保存'));
    for (final name in ['美国宏观', '公司分析', 'AI 半导体']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(find.text('数据权限'), findsNothing);
    expect(find.text('我的智能体'), findsOneWidget);
    await tap(find.text('智能体设置'));
    final promptGroup = find.byKey(const ValueKey('agent-prompts'));
    await tap(promptGroup);
    expect(find.text('趋势报告提示词'), findsOneWidget);
    final trend = find.byKey(const ValueKey('prompt-trend'));
    String trendText() => tester.widget<TextField>(trend).controller!.text;
    expect(trendText(), L10n.t('defaultTrend'));
    await tester.enterText(trend, '按事件时间比较');
    await tester.pumpAndSettle();
    L10n.applyLanguage('en');
    await tester.pumpAndSettle();
    expect(trendText(), '按事件时间比较');
    for (final kind in [
      PromptKind.role,
      PromptKind.source,
      PromptKind.combined,
    ]) {
      final field = find.byKey(ValueKey('prompt-${kind.name}'));
      expect(
        tester.widget<TextField>(field).controller!.text,
        researchPresets(L10n.t).first.prompts[kind],
      );
    }
    await tap(find.byKey(const ValueKey('reset-trend')));
    expect(trendText(), L10n.t('defaultTrend'));
    L10n.applyLanguage('zh');
    await tester.pumpAndSettle();
    expect(trendText(), L10n.t('defaultTrend'));
    await tap(promptGroup);
    await tester.enterText(find.byKey(const ValueKey('智能体名称')), '美国宏观跟踪');
    await tester.pump();
    await save();
    final renamed = (await store.load()).first;
    expect(renamed.name, '美国宏观跟踪');
    expect(renamed.profile.remote, isFalse);
    await tap(find.text('智能体设置'));
    await tap(find.text('使用模型'));
    expect(find.text('已关闭'), findsNothing);
    expect(find.text('unverified'), findsNothing);
    await tap(find.text('gpt-test'));
    await save();
    expect((await store.load()).first.name, '美国宏观跟踪');
    expect(find.text('AI 模型'), findsNothing);
    await tap(find.byKey(const ValueKey('explore-settings')));
    expect(find.textContaining('已配置模型'), findsNothing);
    expect(
      tester.getTopLeft(find.text('AI 模型')).dy,
      lessThan(tester.getTopLeft(find.text('资讯源')).dy),
    );
    await tap(find.text('AI 模型'));
    expect(find.byKey(const ValueKey('catalog')), findsOneWidget);
    expect(find.text('搜索并添加模型'), findsOneWidget);
    expect(find.text('我的智能体'), findsNothing);
    expect(find.textContaining('已配置模型'), findsOneWidget);
    await tap(find.byIcon(Icons.arrow_back_ios_new));
    expect(find.byKey(const ValueKey('add-note')), findsNothing);
    final history = find.byKey(const ValueKey('report-history'));
    expect(history, findsOneWidget);
    expect(
      find.descendant(
        of: history,
        matching: find.text(L10n.t('historySearch')),
      ),
      findsOneWidget,
    );
    expect(find.text('历史报告 · 0'), findsNothing);
    await tap(history);
    expect(find.byKey(const ValueKey('history-search')), findsOneWidget);
    expect(find.byKey(const ValueKey('history-reviewed')), findsNothing);
    await tap(find.byKey(const ValueKey('report-type-combined')));
    expect(find.text(L10n.t('profitNoData')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(find.byKey(const ValueKey('new-researcher')));
    await tap(find.byKey(const ValueKey('agent-copy')));
    await tap(find.byKey(const ValueKey('agent-entry-saved.preset.company')));
    expect(find.text(L10n.t('researchTemplate')), findsNothing);
    await tap(find.text('使用模型'));
    await tap(find.text('gpt-test'));
    expect(find.text('公司分析 2'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('智能体名称')), 'second');
    await tester.pump();
    await save();
    expect(find.text('secret'), findsNothing);
    expect(find.text('my note'), findsNothing);
    expect((await store.load()).last.profile.matches(model), isTrue);
    expect((await store.load()).last.plan.stocks.map((s) => s.code), [
      'AAPL',
      'MSFT',
      'KO',
    ]);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('agent-settings')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('数据与隐私'), findsNothing);
    expect(find.text(L10n.t('researchDisclaimer')), findsNothing);
    expect(find.textContaining('Open Government Licence'), findsNothing);
    expect(find.text('GOV.UK'), findsNothing);
    expect(find.text('Federal Reserve Board'), findsNothing);
    expect(find.text('U.S. Bureau of Economic Analysis'), findsNothing);
  });
}
