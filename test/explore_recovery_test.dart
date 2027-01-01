import 'dart:async';

import 'package:assets/widgets/common/app_option_tile.dart';

import 'dart:io';

import 'package:assets/services/notification_access.dart';

import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/detail_panel.dart';
import 'package:assets/ai/feeds/feed_catalog.dart';
import 'package:assets/ai/models/model_calls.dart';
import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_presets.dart';
import 'package:assets/ai/storage/research_database.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/core/research_failure.dart';
import 'package:assets/ai/models/research_models.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/explore/explore_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

class _GestureDesk extends ResearchDesk {
  int refreshes = 0;
  @override
  Future<void> load() async {}

  @override
  Future<void> refresh(
    ResearchAgent a, {
    bool manual = false,
    bool onOpen = false,
    String? sourceId,
    DateTime? deadline,
  }) async {
    if (manual || onOpen) refreshes++;
  }
}

class _LocalDesk extends _GestureDesk {
  @override
  Future<void> edited(ResearchAgent before, ResearchAgent? after) async {}
}

class _VerifiedStore extends MemoryResearchStore {
  @override
  Future<bool> isModelReady(ModelProfile model) async =>
      model.model == 'verified';
}

void expectSettingsSwitch(WidgetTester t, Finder row) {
  final control = t.widget<Switch>(
    find.descendant(of: row, matching: find.byType(Switch)),
  );
  expect(control.activeThumbColor, AppColors.accent);
  expect(control.activeTrackColor, AppColors.accent.withValues(alpha: .45));
  expect(control.inactiveThumbColor, AppColors.switchInactiveThumb);
  expect(control.inactiveTrackColor, AppColors.switchInactiveTrack);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('safe actionable failures and both forms of Retry-After', () {
    final now = DateTime.utc(2026, 1, 1);
    expect(
      ResearchFailure.httpStatus(429, now: now, retryAfter: '15').retryAt,
      now.add(const Duration(seconds: 15)),
    );
    final later = now.add(const Duration(minutes: 2));
    expect(
      ResearchFailure.httpStatus(
        503,
        now: now,
        retryAfter: HttpDate.format(later),
      ).retryAt,
      later,
    );
    expect(
      ResearchFailure.httpStatus(429, now: now, retryAfter: 'invalid').retryAt,
      now.add(const Duration(minutes: 1)),
    );
    expect(ResearchFailure.httpStatus(401).key, 'aiAccessDenied');
    expect(
      ResearchFailure.from(const SocketException('private')).key,
      'operationNetwork',
    );
    expect(
      ResearchFailure.from(TimeoutException('private')).key,
      'operationTimeout',
    );
    expect(
      ResearchFailure.from(const FormatException('private')).key,
      'aiInvalidResponse',
    );
  });
  test('feed backoff is limited to the same origin', () async {
    var n = 0;
    final client = MockClient((r) async {
      n++;
      return http.Response('private', 429, headers: {'Retry-After': '20'});
    });
    for (final host in [
      'rate.example.org',
      'rate.example.org',
      'other.example.org',
    ]) {
      await expectLater(
        researchRequest(
          http.Request('GET', Uri.https(host, '/rss')),
          client: client,
        ),
        throwsA(isA<ResearchFailure>()),
      );
    }
    expect(n, 2);
  });
  test(
    'blocked model probes never consume extra quota or send again',
    () async {
      final dir = await Directory.systemTemp.createTemp('probe-throttle');
      addTearDown(() => dir.delete(recursive: true));
      final db = ResearchDatabase(dir);
      const profile = ModelProfile(service: ModelService.openAI, model: 'test');
      var count = 0;
      final provider = BriefProvider(
        profile.service,
        token: 'test',
        client: MockClient((r) async {
          count++;
          return http.Response(
            'not a public message',
            429,
            headers: {'Retry-After': '60'},
          );
        }),
      );
      final a = ModelCalls(db, 'a', budget: 'shared'),
          b = ModelCalls(db, 'b', budget: 'shared');
      for (final calls in [a, b]) {
        await expectLater(
          calls.test(profile, provider),
          throwsA(isA<ResearchFailure>().having((e) => e.status, 'code', 429)),
        );
      }
      expect(count, 1);
      expect((await a.usage()).total, 1);
      expect((await ModelCalls(db, 'unrelated').usage()).total, 0);
    },
  );
  test('one successful retry preserves other failures and previously archived news', () async {
    final dir = await Directory.systemTemp.createTemp('partial-refresh');
    addTearDown(() => dir.delete(recursive: true));
    var offline = false;
    final sent = <String>[];
    final sources = [
      for (final name in ['a', 'b', 'c'])
        (
          address: 'https://example.org/$name',
          branch: ResearchBranch.company,
          purpose: name,
        ),
    ];
    final agent = ResearchAgent(
      id: 'agent',
      name: 'Test',
      plan: ResearchPlan(subscriptions: sources),
    );
    final desk = ResearchDesk(
      directory: dir,
      fetcher: (f) async {
        sent.add(f.address);
        if (offline && !f.address.endsWith('/c')) {
          throw TimeoutException('offline');
        }
        return f.parse(
          '<rss><channel><item><title>${f.address}</title><link>${f.address}</link><pubDate>2025-05-01</pubDate></item></channel></rss>',
        );
      },
    );
    await desk.refresh(agent, onOpen: true);
    expect(desk.refreshProgress(agent.id), (completed: 3, total: 3, added: 3));
    offline = true;
    await desk.refresh(agent, manual: true);
    expect(desk.refreshProgress(agent.id), (completed: 3, total: 3, added: 0));
    expect(desk.failures(agent.id), hasLength(2));
    expect(desk.journal(agent.id).events, hasLength(3));
    offline = false;
    sent.clear();
    await desk.refresh(
      agent,
      manual: true,
      sourceId: FeedSource(sources.first.address, ResearchBranch.company).id,
    );
    expect(sent, [sources.first.address]);
    expect(desk.failures(agent.id), hasLength(1));
    expect(desk.failed, contains(agent.id));
    sent.clear();
    await desk.refresh(agent, manual: true);
    expect(sent, [sources[1].address]);
    expect(desk.refreshProgress(agent.id)?.total, 1);
    expect(desk.failed, isEmpty);
    sent.clear();
    await desk.refresh(agent, manual: true);
    expect(sent, isEmpty);
    expect(desk.refreshProgress(agent.id), isNull);
  });
  test('manual success survives restart, expires per source and respects Retry-After', () async {
    final dir = await Directory.systemTemp.createTemp('manual-refresh-');
    addTearDown(() => dir.delete(recursive: true));
    final sent = <String>[];
    var throttled = true;
    ResearchDesk open() => ResearchDesk(
      directory: dir,
      fetcher: (f) async {
        sent.add(f.address);
        if (throttled && f.address.endsWith('/b')) {
          throw ResearchFailure.httpStatus(429, retryAfter: '120');
        }
        return [];
      },
    );
    final sources = [
      for (final name in ['a', 'b', 'c'])
        (
          address: 'https://$name.example.org/$name',
          branch: ResearchBranch.company,
          purpose: name,
        ),
    ];
    final agent = ResearchAgent(
      id: 'retry',
      name: 'Test',
      plan: ResearchPlan(subscriptions: sources.take(2).toList()),
    );
    final desk = open();
    await desk.refresh(agent, manual: true);
    expect(sent, hasLength(2));
    sent.clear();
    await desk.refresh(agent, manual: true);
    expect(sent, isEmpty);
    expect(desk.failures(agent.id).values.single.retryAt, isNotNull);
    final id = FeedSource(sources.first.address, ResearchBranch.company).id;
    await desk.refresh(agent, manual: true, sourceId: id);
    expect(sent, isEmpty);
    throttled = false;
    final next = open();
    final expanded = agent.copyWith(plan: ResearchPlan(subscriptions: sources));
    await next.refresh(expanded, manual: true);
    expect(sent, unorderedEquals([sources[1].address, sources.last.address]));
    sent.clear();
    next.journal(agent.id).manualAt[id] = DateTime.now()
        .subtract(const Duration(hours: 1))
        .millisecondsSinceEpoch;
    await next.refresh(expanded, manual: true);
    expect(sent, [sources.first.address]);
  });

  setUpAll(() async {
    await CatalogFeed.load();
  });
  testWidgets(
    'local alert settings can be saved without a model and never request twice',
    (t) async {
      L10n.applyLanguage('zh');
      final store = MemoryResearchStore();
      await store.save([researchPresets(L10n.t)[1]]);
      var allowed = false;
      var opened = 0;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(NotificationAccess.channel, (
        call,
      ) async {
        if (call.method == 'authorized') return allowed;
        if (call.method == 'request') return null;
        if (call.method == 'settings') {
          opened++;
          return true;
        }
        throw StateError('Unexpected ${call.method}');
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          NotificationAccess.channel,
          null,
        ),
      );
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(store: store, desk: _LocalDesk()),
        ),
      );
      await t.pumpAndSettle();
      Finder row(String k) => find.byKey(ValueKey(k));
      Future<void> tap(Finder f) async {
        await Scrollable.ensureVisible(t.element(f), alignment: .45);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      bool on(String id) => t
          .widget<Switch>(
            find.descendant(of: row(id), matching: find.byType(Switch)),
          )
          .value;
      await tap(row('agent-settings'));
      await tap(find.text(L10n.t('researchOptions')));
      await tap(row('feedAlerts'));
      expect(find.text(L10n.t('reminderAllow')), findsOneWidget);
      await tap(find.text(L10n.t('btnCancel')));
      expect(on('feedAlerts'), isFalse);
      expectSettingsSwitch(t, row('feedAlerts'));
      expect(opened, 0);
      for (final grant in [false, true]) {
        await tap(row('feedAlerts'));
        await tap(find.text(L10n.t('notificationSettings')));
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        allowed = grant;
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
        expect(on('feedAlerts'), grant);
      }
      await tap(row('notify-news'));
      expect(on('notify-news'), isTrue);
      expect(opened, 2);
      await tap(row('feed-hours-3'));
      await t.drag(row('feed-hours-3'), const Offset(0, -480));
      await t.pumpAndSettle();
      await tap(find.text(L10n.t('btnSave')));
      expect(row('agent-settings'), findsOneWidget);
      final saved = (await store.load()).single;
      expect(saved.plan.hours, 3);
      expect(saved.plan.alerts, isTrue);
      expect(saved.plan.schedule(ReportKind.news).notify, isTrue);
      expect(saved.plan.hasReports, isFalse);
      expect(saved.profile.remote, isFalse);
    },
  );
  testWidgets('only agent settings selects a model, including first setup', (
    t,
  ) async {
    L10n.applyLanguage('zh');
    final store = _VerifiedStore();
    const model = ModelProfile(service: ModelService.openAI, model: 'verified');
    final agent = ResearchAgent(id: 'test', name: 'Test');
    final settings = find.byKey(const ValueKey('agent-settings'));
    Future<void> open(ResearchAgent a, List<ModelProfile> models) async {
      await store.save([a], models: models);
      await t.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(store: store, desk: _GestureDesk()),
        ),
      );
      await t.pumpAndSettle();
    }

    await open(agent, []);
    expect(find.text(L10n.t('exploreModel')), findsNothing);
    expect(settings, findsOneWidget);
    await t.tap(settings);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('choose-model')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('catalog')), findsOneWidget);
    const expired = ModelProfile(
      service: ModelService.openAI,
      model: 'expired',
    );
    await open(agent.copyWith(profile: expired), [expired, model]);
    expect(find.text('verified'), findsNothing);
    await t.tap(find.byKey(const ValueKey('get-report')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('choose-model')), findsOneWidget);
    expect(find.byKey(const ValueKey('catalog')), findsNothing);
    await open(agent, [model]);
    expect(find.text('verified'), findsNothing);
    expect(find.text(L10n.t('selectTestedModel')), findsOneWidget);
    expect(settings, findsOneWidget);
    await t.tap(settings);
    await t.pumpAndSettle();
    expect(find.text(L10n.t('useModel')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('choose-model')));
    await t.pumpAndSettle();
    final heading = find.textContaining(L10n.t('configuredModels'));
    final detail = find.text(L10n.t('researchDisclaimer'));
    final panel = find.ancestor(
      of: find.text('verified'),
      matching: find.byType(DetailPanel),
    );
    for (final width in [320.0, 430.0, 1024.0]) {
      await t.binding.setSurfaceSize(Size(width, 850));
      await t.pumpAndSettle();
      final bounds = t.getRect(detail);
      expect(
        bounds.top - t.getRect(heading).bottom,
        greaterThanOrEqualTo(AppLayout.sectionGap),
      );
      expect(
        t.getRect(panel).top - bounds.bottom,
        greaterThanOrEqualTo(AppLayout.sectionGap),
      );
      expect(t.takeException(), isNull);
    }
    await t.binding.setSurfaceSize(null);
    await t.tap(find.text('verified'));
    await t.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('web-research'));
    final sources = find.byKey(const ValueKey('agent-sources'));
    final reminders = find.byKey(const ValueKey('refresh-reminders'));
    expect(find.text(L10n.t('exploreAuto')), findsOneWidget);
    final prompts = find.byKey(const ValueKey('agent-prompts'));
    for (final panel in [sources, reminders, prompts]) {
      final tile = t.widget<ExpansionTile>(panel);
      expect(tile.minTileHeight, AppOptionSpacing.height);
      expect(
        (tile.subtitle! as Padding).padding,
        const EdgeInsets.only(top: AppLayout.listItemGap),
      );
      expect(
        t.getSize(panel).height,
        greaterThanOrEqualTo(AppOptionSpacing.height),
      );
    }
    expect(t.getRect(sources).bottom, lessThan(t.getRect(toggle).top));
    expect(t.getRect(toggle).bottom, lessThan(t.getRect(reminders).top));
    expect(t.getRect(reminders).bottom, lessThan(t.getRect(prompts).top));
    Future<void> reveal(Finder item) async {
      await Scrollable.ensureVisible(t.element(item), alignment: .4);
      await t.pumpAndSettle();
    }

    await reveal(toggle);
    expect(t.widget<SwitchListTile>(toggle).value, isFalse);
    expectSettingsSwitch(t, toggle);
    expect(find.text('深度研究'), findsOneWidget);
    expect(find.text(L10n.t('webResearchOff')), findsOneWidget);
    expect(find.textContaining(L10n.t('webArticleHint')), findsNothing);
    await t.tap(toggle);
    await t.pumpAndSettle();
    expect(t.widget<SwitchListTile>(toggle).value, isTrue);
    expect(find.text(L10n.t('webResearchOff')), findsNothing);
    expect(find.text(L10n.t('webArticleHint')), findsOneWidget);
    final articles = find.byKey(const ValueKey('webArticleLimit'));
    Finder hint(String n) => find.descendant(
      of: articles,
      matching: find.text(
        L10n.t('webArticleLimitHint').replaceAll('{count}', n),
      ),
    );
    expect(hint('8'), findsOneWidget);
    final excerpt = find.byKey(const ValueKey('webExcerptLimit'));
    final reuse = find.byKey(const ValueKey('reuse-reports'));
    await reveal(reuse);
    expect(t.widget<SwitchListTile>(reuse).value, isTrue);
    expectSettingsSwitch(t, reuse);
    await t.tap(reuse);
    await t.pumpAndSettle();
    expect(t.widget<SwitchListTile>(reuse).value, isFalse);
    final sourceLimit = find.byKey(const ValueKey('combinedSourceLimit'));
    expect(
      find.descendant(of: sourceLimit, matching: find.text('5')),
      findsOneWidget,
    );
    final trends = find.byKey(const ValueKey('trendCount'));
    expect(
      find.descendant(of: trends, matching: find.text('50')),
      findsOneWidget,
    );
    for (final (control, icon) in [
      (articles, Icons.article_outlined),
      (excerpt, Icons.short_text_rounded),
      (sourceLimit, Icons.rss_feed_rounded),
      (trends, Icons.trending_up),
    ]) {
      expect(
        find.descendant(of: control, matching: find.byIcon(icon)),
        findsOneWidget,
      );
    }
    for (final (control, option, hintKey) in [
      (articles, '20', 'webArticleLimitHint'),
      (excerpt, '12,000', 'webExcerptLimitHint'),
      (sourceLimit, '3', 'combinedSourceHint'),
      (trends, '200', 'trendCountHint'),
    ]) {
      await reveal(control);
      await t.tap(control);
      await t.pumpAndSettle();
      final choice = find.descendant(
        of: find.byType(PopupMenuItem<int>),
        matching: find.text(option),
      );
      await t.ensureVisible(choice);
      await t.pumpAndSettle();
      await t.tap(choice);
      await t.pumpAndSettle();
      final detail = find.descendant(
        of: control,
        matching: find.text(L10n.t(hintKey).replaceAll('{count}', option)),
      );
      expect(detail, findsOneWidget);
      expect(
        find.descendant(of: control, matching: find.text(option)),
        findsOneWidget,
      );
      for (final width in [320.0, 430.0, 1024.0]) {
        await t.binding.setSurfaceSize(Size(width, 850));
        await t.pumpAndSettle();
        await reveal(control);
        final row = t.getRect(control);
        final titleRow = find
            .descendant(of: control, matching: find.byType(Row))
            .first;
        expect(
          t.getTopLeft(detail).dy - t.getBottomLeft(titleRow).dy,
          closeTo(AppLayout.listItemGap, 0.01),
        );
        await t.tapAt(row.centerLeft + const Offset(8, 0));
        await t.pumpAndSettle();
        final current = find
            .ancestor(
              of: find.text(option),
              matching: find.byType(PopupMenuItem<int>),
            )
            .last;
        expect(current.hitTestable(), findsOneWidget);
        expect(t.getRect(current).right, closeTo(row.right, 1));
        expect(
          find.descendant(of: current, matching: find.text(option)),
          findsOneWidget,
        );
        await t.tapAt(const Offset(4, 4));
        await t.pumpAndSettle();
        expect(find.byType(PopupMenuItem<int>), findsNothing);
        expect(t.takeException(), isNull);
      }
    }
    await t.binding.setSurfaceSize(null);
    await t.pumpAndSettle();
    await reveal(toggle);
    await t.tap(toggle);
    await t.pumpAndSettle();
    expect(find.text(L10n.t('webResearchOff')), findsOneWidget);
    expect(articles, findsNothing);
    expect(excerpt, findsNothing);
    expect(
      find.descendant(of: trends, matching: find.text('200')),
      findsOneWidget,
    );
    await t.tap(toggle);
    await t.pumpAndSettle();
    expect(
      find.descendant(of: excerpt, matching: find.text('12,000')),
      findsOneWidget,
    );
    await open(agent.copyWith(profile: model), [model]);
    expect(find.text(L10n.t('selectTestedModel')), findsNothing);
    expect(find.text(L10n.t('exploreModel')), findsNothing);
    await t.scrollUntilVisible(
      settings,
      160,
      scrollable: find.byType(Scrollable).first,
    );
    expect(settings, findsOneWidget);
  });

  testWidgets(
    'the global catalog stays available without linking more than five sources',
    (t) async {
      L10n.applyLanguage('zh');
      final feeds = (await CatalogFeed.load()).map((e) => e.source).toList();
      final desk = _GestureDesk();
      final store = MemoryResearchStore();
      await store.save([
        ResearchAgent(
          id: 'catalog',
          name: 'Catalog',
          plan: ResearchPlan(subscriptions: feeds.take(5).toList()),
        ),
      ]);
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(store: store, desk: desk),
        ),
      );
      await t.pumpAndSettle();
      expect(desk.refreshes, 1);
      expect(find.byIcon(Icons.refresh), findsNothing);
      final button = find.byKey(const ValueKey('open-news'));
      await t.ensureVisible(button);
      await t.tap(button);
      await t.pumpAndSettle();
      final built = find.byType(ExpansionTile).evaluate().length;
      expect(built, inInclusiveRange(1, 5));
      expect(find.text(feeds.last.purpose), findsNothing);
      await t.drag(find.byType(RefreshIndicator), const Offset(0, 450));
      await t.pumpAndSettle();
      expect(desk.refreshes, 2);
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('empty model search can be cleared without leaving the picker', (
    t,
  ) async {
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
    for (final f in [
      find.byKey(const ValueKey('explore-settings')),
      find.text('AI 模型'),
      find.byKey(const ValueKey('catalog')),
    ]) {
      await t.tap(f);
      await t.pumpAndSettle();
    }
    await t.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'DeepSeek 联网搜索 结构化输出 工具调用');
    await t.pumpAndSettle();
    expect(find.text('联网搜索'), findsOneWidget);
    expect(find.text('原文读取'), findsOneWidget);
    expect(find.textContaining('deepseek-flash'), findsOneWidget);
    expect(find.textContaining('deepseek-v4-pro'), findsNothing);
    await t.enterText(find.byType(TextField), 'zzzzzz-no-such-model');
    await t.pump(const Duration(milliseconds: 200));
    await t.pumpAndSettle();
    expect(find.text('没有匹配结果'), findsOneWidget);
    await t.tap(find.byIcon(Icons.close).last);
    await t.pumpAndSettle();
    expect(find.text('没有匹配结果'), findsNothing);
    for (final (query, name) in [
      ('智谱 联网搜索', 'glm-5.4'),
      ('kimi 联网搜索', 'kimi-k3.1-pro'),
      ('通义千问 联网搜索', 'qwen3.7-plus'),
    ]) {
      await t.enterText(find.byType(TextField), query);
      await t.pumpAndSettle();
      expect(find.textContaining(name), findsWidgets);
    }
    await t.enterText(find.byType(TextField), '谷歌 flash-lite');
    await t.pumpAndSettle();
    expect(
      find.text('generativelanguage.googleapis.com · generateContent'),
      findsOneWidget,
    );
    expect(find.textContaining('api.openai.com'), findsNothing);
    expect(find.text('原文读取'), findsOneWidget);
    expect(find.text('结构化输出'), findsOneWidget);
    await t.tap(find.textContaining('gemini-3.5-flash-lite'));
    await t.pumpAndSettle();
    expect(find.text('gemini-3.5-flash-lite'), findsOneWidget);
    expect(find.text('Model ID'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
