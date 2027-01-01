import 'package:assets/widgets/common/app_settings_menu.dart';

import 'dart:async';

import 'package:assets/widgets/common/app_option_tile.dart';
import 'package:assets/widgets/common/app_ui.dart';

import 'package:assets/ai/storage/article_cache.dart';
import 'package:assets/ai/storage/headline_translations.dart';

import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_failure.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/feeds/company_agents.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/models/model_calls.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/storage/research_database.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/detail_panel.dart';
import 'package:assets/widgets/common/empty_state_widget.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:assets/widgets/explore/explore_page.dart';
import 'package:assets/widgets/explore/report_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Archive extends ResearchArchive {
  _Archive() : super(const ResearchDatabase(null));
  @override
  Future<FeedBatch?> sharedBatch(
    String agent,
    FeedSource feed,
    int checked, {
    required bool manual,
    required int interval,
  }) async => null;
  @override
  Future<ArticleIndex> articleIndex(
    String id,
    List<PublicEvidence> events,
  ) async => {};
  @override
  Future<Map<String, String>> reportIndex(String id) async => {};
  @override
  Future<({int added, int corrected})> updatedCandidates(
    String agent,
    List<PublicEvidence> items,
    DateTime since,
  ) async => (added: items.length, corrected: 0);
  @override
  Future<
    ({
      Set<String> stories,
      int updates,
      int added,
      List<PublicEvidence> accepted,
    })
  >
  ingest(
    ResearchAgent agent,
    String origin,
    List<PublicEvidence> batch,
    Map<String, String> bodies,
    int now, {
    FeedSource? scheduledFeed,
    String? feedKey,
    Map<String, String> guids = const {},
    bool manual = false,
  }) async =>
      (stories: <String>{}, updates: 0, added: batch.length, accepted: batch);

  final MemoryEntry row = (
    event: (
      id: 'story',
      version: 1,
      branch: ResearchBranch.company,
      publishedAt: DateTime(2026),
      source: Uri.parse('https://example.org/story'),
      fact: 'Story title',
    ),
    body: '',
    sequence: 1,
    corrected: false,
  );
  @override
  Future<Map<String, Journal>> load({bool includeReports = true}) async => {};
  @override
  Future<List<MemoryEntry>> versions(String id, String event) async => [
    row,
    (
      event: (
        id: row.event.id,
        version: 0,
        branch: row.event.branch,
        publishedAt: DateTime(2025),
        source: Uri.parse('https://www.gov.uk/example'),
        fact: 'Original title',
      ),
      body: '',
      sequence: 0,
      corrected: false,
    ),
  ];
  Completer<bool>? pending;
  Completer<MemoryReview>? pendingSearch;
  @override
  Future<bool> current(
    String id,
    List<PublicEvidence> packet, {
    bool ignoreMissing = false,
  }) => pending?.future ?? Future.value(true);
  @override
  Future<MemoryReview> review(
    ResearchAgent agent, {
    String query = '',
    int days = 90,
    int limit = 40,
    ReportLinkFilter filterBy = ReportLinkFilter.all,
    DateTime? now,
  }) async => query.isNotEmpty && pendingSearch != null
      ? pendingSearch!.future
      : MemoryReview(
          entries: filterBy.matches(true) ? [row] : [],
          bins: [1],
          sources: {'example.org': 1},
          sinceReport: null,
          current: 1,
          linked: 1,
          previous: 0,
          revisions: 0,
          cursor: 1,
          tracking: [],
          packet: [row.event],
          days: days,
          boundary: DateTime(2026),
        );
}

class _ReadyStore extends MemoryResearchStore {
  @override
  Future<bool> isModelReady(ModelProfile model) async => model.remote;
}

class _Desk extends ResearchDesk {
  _Desk({Future<List<PublicEvidence>> Function(FeedSource)? fetch})
    : super(fetcher: fetch ?? (_) async => []);

  void clearReports(String id) {
    journal(id).reports.clear();
    notifyListeners();
  }

  final _archive = _Archive();
  @override
  _Archive get archive => _archive;
}

class _ReadingDesk extends ResearchDesk {
  _ReadingDesk() : super(transient: true);
  @override
  HeadlineTranslations get headlines => _translations;
  final _translations = HeadlineTranslations(
    null,
    translate: (texts, lang) async => {
      if (lang.startsWith('en') && texts.contains('新增订单0'))
        '新增订单0': 'More orders',
    },
  );
}

void main() {
  testWidgets('投研宽屏在右栏打开详情，切换智能体后重置为对应历史', (t) async {
    await t.runAsync(CompanyAgent.load);
    await t.binding.setSurfaceSize(const Size(768, 1024));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final store = MemoryResearchStore();
    await store.save([
      ResearchAgent(id: 'one', name: 'First'),
      ResearchAgent(id: 'two', name: 'Second'),
    ]);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExplorePage(home: true, store: store, desk: _Desk()),
        ),
      ),
    );
    await t.pumpAndSettle();
    Finder key(String k) => find.byKey(ValueKey(k));
    for (final entry in ['open-news', 'research-memory', 'agent-settings']) {
      await t.ensureVisible(key(entry));
      await t.tap(key(entry));
      await t.pumpAndSettle();
      expect(
        t.getRect(key('explore-back')).left,
        greaterThan(t.getRect(key(entry)).right),
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(key('history-search'), findsOneWidget);
    }
    await t.tap(key('open-news'));
    await t.pumpAndSettle();
    await t.tap(key('agent-choice-two'));
    await t.pumpAndSettle();
    expect(key('explore-back'), findsNothing);
    expect(key('history-search'), findsOneWidget);
  });

  testWidgets('独立投研入口的经济日历位于列表，齿轮包含投研设置和导入导出', (t) async {
    await t.runAsync(CompanyAgent.load);
    final store = MemoryResearchStore();
    await store.save([ResearchAgent(id: 'sample', name: 'Sample')]);
    await t.pumpWidget(
      MaterialApp(
        home: ExplorePage(store: store, desk: _Desk()),
      ),
    );
    await t.pumpAndSettle();
    final menu = t.widget<AppSettingsMenu>(
      find.byKey(const ValueKey('explore-settings')),
    );
    final labels = menu.entries.map((e) => e.$2).toList();
    expect(labels, [
      L10n.t('exploreModel'),
      L10n.t('exploreFeed'),
      if (labels.contains(L10n.t('translationSettings')))
        L10n.t('translationSettings'),
      if (labels.contains(L10n.t('reportDisplay'))) L10n.t('reportDisplay'),
      L10n.t('homeMenuImportExport'),
    ]);
    expect(find.text(L10n.t('blsCalendar')), findsOneWidget);
  });

  for (final language in ['en', 'ar', 'de', 'zh']) {
    testWidgets(
      'Impact section expands all rows and keeps localized evidence on a narrow $language screen',
      (t) async {
        L10n.applyLanguage(language);
        addTearDown(() => L10n.applyLanguage('zh'));
        t.view.physicalSize = const Size(340, 840);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        await t.runAsync(CompanyAgent.load);
        final desk = _ReadingDesk();
        final store = MemoryResearchStore();
        final agent = ResearchAgent(id: 'a', name: 'Research');
        await store.save([agent]);
        final event = _Archive().row.event;
        final report = ResearchReport(
          DateTime(2026),
          'model',
          [event],
          [
            (text: '原报告', evidenceIds: {event.id}),
            (text: '中间分析', evidenceIds: {event.id}),
            (text: '正文末段', evidenceIds: {event.id}),
          ],
          locale: 'zh-CN',
          impacts: StockImpact.parse(
            [
              for (var n = 0; n < 4; n++)
                {
                  'stock': switch (n) {
                    1 => {
                      'id': '105.MSFT',
                      'code': 'MSFT',
                      'name': 'Microsoft',
                    },
                    2 => {
                      'id': '105.AAPL',
                      'code': 'AAPL',
                      'name': 'Apple Inc',
                    },
                    3 => {'id': '105.GOOG', 'code': 'GOOG', 'name': 'Alphabet'},
                    _ => {
                      'id': '$n',
                      'name': '示例公司$n',
                      'alias': 'Example Research Holdings $n',
                      'code': 'ABC$n',
                    },
                  },
                  'direction': [
                    'positive',
                    'negative',
                    'neutral',
                    'uncertain',
                  ][n],
                  'severity': [3, 1, 0, null][n],
                  'horizon': '下季度',
                  'reason': '新增订单$n',
                  'risk': '风险$n',
                  'ids': [event.id],
                },
            ],
            cited: {event.id},
          ),
        );
        await desk.report(agent.id, report);
        await t.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(language == 'en' ? 1 : 1.35),
                ),
                child: Directionality(
                  textDirection: language == 'ar'
                      ? TextDirection.rtl
                      : TextDirection.ltr,
                  child: ExplorePage(
                    store: store,
                    desk: desk,
                    holdingName: (stock) => stock.id == '105.AAPL'
                        ? (L10n.currentLang == 'zh' ? '苹果公司' : 'Apple Inc.')
                        : null,
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        Future<void> tap(String id) async {
          final key = find.byKey(ValueKey(id));
          if (key.evaluate().isEmpty) {
            await t.scrollUntilVisible(
              key,
              180,
              scrollable: find.byType(Scrollable).first,
            );
          }
          await t.ensureVisible(key);
          await t.pumpAndSettle();
          await t.tap(key);
          await t.pumpAndSettle();
        }

        expect(find.text(L10n.t('viewCached')), findsOneWidget);
        await tap('view-original');
        expect(find.byKey(const ValueKey('report-result')), findsNothing);
        await t.pump(const Duration(seconds: 1));
        await t.pumpAndSettle();
        expect(find.text('正文末段'), findsNothing);
        await tap('toggle-analysis');
        expect(find.text('中间分析'), findsOneWidget);
        await tap('toggle-analysis');
        expect(find.text('中间分析'), findsNothing);
        await tap('toggle-analysis');
        final impacts = find.byKey(const ValueKey('report-impacts'));
        final heading = find.descendant(
          of: impacts,
          matching: find.text(L10n.t('stockImpactTitle')),
        );
        final subtitle = t.widget<ExpansionTile>(impacts).subtitle!;
        expect(
          t.getTopLeft(find.byWidget(subtitle)).dy,
          greaterThanOrEqualTo(t.getBottomLeft(heading).dy),
        );
        expect(impacts, findsOneWidget);
        expect(
          t.getTopLeft(impacts).dy,
          greaterThan(t.getBottomLeft(find.text('正文末段')).dy),
        );
        expect(find.text(L10n.t('impact_positive')), findsNothing);
        await tap('report-impacts');
        await t.ensureVisible(find.text('风险0'));
        await t.pumpAndSettle();
        await t.pump(const Duration(seconds: 1));
        await t.pumpAndSettle();
        expect(find.text(L10n.t('impact_positive')), findsOneWidget);
        expect(find.text('GOOG'), findsOneWidget);
        expect(find.text('GOOGL'), findsNothing);
        expect(find.text(language == 'zh' ? '谷歌' : 'Google'), findsOneWidget);
        for (var index = 0; index < 4; index++) {
          expect(find.text('风险$index'), findsOneWidget);
          final row = find.byKey(ValueKey('impact-$index'));
          expect(
            t.getSize(row).height,
            greaterThanOrEqualTo(AppOptionSpacing.height),
          );
        }
        expect(
          t.widget<Text>(find.text(L10n.t('impact_positive'))).style?.fontSize,
          TextStyles.bodyMedium.fontSize,
        );
        expect(
          find.text(language == 'zh' ? '示例公司0' : 'Example Research Holdings 0'),
          findsOneWidget,
        );
        expect(
          find.text(language == 'zh' ? '微软' : 'Microsoft'),
          findsOneWidget,
        );
        expect(
          find.text(language == 'zh' ? '苹果公司' : 'Apple Inc.'),
          findsOneWidget,
        );
        if (language == 'zh') {
          L10n.applyLanguage('en');
          await t.pumpAndSettle();
          expect(find.text('Microsoft'), findsOneWidget);
          expect(find.text('Apple Inc.'), findsOneWidget);
          expect(find.text('微软'), findsNothing);
          L10n.applyLanguage('zh');
          await t.pumpAndSettle();
          expect(find.text('微软'), findsOneWidget);
          expect(
            report.impacts
                .singleWhere((i) => i.stock.code == 'MSFT')
                .stock
                .name,
            'Microsoft',
          );
        }
        if (language == 'en') {
          expect(find.text('More orders'), findsOneWidget);
          await tap('toggle-headlines');
          expect(find.text('新增订单0'), findsOneWidget);
        }
        expect(find.byKey(const ValueKey('impact-more')), findsNothing);
        expect(find.text(L10n.t('impact_uncertain')), findsOneWidget);
        expect(find.text('新增订单1'), findsOneWidget);
        final header = find.descendant(
          of: impacts,
          matching: find.textContaining(L10n.t('stockImpactTitle')),
        );
        await t.ensureVisible(header);
        await t.pumpAndSettle();
        await t.tap(header);
        await t.pumpAndSettle();
        expect(find.text('新增订单1'), findsNothing);
        expect(find.text('GOOG'), findsNothing);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'language packs update only on demand and target can follow app again',
    (t) async {
      final desk = _ReadingDesk();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final requested = <String>[];
      var result = 'cancelled';
      messenger.setMockMethodCallHandler(exploreChannel, (call) async {
        if (call.method == 'prepareReadingTarget') {
          requested.add(call.arguments['target'] as String);
          return result;
        }
        if (call.method != 'readingLanguages') return null;
        final english = call.arguments['target'] == 'en';
        return [
          {'tag': 'en', 'name': 'English', 'selected': english},
          {'tag': 'zh-Hans', 'name': '简体中文', 'selected': !english},
          {
            'tag': 'ar',
            'name': 'Arabisch (Vereinigte Arabische Emirate)',
            'selected': false,
          },
        ];
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(exploreChannel, null),
      );
      L10n.applyLanguage('zh');
      final store = MemoryResearchStore();
      await store.save([
        ResearchAgent(
          id: "test",
          name: "Test",
          plan: const ResearchPlan(paused: true),
        ),
      ]);
      await t.pumpWidget(
        MaterialApp(
          home: ExplorePage(store: store, desk: desk),
        ),
      );
      await t.pumpAndSettle();
      Finder key(String k) => find.byKey(ValueKey(k));
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap(key('explore-settings'));
      await tap(find.text(L10n.t('translationSettings')));
      expect(requested, isEmpty);
      expect(key('reading-pack-en'), findsNothing);
      final picker = t.widget<ExpansionTile>(key('reading-target'));
      expect(picker.minTileHeight, AppOptionSpacing.height);
      expect(
        (picker.subtitle! as Padding).padding,
        const EdgeInsets.only(top: AppLayout.listItemGap),
      );
      expect(
        (picker.title as Text).style?.fontSize,
        TextStyles.bodyMedium.fontSize,
      );
      expect(
        t.getSize(key('reading-target')).height,
        t.getSize(key('auto-headlines')).height,
      );
      expect(
        t.getTopLeft(find.text(L10n.t('autoTranslateResearch'))).dx,
        closeTo(t.getTopLeft(find.text(L10n.t('readingTarget'))).dx, 1),
      );
      await tap(key('auto-headlines'));
      expect(desk.headlines.automatic, isFalse);
      await tap(key('reading-target'));
      expect(
        find.descendant(
          of: key('reading-target-'),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
      );
      await tap(key('reading-target-en'));
      expect(key('reading-target-en'), findsNothing);
      expect(requested, ['en']);
      expect(desk.headlines.target, isNull);
      result = 'ready';
      await tap(key('reading-target'));
      await tap(key('reading-target-en'));
      expect(desk.headlines.target, 'en');
      expect(key('reading-pack-en'), findsNothing);
      await tap(key('reading-target'));
      await tap(key('reading-target-'));
      expect(desk.headlines.target, isNull);
      expect(requested, ['en', 'en', L10n.currentLocale.toLanguageTag()]);
      await tap(key('reading-target'));
      await t.binding.setSurfaceSize(const Size(320, 900));
      addTearDown(() => t.binding.setSurfaceSize(null));
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(() => L10n.applyLanguage('zh'));
      for (final code in ['de', 'ar', 'zh']) {
        L10n.applyLanguage(code);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: code);
        expect(t.getSize(key('reading-target-ar')).height, greaterThan(48));
      }
    },
  );

  for (final newsOnly in [true, false]) {
    testWidgets(
      'stock shortcut (existing pane: $newsOnly) selects the owning agent and expands only the latest unread source',
      (t) async {
        final store = MemoryResearchStore();
        final desk = ResearchDesk(transient: true);
        const first = (
          address: 'https://example.org/a',
          branch: ResearchBranch.company,
          purpose: 'First source',
        );
        const second = (
          address: 'https://example.org/b',
          branch: ResearchBranch.company,
          purpose: 'Second source',
        );
        final one = FeedSource(first.address, first.branch).id;
        final two = FeedSource(second.address, second.branch).id;
        await store.save([
          ResearchAgent(
            id: 'other',
            name: 'Other',
            plan: const ResearchPlan(paused: true, subscriptions: [first]),
          ),
          ResearchAgent(
            id: 'target',
            name: 'Target',
            plan: const ResearchPlan(
              paused: true,
              subscriptions: [first, second],
            ),
          ),
        ]);
        desk.journal('target').unread.addAll({one: 1, two: 2});
        await t.pumpWidget(
          MaterialApp(
            home: ExplorePage(
              store: store,
              desk: desk,
              initialNews: desk.latestUnread,
              destinationOnly: newsOnly,
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('Second source'), findsOneWidget);
        final tiles = t.widgetList<ExpansionTile>(find.byType(ExpansionTile));
        expect(tiles.first.key, PageStorageKey(two));
        expect(tiles.first.initiallyExpanded, isTrue);
        expect(desk.latestUnread, (agentId: 'target', sourceId: one));
        await t.ensureVisible(find.text('First source'));
        await t.tap(find.text('First source'));
        await t.pumpAndSettle();
        expect(desk.latestUnread, isNull);
      },
    );
  }
  testWidgets(
    'English workspace opens a Chinese report with localized defaults and original prompts',
    (t) async {
      L10n.applyLanguage('zh');
      addTearDown(() => L10n.applyLanguage('zh'));
      final desk = ResearchDesk(transient: true);
      final store = MemoryResearchStore();
      final agent = ResearchAgent(id: 'test', name: 'Research');
      await store.save([agent]);
      final saved = agent.analysisPrompts.snapshot(PromptKind.combined);
      final report = ResearchReport(
        DateTime(2026),
        'model',
        [_Archive().row.event],
        [
          (text: '原报告', evidenceIds: {'story'}),
        ],
        prompts: saved,
      );
      await desk.report(agent.id, report);
      L10n.applyLanguage('en');
      await t.pumpWidget(
        MaterialApp(
          home: ExplorePage(store: store, desk: desk),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(String id) async {
        final finder = find.byKey(ValueKey(id));
        if (finder.evaluate().isEmpty) {
          await t.scrollUntilVisible(
            finder,
            200,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await t.ensureVisible(finder);
        await t.pumpAndSettle();
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      expect(find.byKey(const ValueKey('latest-report')), findsOneWidget);
      await tap('view-original');
      expect(
        find.text("${L10n.t('promptRole')} · ${L10n.t('promptCombined')}"),
        findsOneWidget,
      );
      await tap('report-prompts');
      expect(find.text(L10n.t('defaultCombined')), findsOneWidget);
      await tap('original-report-prompts');
      expect(find.text(saved.task), findsOneWidget);
      expect(desk.journal(agent.id).reports.single, report);
    },
  );

  testWidgets(
    'double taps open one news page and settings return to that page',
    (t) async {
      L10n.applyLanguage('zh');
      final store = _ReadyStore();
      await store.save([
        ResearchAgent(
          id: 'navigation',
          name: 'Research',
          plan: const ResearchPlan(paused: true, subscriptions: []),
        ),
      ]);
      await t.pumpWidget(
        MaterialApp(
          home: ExplorePage(store: store, desk: ResearchDesk(transient: true)),
        ),
      );
      await t.pumpAndSettle();
      final open = find.byKey(const ValueKey('open-news'));
      final edit = find.byKey(const ValueKey('news-edit-sources'));
      await t.ensureVisible(open);
      await t.pumpAndSettle();
      final navigate = t.widget<ListTile>(open).onTap!;
      navigate();
      navigate();
      await t.pumpAndSettle();
      final news = t.element(edit);
      await t.tap(edit);
      await t.pumpAndSettle();
      expect(edit, findsNothing);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(t.element(edit), same(news));
      await t.pageBack();
      await t.pumpAndSettle();
      expect(open, findsOneWidget);
      expect(edit, findsNothing);
    },
  );

  testWidgets('new feedback remembers by default, opt-out survives reopening', (
    t,
  ) async {
    L10n.applyLanguage('zh');
    final store = _ReadyStore();
    final desk = ResearchDesk(transient: true);
    final model = ModelProfile.presets.first;
    final agent = ResearchAgent(id: 'memory', name: 'Research', profile: model);
    await store.save([agent], models: [model]);
    final report = ResearchReport(
      DateTime(2026),
      'model',
      [_Archive().row.event],
      [
        (text: 'Test finding', evidenceIds: {'story'}),
      ],
    );
    await desk.report(agent.id, report);
    await t.pumpWidget(
      MaterialApp(
        home: ExplorePage(store: store, desk: desk),
      ),
    );
    await t.pumpAndSettle();
    Finder key(String id) => find.byKey(ValueKey(id));
    Future<void> tap(String id) async {
      final f = key(id);
      if (f.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          f,
          200,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap('latest-report');
    bool canSave() =>
        t.widget<FilledButton>(key('save-contributions')).onPressed != null;
    Future<void> reopenMemory() async {
      await t.pageBack();
      await t.pumpAndSettle();
      await tap('latest-report');
      await t.scrollUntilVisible(
        key('report-memory'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }

    // Switching alone is a draft, even with no rating, comment or note.
    await tap('report-memory');
    expect(canSave(), isTrue);
    expect(report.remembers(agent), isTrue);
    await reopenMemory();
    final memoryIcon = t.widget<Icon>(
      find.descendant(
        of: key('report-memory'),
        matching: find.byIcon(Icons.psychology_outlined),
      ),
    );
    expect(memoryIcon.size, 18);
    expect(memoryIcon.color, AppColors.accent);
    expect(t.widget<SwitchListTile>(key('report-memory')).value, isTrue);
    expect(canSave(), isFalse);
    await tap('report-memory');
    expect(canSave(), isTrue);
    await tap('save-contributions');
    expect(report.remembers(agent), isFalse);
    expect(canSave(), isFalse);
    await reopenMemory();
    expect(t.widget<SwitchListTile>(key('report-memory')).value, isFalse);
    await tap('report-memory');
    expect(canSave(), isTrue);
    expect(report.remembers(agent), isFalse);
    await tap('save-contributions');
    expect(report.remembers(agent), isTrue);
    expect(report.feedback, isNull);
    expect((await store.load()).single.notes, isEmpty);
    void expectMatchingFieldGaps() {
      double gap(String field, String title) =>
          t.getTopLeft(key(field)).dy -
          t.getBottomLeft(find.text(L10n.t(title))).dy;
      expect(
        gap('report-note', 'exploreNotes'),
        closeTo(gap('report-comment', 'reportFeedback'), 0.01),
      );
    }

    expectMatchingFieldGaps();
    expect(
      t.getTopLeft(key('report-comment')).dy -
          t.getBottomLeft(key('rating-5')).dy,
      closeTo(AppFormSpacing.label, 0.01),
    );
    for (final field in {
      'report-comment': 'reportComment',
      'report-note': 'researchNoteHint',
    }.entries) {
      final input = t.widget<TextField>(key(field.key));
      expect(input.decoration!.hintText, L10n.t(field.value));
      expect(input.controller!.text, isEmpty);
    }
    expect(t.getSize(key('rating-5')).width, greaterThanOrEqualTo(44));
    await tap('rating-5');
    expect(t.widget<SwitchListTile>(key('report-memory')).value, isTrue);
    expect(
      t.getBottomLeft(key('report-memory')).dy,
      lessThanOrEqualTo(t.getTopLeft(key('rating-5')).dy),
    );
    expect(
      t.getBottomLeft(key('report-memory')).dy,
      lessThan(t.getTopLeft(key('report-comment')).dy),
    );
    expect(
      t.getBottomLeft(key('report-comment')).dy,
      lessThan(t.getTopLeft(key('save-contributions')).dy),
    );
    await tap('save-contributions');
    expect(report.feedback!.sharedWith(model), isTrue);
    final memory = desk.journal(agent.id).feedbackFor(model).single;
    expect(memory['stars'], 5);
    expect(memory.containsKey('comment'), isFalse);
    await tap('report-memory');
    expect(key('remember-feedback'), findsNothing);
    expect(key('remember-note'), findsNothing);
    expect(report.feedback!.sharedWith(model), isTrue);
    expect(key('save-contributions'), findsOneWidget);
    await t.enterText(key('report-comment'), 'comment');
    final input = key('report-note');
    await t.enterText(input, 'first');
    await t.pump();
    await tap('save-contributions');
    expect(t.widget<FilledButton>(key('save-contributions')).onPressed, isNull);
    expect(
      find.descendant(
        of: key('save-contributions'),
        matching: find.text(L10n.t('toastSaved')),
      ),
      findsOneWidget,
    );
    expect(report.feedback!.sharedWith(model), isFalse);
    expect(report.feedback!.comment, 'comment');
    expect(desk.journal(agent.id).feedbackFor(model), isEmpty);
    expect(
      t.getTopLeft(input).dy - t.getBottomLeft(key('note-details')).dy,
      closeTo(AppFormSpacing.label, 0.01),
    );
    expectMatchingFieldGaps();
    expect(t.getSize(key('note-details')).height, greaterThanOrEqualTo(44));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.binding.setSurfaceSize(const Size(320, 850));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(
      t.getBottomLeft(key('rating-5')).dy,
      lessThan(t.getTopLeft(key('report-comment')).dy),
    );
    await t.binding.setSurfaceSize(null);
    await t.pumpAndSettle();
    final first = (await store.load()).single.notes.single;
    expect(first.origin, report.key);
    expect(first.remember, isFalse);

    await t.pageBack();
    await t.pumpAndSettle();
    await tap('latest-report');
    await t.scrollUntilVisible(
      key('report-memory'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(t.widget<SwitchListTile>(key('report-memory')).value, isFalse);
    await t.scrollUntilVisible(
      input,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(t.widget<TextField>(input).controller!.text, 'first');
    final feedbackTime = report.feedback!.updated;
    await t.enterText(input, 'second');
    await t.pump();
    await tap('save-contributions');
    final edited = (await store.load()).single.notes.single;
    expect(report.feedback!.updated, feedbackTime);
    expect(edited.id, first.id);
    expect(edited.text, 'second');
    expect(edited.revision, first.revision + 1);
    await t.enterText(input, '');
    await t.pump();
    expect(key('report-actions'), findsNothing);
    await tap('delete-report');
    expect(find.textContaining(L10n.t('deleteReportNotes')), findsOneWidget);
    await t.tap(find.text(L10n.t('btnCancel')).last);
    await t.pumpAndSettle();
    expect((await store.load()).single.notes.single.text, 'second');
    expect(t.widget<TextField>(input).controller!.text, isEmpty);
    expect(canSave(), isTrue);
    await t.ensureVisible(key('save-contributions'));
    await t.pumpAndSettle();
    final noteSave = t.getRect(key('save-contributions'));
    expect(t.widget<TextButton>(key('delete-report')).onPressed, isNotNull);
    expect(t.getRect(key('delete-report')).top, greaterThan(noteSave.bottom));
    final notePanel = t.getRect(
      find.ancestor(of: input, matching: find.byType(DetailPanel)).first,
    );
    expect(noteSave.left, notePanel.left);
    expect(noteSave.right, notePanel.right);
    expect(
      find.descendant(
        of: key('save-contributions'),
        matching: find.text(L10n.t('btnSave')),
      ),
      findsOneWidget,
    );
    await tap('save-contributions');
    expect((await store.load()).single.notes, isEmpty);
    expect(t.widget<FilledButton>(key('save-contributions')).onPressed, isNull);
    await tap('rating-5');
    await t.enterText(key('report-comment'), '');
    await t.pump();
    expect(
      find.descendant(
        of: key('save-contributions'),
        matching: find.text(L10n.t('btnSave')),
      ),
      findsOneWidget,
    );
    await tap('save-contributions');
    expect(report.feedback, isNull);
    await tap('delete-report');
    expect(find.textContaining(L10n.t('deleteReportNotes')), findsNothing);
    await t.tap(find.text(L10n.t('btnDelete')).last);
    await t.pumpAndSettle();
    expect(desk.journal(agent.id).reports, isEmpty);
    expect(key('delete-report'), findsNothing);
  });

  test(
    'agent refreshes skip cached sources and merge concurrent requests',
    () async {
      final requested = <String>[];
      final desk = _Desk(
        fetch: (feed) async {
          requested.add(feed.address);
          return [];
        },
      );
      ResearchAgent build(String id, int count) => ResearchAgent(
        id: id,
        name: id,
        plan: ResearchPlan(
          subscriptions: [
            for (var i = 0; i < count; i++)
              (
                address: 'https://example.org/rss/$i',
                branch: ResearchBranch.company,
                purpose: id,
              ),
          ],
        ),
      );
      final a = build('A', 4);
      await Future.wait([
        desk.refresh(a, onOpen: true),
        desk.refresh(build('B', 4), onOpen: true),
      ]);
      expect(requested, hasLength(4));
      expect(requested.toSet(), hasLength(4));
      requested.clear();
      await desk.refresh(a, onOpen: true);
      expect(requested, isEmpty);
      await desk.refresh(build('A', 5), onOpen: true);
      expect(requested, ['https://example.org/rss/4']);
      expect(desk.refreshProgress('A')?.total, 1);
      await desk.refresh(a, manual: true);
      expect(requested, hasLength(5));
    },
  );

  testWidgets(
    'retry feedback stays on the failing source and respects cooldown',
    (t) async {
      L10n.applyLanguage('en');
      addTearDown(() => L10n.applyLanguage('zh'));
      final store = MemoryResearchStore();
      final pending = Completer<List<PublicEvidence>>();
      var calls = 0;
      final desk = _Desk(
        fetch: (f) async {
          if (++calls == 1) throw TimeoutException('offline');
          return pending.future;
        },
      );
      final feed = FeedSource(
        'https://example.org/news',
        ResearchBranch.company,
      );
      await store.save([
        ResearchAgent(
          id: 'retry',
          name: 'Agent',
          plan: ResearchPlan(
            subscriptions: [
              (
                address: feed.address,
                branch: feed.branch,
                purpose: 'Test news',
              ),
            ],
          ),
        ),
      ]);
      await t.pumpWidget(
        MaterialApp(
          home: ExplorePage(store: store, desk: desk),
        ),
      );
      await t.pumpAndSettle();
      for (final target in [
        find.byKey(const ValueKey('open-news')),
        find.text('Test news'),
        find.byKey(ValueKey('retry-${feed.id}')),
      ]) {
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pump();
        if (calls < 2) await t.pumpAndSettle();
      }
      await t.pump();
      final button = find.byKey(ValueKey('retry-${feed.id}'));
      final spinner = find.byKey(ValueKey('retry-progress-${feed.id}'));
      expect(spinner, findsOneWidget);
      expect(t.widget<TextButton>(button).onPressed, isNull);
      pending.completeError(ResearchFailure.httpStatus(429, retryAfter: '60'));
      await t.pumpAndSettle();
      expect(spinner, findsNothing);
      expect(
        find.descendant(of: button, matching: find.byIcon(Icons.schedule)),
        findsOneWidget,
      );
      expect(t.widget<TextButton>(button).onPressed, isNull);
      expect(calls, 2);
      await t.pump(const Duration(seconds: 3));
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('news status shows the first retry time across blocked sites', (
    t,
  ) async {
    L10n.applyLanguage('en');
    addTearDown(() => L10n.applyLanguage('zh'));
    final store = MemoryResearchStore();
    final retry = DateTime.now().add(const Duration(minutes: 2));
    final desk = _Desk(
      fetch: (f) async {
        if (f.address.contains('a.example')) {
          throw ResearchFailure(
            'searchRateLimitShort',
            status: 429,
            retryAt: retry,
          );
        }
        throw ResearchFailure.httpStatus(503, retryAfter: '600');
      },
    );
    await store.save([
      ResearchAgent(
        id: 'blocked',
        name: 'Blocked',
        plan: ResearchPlan(
          subscriptions: [
            for (final host in ['a', 'b'])
              (
                address: 'https://$host.example.org/news',
                branch: ResearchBranch.company,
                purpose: host,
              ),
          ],
        ),
      ),
    ]);
    await t.pumpWidget(
      MaterialApp(
        home: ExplorePage(store: store, desk: desk),
      ),
    );
    await t.pumpAndSettle();
    final label = t
        .widget<Text>(find.byKey(const ValueKey('news-refresh-status')))
        .data!;
    expect(label, contains('2 / 2'));
    expect(label, isNot(contains('+0')));
    expect(label, contains(AppDateTime.timestamp(retry, seconds: true)));
  });

  testWidgets(
    'open refreshes each active agent once, with progress and per-source failures',
    (t) async {
      L10n.applyLanguage('zh');
      final store = MemoryResearchStore();
      final gate = Completer<List<PublicEvidence>>();
      var requests = 0;
      final retry = DateTime.now().add(const Duration(minutes: 5));
      final desk = _Desk(
        fetch: (feed) async {
          requests++;
          if (requests == 2) return gate.future;
          if (requests == 3) {
            throw ResearchFailure(
              'searchRateLimitShort',
              status: 429,
              retryAt: retry,
            );
          }
          return [];
        },
      );
      await store.save([
        for (final id in ['A', 'B', 'C'])
          ResearchAgent(
            id: id,
            name: id,
            plan: ResearchPlan(
              paused: id == 'C',
              subscriptions: [
                for (final n in [1, 2])
                  (
                    address: 'https://example.org/$id/$n',
                    branch: ResearchBranch.company,
                    purpose: id,
                  ),
              ],
            ),
          ),
      ]);
      Widget page() => MaterialApp(
        home: ExplorePage(store: store, desk: desk),
      );
      Future<void> pick(String id) async {
        await t.tap(find.byKey(ValueKey('agent-choice-$id')));
        await t.pumpAndSettle();
      }

      String status() => t
          .widget<Text>(find.byKey(const ValueKey('news-refresh-status')))
          .data!;
      await t.pumpWidget(page());
      await t.pump();
      await t.pump();
      expect(requests, 2);
      expect(status(), contains('1/2'));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      gate.complete([desk.archive.row.event]);
      await t.pumpAndSettle();
      expect(status(), contains('2/2'));
      final lines = status().split('\n');
      expect(lines, hasLength(2));
      expect(lines.first, contains('(+1)'));
      expect(lines.last, startsWith('${L10n.t("aiUpdated")} 2/2'));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await pick('B');
      expect(desk.journal('B').checked, hasLength(1));
      expect(
        status(),
        '${L10n.t("aiRefreshFailed")} · 1 / 2 · ${L10n.t("analysisRetry")} · ${AppDateTime.timestamp(retry, seconds: true)}',
      );
      await pick('C');
      await pick('A');
      expect(requests, 4);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpWidget(page());
      await t.pumpAndSettle();
      expect(requests, 4);
      expect(desk.journal('A').reports, isEmpty);
    },
  );

  final leavePage = ValueVariant<bool>({false, true});
  testWidgets(
    'trend completion clears status and opens only on the initiating page',
    (t) async {
      final leave = leavePage.currentValue!;
      L10n.applyLanguage('en');
      addTearDown(() => L10n.applyLanguage('zh'));
      final desk = _Desk();
      final store = _ReadyStore();
      final a = ResearchAgent(
        id: 'trend',
        name: 'Research',
        profile: const ModelProfile(service: ModelService.apple),
      );
      await store.save([a]);
      final review = await desk.archive.review(a, days: 90);
      final snapshot = ReportReview(review);
      final request = ModelRequest(
        a.profile,
        review.packet,
        L10n.currentLocale.toLanguageTag(),
        review.boundary,
        trend: true,
        trendDays: 90,
      );
      final cached = ResearchReport(
        DateTime.now(),
        'Local',
        review.packet,
        [
          (text: 'Cached trend', evidenceIds: {'story'}),
        ],
        requestKey: request.fingerprint,
        review: snapshot,
        topic: '',
      );
      desk.journal(a.id).reports.add(cached);
      await t.pumpWidget(
        MaterialApp(
          home: ExplorePage(store: store, desk: desk),
        ),
      );
      await t.pumpAndSettle();
      final link = find.byKey(const ValueKey('research-memory'));
      await t.scrollUntilVisible(
        link,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(link);
      await t.pumpAndSettle();
      final view = find.byKey(const ValueKey('view-original'));
      expect(view, findsOneWidget);
      expect(find.text(L10n.t('updateReport')), findsOneWidget);
      expect(find.textContaining("${L10n.t('reportNews')} +1"), findsOneWidget);
      await t.ensureVisible(view);
      await t.pumpAndSettle();
      await t.tap(view);
      await t.pumpAndSettle();
      expect(find.textContaining('Cached trend'), findsWidgets);
      expect(find.byKey(const ValueKey('report-result')), findsNothing);
      expect(desk.manualReport(a.id), isNull);
      await t.pageBack();
      await t.pumpAndSettle();
      final pending = desk.archive.pending = Completer<bool>();
      final button = find.byKey(const ValueKey('get-report'));
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pump();
      expect(desk.generatingReport(a.id), isTrue);
      if (leave) {
        await t.pumpWidget(
          const MaterialApp(key: ValueKey('other'), home: Text('Other page')),
        );
      }
      pending.complete(true);
      await t.pumpAndSettle();
      if (!leave) {
        expect(desk.manualReport(a.id), isNull);
        expect(find.textContaining('Cached trend'), findsWidgets);
        expect(find.text(L10n.t('reportReused')), findsOneWidget);
        await t.pageBack();
        await t.pumpAndSettle();
        expect(button, findsOneWidget);
        expect(find.byKey(const ValueKey('completed-report')), findsNothing);
        return;
      }
      expect(find.text('Other page'), findsOneWidget);
      expect(desk.manualReport(a.id), isNull);
      expect(desk.journal(a.id).reports.single, same(cached));
      expect(desk.generatingReport(a.id), isFalse);
      await t.pumpWidget(
        MaterialApp(
          home: ExplorePage(store: store, desk: desk),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('completed-report')), findsNothing);
      final history = find.byKey(const ValueKey('report-history'));
      await t.scrollUntilVisible(
        history,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(history);
      await t.pumpAndSettle();
      expect(find.textContaining('Cached trend'), findsWidgets);
      expect(desk.manualReport(a.id), isNull);
    },
    variant: leavePage,
  );

  for (final entry in ['home', 'open-news', 'research-memory']) {
    testWidgets('report progress replaces the tapped button in $entry', (
      t,
    ) async {
      L10n.applyLanguage('zh');
      final desk = _Desk();
      final store = _ReadyStore();
      final profile = ModelProfile.presets.first;
      final feeds = [
        for (var i = 0; i < 5; i++)
          FeedSource('https://feed$i.example.org/rss', ResearchBranch.company),
      ];
      final agent = ResearchAgent(
        id: 'progress',
        name: 'Agent',
        profile: profile,
        plan: ResearchPlan(
          subscriptions: [
            for (final feed in feeds)
              (
                address: feed.address,
                branch: feed.branch,
                purpose: feed.address,
              ),
          ],
        ),
      );
      await store.save([agent], models: [profile]);
      final journal = desk.journal(agent.id);
      journal.events['story'] = desk.archive.row.event;
      journal.origins['story'] = feeds.last.id;
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(store: store, desk: desk),
        ),
      );
      await t.pumpAndSettle();
      Future<void> show(Finder target) async {
        if (target.evaluate().isEmpty) {
          await t.scrollUntilVisible(
            target,
            180,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await Scrollable.ensureVisible(t.element(target), alignment: 0.3);
        await t.pumpAndSettle();
      }

      if (entry != 'home') {
        final link = find.byKey(ValueKey(entry));
        await show(link);
        await t.tap(link);
        await t.pumpAndSettle();
      }
      final group = find.byKey(ValueKey('source-${feeds.last.id}'));
      if (entry == 'open-news') {
        await show(group);
        await t.tap(
          find.descendant(of: group, matching: find.byType(ExpansionTile)),
        );
        await t.pumpAndSettle();
      }
      final button = find.byKey(const ValueKey('get-report'));
      await show(button);
      if (entry != 'home') {
        final type = entry == 'open-news' ? 'news' : 'trend';
        final shortcut = find.byKey(ValueKey('history-$type'));
        await t.tap(shortcut);
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('history-search')), findsOneWidget);
        final selected = find
            .ancestor(
              of: find.byKey(ValueKey('report-type-$type')),
              matching: find.byType(Semantics),
            )
            .first;
        expect(t.widget<Semantics>(selected).properties.selected, isTrue);
        await t.pageBack();
        await t.pumpAndSettle();
      }
      final preview = find.byKey(const ValueKey('report-input-preview'));
      expect(preview, findsOneWidget);
      expect(
        find.descendant(
          of: preview,
          matching: find.text(
            entry == 'research-memory' ? '取样资讯 · 1' : '候选资讯 · 1',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: preview,
          matching: find.text(
            L10n.t(entry == 'home' ? 'combinedInput' : 'reportBasicData'),
          ),
        ),
        findsOneWidget,
      );
      if (entry == 'home') {
        expect(
          find.descendant(of: preview, matching: find.text('资讯源 · 1')),
          findsOneWidget,
        );
      }
      final top = t.getTopLeft(button).dy;
      expect(t.getBottomLeft(preview).dy, lessThan(top));
      final pending = desk.archive.pending = Completer<bool>();
      await t.tap(button);
      await t.pump();
      final progress = find.byType(ReportProgress);
      expect(progress, findsOneWidget);
      expect(preview, findsOneWidget);
      expect(t.getTopLeft(progress).dy, closeTo(top, 2));
      if (entry == 'open-news') {
        expect(find.descendant(of: group, matching: progress), findsOneWidget);
      }
      final job = desk.manualReport(agent.id)!;
      final elapsed = job.elapsed;
      expect(job.running, isTrue);
      expect(await desk.requestReport(agent, [desk.archive.row.event]), isNull);
      // Another agent can process the same story while this task is open.
      final other = ResearchAgent(
        id: 'parallel',
        name: 'Parallel',
        profile: profile,
        plan: agent.plan,
      );
      desk.journal(other.id).origins['story'] = feeds.last.id;
      await store.save([other, agent], models: [profile]);
      final concurrent = desk.requestReport(other, [
        desk.archive.row.event,
      ], sourceId: feeds.last.id);
      await t.pump();
      final second = desk.manualReport(other.id)!;
      expect(second.running, isTrue);
      expect(
        desk.reportTaskTarget([other, agent], job.requestId)?.job,
        same(job),
      );
      expect(
        desk.reportTaskTarget([agent, other], second.requestId)?.job,
        same(second),
      );
      await t.ensureVisible(progress);
      await t.pump();
      await t.tap(progress);
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      expect(find.text(agent.name), findsOneWidget);
      expect(find.text(other.name), findsNothing);
      expect(t.widget<ReportProgress>(progress).onOpen, isNull);
      expect(job.cancelled, isFalse);
      second.cancel();
      expect(desk.reportTaskTarget([other, agent], second.requestId), isNull);
      unawaited(concurrent);
      // Drop the entire route, not just the report button.
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      expect(job.cancelled, isFalse);
      await store.save(
        [ResearchAgent(id: 'other', name: 'Other'), agent],
        models: [profile],
      );
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(store: store, desk: desk),
        ),
      );
      await t.pump();
      await t.pump();
      expect(find.byKey(const ValueKey('researcher-progress')), findsOneWidget);
      expect(progress, findsOneWidget);
      if (entry != 'home') {
        final link = find.byKey(ValueKey(entry));
        await t.scrollUntilVisible(
          link,
          170,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pump();
        await t.tap(link);
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
        await t.pump();
        expect(progress, findsOneWidget);
      }
      expect(desk.manualReport(agent.id), same(job));
      expect(job.elapsed, greaterThanOrEqualTo(elapsed));
      if (entry == 'open-news') {
        expect(find.descendant(of: group, matching: progress), findsOneWidget);
      }
      final cancel = find.descendant(
        of: progress,
        matching: find.byType(TextButton),
      );
      await t.ensureVisible(cancel);
      await t.pump();
      await t.tap(cancel);
      expect(job.cancelled, isTrue);
      pending.complete(false);
      await t.pumpAndSettle();
      expect(progress, findsNothing);
      expect(button, findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets(
    'narrow news filters keep equal-height buttons with enlarged labels',
    (t) async {
      t.view.physicalSize = const Size(320, 860);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      L10n.applyLanguage('de');
      addTearDown(() => L10n.applyLanguage('zh'));
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
          home: ExplorePage.preview(),
        ),
      );
      await t.pumpAndSettle();
      final news = find.byKey(const ValueKey('open-news'));
      await t.scrollUntilVisible(
        news,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(news);
      await t.pumpAndSettle();
      Finder tab(String name) => find.byKey(ValueKey(name));
      final height = t.getSize(tab('news-range-0')).height;
      expect(height, greaterThanOrEqualTo(44));
      for (final key in [
        'news-range-1',
        'news-range-7',
        'report-filter-all',
        'report-filter-linked',
        'report-filter-unlinked',
      ]) {
        expect(t.getSize(tab(key)).height, height);
      }
      await t.ensureVisible(tab('report-filter-unlinked'));
      await t.pumpAndSettle();
      expect(tab('report-filter-unlinked').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'history and linked reports distinguish trend, news and combined reports',
    (t) async {
      L10n.applyLanguage('zh');
      final store = MemoryResearchStore();
      final desk = _Desk();
      final agent = ResearchAgent(id: 'test', name: 'Research');
      await store.save([agent]);
      final review = ReportReview(await desk.archive.review(agent));
      final journal = desk.journal(agent.id);
      for (final kind in ['source', 'review', 'combined']) {
        journal.reports.add(
          ResearchReport(
            DateTime(2026, 1, journal.reports.length + 1),
            'model',
            [desk.archive.row.event],
            [
              (text: 'Finding $kind', evidenceIds: {'story'}),
            ],
            sourceId: kind == 'source' ? 'source' : null,
            review: kind == 'review' ? review : null,
          ),
        );
      }
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(store: store, desk: desk),
        ),
      );
      await t.pumpAndSettle();
      final history = find.byKey(const ValueKey('report-history'));
      await t.scrollUntilVisible(
        history,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(history);
      await t.pumpAndSettle();
      expect(find.text('全部 3'), findsOneWidget);
      await t.tap(find.text('趋势 1'));
      await t.pumpAndSettle();
      expect(find.text('Finding review'), findsOneWidget);
      expect(find.textContaining('资讯 · 趋势回顾'), findsNothing);
      expect(find.text('Finding source'), findsNothing);
      await t.tap(find.text('资讯 1'));
      await t.pumpAndSettle();
      expect(find.text('Finding review'), findsNothing);
      expect(find.text('Finding source'), findsOneWidget);
      expect(find.text('Finding combined'), findsNothing);
      expect(find.text('全部 3'), findsOneWidget);
      await t.tap(find.text('综合 1'));
      await t.pumpAndSettle();
      expect(find.text('Finding combined'), findsOneWidget);
      expect(find.text('Finding review'), findsNothing);
      expect(find.text('Finding source'), findsNothing);

      await t.pageBack();
      await t.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await t.ensureVisible(finder);
        await t.pumpAndSettle();
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('research-memory')));
      await tap(find.text('Story title'));
      expect(find.text('关联报告'), findsOneWidget);
      await tap(find.text('综合 1'));
      expect(find.text('关联报告 · 1'), findsNothing);
      expect(find.text('Finding combined'), findsOneWidget);
      expect(find.text('Finding source'), findsNothing);
      await tap(find.text('资讯 1'));
      expect(find.text('关联报告 · 1'), findsNothing);
      expect(find.text('Finding source'), findsOneWidget);
      expect(find.text('Finding review'), findsNothing);
      await tap(find.text('趋势 1'));
      expect(find.text('关联报告 · 1'), findsNothing);
      expect(find.text('Finding source'), findsNothing);
      expect(find.text('Finding review'), findsOneWidget);
      expect(find.text('Finding combined'), findsNothing);
      expect(find.text('全部 3'), findsOneWidget);
      await tap(find.text('全部 3'));
      expect(find.text('关联报告'), findsOneWidget);
    },
  );
  testWidgets(
    'Gemini uses the standard evidence details in both research modes',
    (t) async {
      L10n.applyLanguage('zh');
      final profile = ModelProfile.presets.firstWhere(
        (m) => m.service == ModelService.gemini,
      );
      for (final enabled in [false, true]) {
        final store = MemoryResearchStore();
        final desk = _Desk();
        final source = FeedSource(
          'https://feeds.example.org/rss',
          ResearchBranch.company,
        );
        final agent = ResearchAgent(
          id: 'check',
          name: 'Agent',
          profile: profile,
          webResearch: enabled,
          plan: ResearchPlan(
            subscriptions: [
              (
                address: source.address,
                branch: source.branch,
                purpose: 'Example',
              ),
            ],
          ),
        );
        await store.save([agent], models: [profile]);
        final journal = desk.journal(agent.id);
        journal.events['story'] = desk.archive.row.event;
        journal.origins['story'] = source.id;
        await t.pumpWidget(
          MaterialApp(
            key: ValueKey(enabled),
            theme: AppTheme.data(Brightness.light),
            home: ExplorePage(store: store, desk: desk),
          ),
        );
        await t.pumpAndSettle();
        for (final f in [
          find.byKey(const ValueKey('open-news')),
          find.byType(ExpansionTile).first,
        ]) {
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }
        expect(find.textContaining('feeds.example.org'), findsOneWidget);
        expect(find.text('example.org'), findsOneWidget);
        final story = find.text('Story title');
        await t.ensureVisible(story);
        await t.pumpAndSettle();
        await t.tap(story);
        await t.pumpAndSettle();
        expect(find.text('Google Search'), findsNothing);
        expect(find.text('example.org'), findsWidgets);
        expect(t.takeException(), isNull);
      }
    },
  );
  for (final entry in ['research-memory', 'open-news']) {
    testWidgets('$entry opens evidence details and linked reports', (t) async {
      L10n.applyLanguage('zh');
      final store = MemoryResearchStore();
      final desk = _Desk();
      final source = FeedSource(
        'https://example.org/rss',
        ResearchBranch.company,
      );
      final agent = ResearchAgent(
        id: 'test',
        name: 'Research',
        plan: ResearchPlan(
          subscriptions: [
            (
              address: source.address,
              branch: source.branch,
              purpose: 'Example',
            ),
          ],
        ),
      );
      await store.save([agent]);
      final report = ResearchReport(
        DateTime(2026, 1, 1, 1),
        'model',
        [desk.archive.row.event],
        [
          (text: 'Cited finding', evidenceIds: {'story'}),
        ],
        sourceId: source.id,
        locale: 'en-US',
      );
      final journal = desk.journal(agent.id);
      journal.reports.add(report);
      journal.events['story'] = desk.archive.row.event;
      journal.origins['story'] = source.id;
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(store: store, desk: desk),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await t.scrollUntilVisible(
          finder,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      await tap(find.byKey(ValueKey(entry)));
      Size tabSize(String key) => t.getSize(find.byKey(ValueKey(key)));
      final rangePrefix = entry == 'open-news' ? 'news-range' : 'memory-range';
      final all = find.byKey(ValueKey('$rangePrefix-0'));
      expect(
        t.getTopLeft(all).dx,
        lessThan(t.getTopLeft(find.byKey(ValueKey('$rangePrefix-7'))).dx),
      );
      expect(
        t
            .widget<Semantics>(
              find
                  .ancestor(
                    of: entry == 'research-memory'
                        ? find.byKey(const ValueKey('memory-range-90'))
                        : all,
                    matching: find.byType(Semantics),
                  )
                  .first,
            )
            .properties
            .selected,
        isTrue,
      );
      if (entry == 'research-memory') {
        desk.archive.pendingSearch = Completer<MemoryReview>();
        final field = find.byType(TextField);
        await t.enterText(field, 'topic');
        await t.pump(const Duration(milliseconds: 300));
        final spinner = find.byType(CircularProgressIndicator);
        final viewport = t.getRect(find.byType(CustomScrollView));
        expect(t.getCenter(spinner).dx, closeTo(viewport.center.dx, 1));
        expect(
          t.getCenter(spinner).dy,
          closeTo((t.getBottomLeft(all).dy + viewport.bottom) / 2, 2),
        );
        await t.enterText(field, '');
        await t.pump(const Duration(milliseconds: 300));
        await t.pumpAndSettle();
        expect(spinner, findsNothing);
        desk.archive.pendingSearch!.complete(
          await desk.archive.review(agent, filterBy: ReportLinkFilter.unlinked),
        );
        await t.pumpAndSettle();
        expect(find.text('Story title'), findsOneWidget);
        final clear = find.byTooltip(L10n.t('memoryClear'));
        final timeline = find.byIcon(Icons.timeline_rounded);
        final trash = find.descendant(
          of: clear,
          matching: find.byIcon(Icons.delete_outline),
        );
        await t.ensureVisible(clear);
        await t.pumpAndSettle();
        expect(t.getSize(trash), t.getSize(timeline));
        expect(t.getCenter(trash).dy, closeTo(t.getCenter(timeline).dy, 1));
        expect(t.getTopRight(trash).dx, closeTo(t.getTopRight(field).dx, 1));
        expect(t.getSize(clear).shortestSide, greaterThanOrEqualTo(44));
        expect(find.text(L10n.t('memoryClear')), findsNothing);
        await t.tap(clear);
        await t.pumpAndSettle();
        expect(find.text(L10n.t('memoryClearHint')), findsOneWidget);
        await t.tapAt(const Offset(8, 8));
        await t.pumpAndSettle();
        expect(find.text(L10n.t('memoryClearHint')), findsNothing);
        expect(journal.events, contains('story'));

        void checkMetric(String key, TextAlign alignment) {
          final column = find
              .ancestor(
                of: find.text(L10n.t(key)),
                matching: find.byType(Column),
              )
              .first;
          final fields = t.widget<Column>(column);
          expect(fields.crossAxisAlignment, CrossAxisAlignment.stretch);
          expect(fields.children.whereType<Text>().map((t) => t.textAlign), [
            alignment,
            alignment,
          ]);
        }

        checkMetric('memoryCurrent', TextAlign.start);
        checkMetric('memoryCorrections', TextAlign.end);
        checkMetric('memoryPrevious', TextAlign.center);
        await tap(all);
        expect(find.text(L10n.t('memoryPrevious')), findsNothing);
        await tap(find.byKey(const ValueKey('memory-range-7')));
        checkMetric('memoryCurrent', TextAlign.start);
        checkMetric('memoryPrevious', TextAlign.center);
        checkMetric('memoryCorrections', TextAlign.end);
        await tap(all);
      }
      final rangeSize = tabSize('$rangePrefix-0');
      expect(rangeSize.height, 44);
      expect(tabSize('$rangePrefix-7'), rangeSize);
      final statusSize = tabSize('report-filter-linked');
      expect(statusSize.height, rangeSize.height);
      expect(tabSize('report-filter-unlinked'), statusSize);
      if (entry == 'open-news') expect(statusSize, rangeSize);
      await tap(find.byKey(const ValueKey('report-filter-unlinked')));
      expect(find.text('未关联 0'), findsOneWidget);
      expect(find.text('Story title'), findsNothing);
      expect(find.text(L10n.t('exploreEmptyFeed')), findsOneWidget);
      final prompt = find.descendant(
        of: find.byType(EmptyStateWidget),
        matching: find.byType(Row),
      );
      final viewport = t.getRect(find.byType(CustomScrollView));
      final filters = find.byKey(const ValueKey('report-filter-unlinked'));
      expect(t.getCenter(prompt).dx, closeTo(viewport.center.dx, 1));
      expect(
        t.getCenter(prompt).dy,
        closeTo((t.getBottomLeft(filters).dy + viewport.bottom) / 2, 2),
      );
      await tap(find.byKey(const ValueKey('report-filter-linked')));
      expect(find.text('已关联 1'), findsOneWidget);
      if (entry == 'open-news') await tap(find.byType(ExpansionTile).first);
      expect(find.byTooltip(L10n.t('reportHistory')), findsNothing);
      final published = find.text(
        AppDateTime.timestamp(desk.archive.row.event.publishedAt),
      );
      final related = find.textContaining('关联报告 · 1');
      expect(related, findsOneWidget);
      expect(t.getTopLeft(published).dy, greaterThan(t.getTopLeft(related).dy));
      if (entry == 'open-news') {
        expect(find.byKey(const ValueKey('view-original')), findsOneWidget);
        expect(
          find.textContaining(AppDateTime.timestamp(report.time)),
          findsWidgets,
        );
        expect(find.textContaining('公司行动'), findsOneWidget);
        expect(find.text('关联报告 · 1'), findsOneWidget);
        expect(find.textContaining('example.org'), findsOneWidget);
        expect(find.text('example.org'), findsNothing);
      }
      await tap(find.text('Story title'));
      expect(
        t.getTopLeft(published).dy,
        greaterThan(t.getTopLeft(find.text('example.org').first).dy),
      );
      expect(find.textContaining(L10n.t('relatedReports')), findsOneWidget);
      expect(find.text('example.org'), findsWidgets);
      expect(find.text('暂无摘要'), findsNothing);
      expect(find.byIcon(Icons.open_in_new), findsWidgets);
      final reportTab = tabSize('report-type-all');
      expect(reportTab.height, statusSize.height);
      for (final type in ['combined', 'news', 'trend']) {
        expect(tabSize('report-type-$type'), reportTab);
      }
      final top = t.getTopLeft(find.text('综合 0')).dy;
      final trend = find.byKey(const ValueKey('report-type-trend'));
      final tabElement = t.element(trend);
      final articleElement = t.element(find.text('Story title'));
      await t.tap(trend);
      for (final ms in [0, 16, 80, 200]) {
        await t.pump(Duration(milliseconds: ms));
        expect(t.element(trend), same(tabElement));
        expect(t.element(find.text('Story title')), same(articleElement));
        expect(t.getTopLeft(find.text('综合 0')).dy, closeTo(top, 1));
        expect(find.text(L10n.t('profitNoData')), findsOneWidget);
        expect(find.text('Cited finding'), findsNothing);
      }
      await tap(find.text('综合 0'));
      expect(t.getTopLeft(find.text('综合 0')).dy, closeTo(top, 1));
      expect(find.text('Original title'), findsOneWidget);
      final notice = find.textContaining('Open Government Licence');
      final originalTime = find.text(AppDateTime.timestamp(DateTime(2025)));
      expect(notice, findsOneWidget);
      expect(
        t.getTopLeft(notice).dy,
        greaterThan(t.getBottomLeft(originalTime).dy),
      );
      expect(find.text('暂无摘要'), findsNothing);
      expect(find.text('Cited finding'), findsNothing);
      expect(find.text(L10n.t('profitNoData')), findsOneWidget);
      await tap(find.text('资讯 1'));
      await tap(find.text('Cited finding'));
      expect(find.text(L10n.t('promptsNotRecorded')), findsOneWidget);
      final citation = t.widget<ActionChip>(find.byType(ActionChip).first);
      expect(citation.backgroundColor, AppColors.surfaceMuted);
      expect(citation.labelStyle!.color, AppColors.textPrimary);
      expect(citation.side, BorderSide.none);
      expect(find.byKey(const ValueKey('report-evidence')), findsOneWidget);
      final noteField = find.byKey(const ValueKey('report-note'));
      await t.scrollUntilVisible(
        noteField,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      expect(noteField.hitTestable(), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      desk.clearReports(agent.id);
      await t.pumpAndSettle();
      final empty = find.byType(EmptyStateWidget);
      final group = find.descendant(of: empty, matching: find.byType(Row));
      final bounds = t.getRect(find.byType(CustomScrollView));
      final header = find.byKey(const ValueKey('report-type-all'));
      expect(header, findsOneWidget);
      expect(find.text(L10n.t('profitNoData')), findsOneWidget);
      expect(t.getCenter(group).dx, closeTo(bounds.center.dx, 1));
      expect(
        t.getCenter(group).dy,
        closeTo((t.getBottomLeft(header).dy + bounds.bottom) / 2, 2),
      );
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(find.byKey(const ValueKey('report-filter-all')));
      if (entry == 'open-news' && find.text('Story title').evaluate().isEmpty) {
        await tap(find.byType(ExpansionTile).first);
      }
      expect(find.text('Story title'), findsOneWidget);
      expect(find.textContaining('关联报告'), findsNothing);
      expect(published, findsOneWidget);
    });
  }
}
