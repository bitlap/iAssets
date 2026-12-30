import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/feeds/feed_pacer.dart';
import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/models/research_models.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/explore/explore_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

const xml = '''<rss version="2.0"><channel><item>
<title><![CDATA[Chip supply & demand]]></title>
<guid>same</guid><link>https://example.com/one</link>
<pubDate>Mon, 10 Feb 2025 10:00:00 GMT</pubDate>
</item></channel></rss>''';

const source = 'https://example.com/rss';
const plan = ResearchPlan(
  subscriptions: [
    (branch: ResearchBranch.industry, address: source, purpose: ''),
  ],
  hours: 3,
);
final agent = ResearchAgent(id: 'a', name: 'private name', plan: plan);
final feed = FeedSource(source, ResearchBranch.industry);
final event = feed.parse(xml).single;

void main() {
  setUpAll(() => initializeDateFormatting());
  test(
    'automatic checks persist per source, while manual checks bypass cache',
    () async {
      final dir = await Directory.systemTemp.createTemp('feed-open-');
      addTearDown(() => dir.delete(recursive: true));
      var calls = 0;
      ResearchDesk open() => ResearchDesk(
        directory: dir,
        fetcher: (_) async {
          calls++;
          return [event];
        },
      );
      final a = agent.copyWith(
        plan: ResearchPlan.fromJson(
          ResearchPlan(subscriptions: plan.sources, hours: 0).toJson(),
        ),
      );
      expect(a.plan.hours, 0);
      final desk = open();
      await desk.refresh(a, onOpen: true);
      await desk.refresh(a, onOpen: true);
      final b = ResearchAgent(id: 'b', name: 'B', plan: a.plan);
      await desk.refresh(b, onOpen: true);
      expect(desk.journal(b.id).visible(b), [event]);
      expect(calls, 1);
      final restarted = open();
      await restarted.refresh(a, onOpen: true);
      expect(calls, 1);
      final j = restarted.journal(a.id);
      expect(j.visible(a), [event]);
      void age(int hours) {
        final time = DateTime.now()
            .subtract(Duration(hours: hours))
            .millisecondsSinceEpoch;
        j.attempts[feed.id] = j.checked[feed.id] = time;
      }

      age(2);
      final defaults = agent.copyWith(
        plan: ResearchPlan(subscriptions: plan.sources),
      );
      await restarted.refresh(defaults);
      expect(calls, 1);
      age(23);
      await restarted.refresh(a);
      await restarted.refresh(a, onOpen: true);
      expect(calls, 1);
      // Age both agents, otherwise the second one still has a fresh response.
      await restarted.archive.db.run(
        (db) => db.execute('UPDATE checkpoints SET checked=0'),
      );
      await restarted.refresh(defaults);
      expect(calls, 2);
      await restarted.refresh(a, manual: true);
      expect(calls, 3);
      final next = open();
      await next.load();
      final expired = DateTime.now()
          .subtract(const Duration(hours: 24))
          .millisecondsSinceEpoch;
      next.journal(a.id).attempts[feed.id] =
          next.journal(a.id).checked[feed.id] = expired;
      await next.refresh(a, onOpen: true);
      expect(calls, 4);
    },
  );

  test(
    'a failed or empty source does not cause repeated requests on open',
    () async {
      final dir = await Directory.systemTemp.createTemp('feed-empty-');
      addTearDown(() => dir.delete(recursive: true));
      var calls = 0;
      final desk = ResearchDesk(
        directory: dir,
        fetcher: (_) async {
          if (++calls == 1) throw TimeoutException('offline');
          return [];
        },
      );
      await desk.refresh(agent, onOpen: true);
      await desk.refresh(agent, onOpen: true);
      expect(calls, 1);
      expect(desk.journal(agent.id).checked, isEmpty);
      await desk.refresh(agent, manual: true);
      await desk.refresh(agent, onOpen: true);
      expect(calls, 2);
      expect(desk.failed, isEmpty);
      expect(desk.journal(agent.id).checked, contains(feed.id));
    },
  );

  test(
    'feed pacing limits concurrency, origin bursts and expired work',
    () async {
      final queue = FeedPacer();
      final timer = Stopwatch()..start();
      final starts = <String, int>{};
      final hold = Completer<void>();
      final second = Completer<void>();
      Future<void> run(String key) => queue.run(key, () async {
        starts[key] = timer.elapsedMilliseconds;
        if (key == 'b') second.complete();
        await hold.future;
      });
      final a = run('a'), b = run('b');
      await second.future;
      final c = run('c');
      expect(starts.keys, ['a', 'b']);
      expect(starts['b']! - starts['a']!, greaterThanOrEqualTo(340));
      hold.complete();
      await Future.wait([a, b, c]);
      expect(starts['c']! - starts['b']!, greaterThanOrEqualTo(340));
      await expectLater(
        queue.run(
          'c',
          () async => fail('past deadline'),
          deadline: DateTime.now().add(const Duration(milliseconds: 20)),
        ),
        throwsA(isA<HttpException>()),
      );
      await queue.run('c', () async {
        expect(
          timer.elapsedMilliseconds - starts['c']!,
          greaterThanOrEqualTo(1490),
        );
      });
    },
  );

  test('RSS and Atom preserve link, timezone, type and stable identifiers', () {
    expect(event.fact, 'Chip supply & demand');
    for (final date in [
      '10 Feb 25 05:00:00 EST',
      '10 Feb 2025 06:00:00 EDT',
      '10 Feb 25 05:00:00 -0500',
    ]) {
      expect(
        feed
            .parse(xml.replaceFirst('10 Feb 2025 10:00:00 GMT', date))
            .single
            .publishedAt,
        event.publishedAt,
      );
    }
    expect(feed.parse(xml.replaceFirst('Chip', 'Energy')).single.id, event.id);
    const atom = '''<feed xmlns="http://www.w3.org/2005/Atom">
      <entry><title>Chip</title><link rel="self" href="https://example.com/feed"/>
      <link href="/new"/><id>one</id><published>2025-02-10T11:00:00+01:00</published>
      <updated>2025-02-11T12:00:00Z</updated></entry></feed>''';
    final other = feed.parse(atom).single;
    expect(other.publishedAt, event.publishedAt);
    expect(other.version, greaterThan(event.version));
    expect(other.source.toString(), 'https://example.com/new');
    expect(
      feed
          .parse(xml.replaceFirst('GMT', '+0100'))
          .single
          .publishedAt
          .toUtc()
          .hour,
      9,
    );
    expect(() => feed.parse('<!DOCTYPE rss>$xml'), throwsFormatException);
    expect(
      () => feed.parse(xml.replaceFirst('https://', 'http://')),
      throwsFormatException,
    );
    expect(ResearchPlan.accepts('https://x.y/?token=private'), isFalse);
    expect(ResearchPlan.accepts('https://user@x.y/'), isFalse);
  });

  test(
    'failed notification releases only its own cooldown across restarts',
    () async {
      final dir = await Directory.systemTemp.createTemp('feed-alert-');
      addTearDown(() => dir.delete(recursive: true));
      final archive = ResearchDesk(directory: dir).archive;
      final a = agent.copyWith(
        plan: ResearchPlan(subscriptions: plan.sources, alerts: true),
      );
      final start = event.publishedAt.millisecondsSinceEpoch;
      Future<Set<String>> update(int offset) async {
        final result = await archive.ingest(
          a,
          feed.id,
          [event],
          {event.id: 'revision $offset'},
          start + offset,
        );
        return result.stories;
      }

      expect(await update(0), isEmpty);
      final first = await update(1);
      expect(first, isNotEmpty);
      final claim = await archive.reserveAlert(start + 1, first);
      expect(claim, isNotNull);
      await archive.releaseAlert(start + 1, claim!.previous);
      expect(await update(1), isEmpty);
      final restored = ResearchDesk(directory: dir).archive;
      final next = await update(2);
      expect(await restored.reserveAlert(start + 2, next), isNotNull);
      await archive.releaseAlert(start + 1, claim.previous);
      expect(await archive.reserveAlert(start + 3, await update(3)), isNull);
      final later = start + const Duration(hours: 9).inMilliseconds;
      expect(await restored.reserveAlert(later, next), isNull);
      final corrected = await update(4);
      final concurrent = await Future.wait([
        archive.reserveAlert(later, corrected),
        restored.reserveAlert(later, corrected),
      ]);
      expect(concurrent.whereType<Object>(), hasLength(1));
    },
  );

  test(
    'alerts skip backfill and duplicates, corrected evidence marks history',
    () {
      final j = Journal();
      final now = event.publishedAt.add(const Duration(minutes: 1));
      expect(j.merge(agent, feed, [event], now), isFalse);
      expect(j.merge(agent, feed, [event], now), isFalse);
      final corrected = feed
          .parse(xml.replaceFirst('Chip', 'Chip capital'))
          .single;
      expect(j.merge(agent, feed, [corrected], now), isTrue);
      expect(j.merge(agent, feed, [corrected], now), isFalse);
      expect(j.changes, contains(event.id));
      expect(j.visible(agent).single.fact, corrected.fact);
      expect(j.visible(agent.copyWith(plan: const ResearchPlan())), isEmpty);
      expect(ResearchPlan.fromJson(plan.toJson()).toJson(), plan.toJson());
    },
  );

  test(
    'automatic checkpoints, single flight, cancellation and persistent archive',
    () async {
      final dir = await Directory.systemTemp.createTemp('feed-');
      addTearDown(() => dir.delete(recursive: true));
      var calls = 0;
      final wait = Completer<List<PublicEvidence>>();
      final started = Completer<void>();
      final d = ResearchDesk(
        directory: dir,
        fetcher: (_) async {
          calls++;
          if (!started.isCompleted) started.complete();
          return wait.future;
        },
      );
      await d.load();
      final run = d.refresh(agent);
      await started.future;
      await d.refresh(agent);
      await d.edited(agent, null);
      wait.complete([event]);
      await run;
      expect(calls, 1);
      expect(d.journal(agent.id).events, isEmpty);
      await d.refresh(agent);
      await d.refresh(agent);
      expect(calls, 2);
      final report = ResearchReport(
        DateTime.now(),
        'local',
        [event],
        [
          (text: 'Chip', evidenceIds: {event.id}),
        ],
      );
      await d.report(agent.id, report);
      final read = ResearchDesk(directory: dir);
      await read.load();
      final j = read.journal(agent.id);
      expect(j.events.values.single, event);
      expect(j.reports.single.claims.single.evidenceIds, {event.id});
      await read.report(agent.id, j.reports.single, remove: true);
      await read.edited(agent, agent.copyWith(plan: const ResearchPlan()));
      expect(j.reports, isEmpty);
      expect(j.events, isEmpty);
    },
  );

  test(
    'failure keeps prior evidence, disabled automation allows manual fetch',
    () async {
      final dir = await Directory.systemTemp.createTemp('feed-failure-');
      addTearDown(() => dir.delete(recursive: true));
      var calls = 0;
      final desk = ResearchDesk(
        directory: dir,
        fetcher: (_) async {
          if (++calls > 1) throw const HttpException('offline');
          return [event];
        },
      );
      await desk.refresh(agent);
      await desk.refresh(
        agent.copyWith(
          plan: const ResearchPlan(
            paused: true,
            subscriptions: [
              (branch: ResearchBranch.industry, address: source, purpose: ''),
            ],
          ),
        ),
        manual: true,
      );
      expect(calls, 2);
      await desk.refresh(agent, manual: true);
      expect(desk.failed, contains(agent.id));
      expect(desk.journal(agent.id).visible(agent), [event]);
    },
  );

  test(
    'custom HTTPS uses the specified endpoint and isolates credentials',
    () async {
      const credential = 'fixture-auth-only-73ad9c';
      const profile = ModelProfile(
        service: ModelService.custom,
        model: 'demo-v1',
        endpoint: 'https://model.example.com/v1',
      );
      final client = MockClient((request) async {
        expect(
          request.url.toString(),
          'https://model.example.com/v1/chat/completions',
        );
        expect(request.headers['authorization'], 'Bearer $credential');
        expect(request.followRedirects, isFalse);
        expect(request.body, contains('Chip supply'));
        expect(request.body, isNot(contains('private name')));
        expect(request.body, isNot(contains(credential)));
        expect(request.body, isNot(contains('example.com/one')));
        const summary = '[{"text":"Chip supply","id":1}]';
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'content': summary},
              },
            ],
          }),
          200,
        );
      });
      final provider = BriefProvider(
        profile.service,
        token: credential,
        client: client,
      );
      final results = await PublicResearch(providers: [provider]).summarize(
        profile: profile,
        events: [event],
        authorize: (_, _) async => true,
      );
      expect(results.single.evidenceIds, {event.id});
    },
  );

  test('inline links and unknown references rejected', () {
    for (final value in ['https://spurious.example', 'See www.example.com']) {
      expect(
        BriefProvider.decode(
          jsonEncode([
            {'text': value, 'id': 1},
          ]),
          [event],
        ),
        isEmpty,
      );
    }
    expect(
      BriefProvider.decode('[{"id":2,"text":"Unknown"}]', [event]),
      isEmpty,
    );
  });

  test('independent purposes and source-scoped removal', () async {
    const second = (
      branch: ResearchBranch.industry,
      address: 'https://example.com/other',
      purpose: 'private purpose',
    );
    final multi = ResearchPlan(subscriptions: [...plan.sources, second]);
    expect(ResearchPlan.fromJson(multi.toJson()).sources, multi.sources);
    expect(const ResearchPlan(subscriptions: [second, second]).valid, isFalse);
    final a = agent.copyWith(plan: multi);
    final d = ResearchDesk(transient: true);
    final other = FeedSource(second.address, second.branch);
    final j = d.journal(agent.id);
    j.merge(a, feed, [event], DateTime.now());
    j.merge(a, other, other.parse(xml), DateTime.now());
    final restored = Journal.fromJson(jsonDecode(jsonEncode(j.toJson())));
    expect(restored.visible(a), hasLength(1));
    expect(restored.visible(a, bySource: true), hasLength(2));
    expect(restored.visible(a, origin: other.id).single.id, isNot(event.id));
    expect(
      BriefProvider.prompt(restored.visible(a), 'en'),
      isNot(contains(second.purpose)),
    );
    await d.edited(a, agent);
    expect(j.visible(agent), [event]);
    expect(j.checked.keys, [feed.id]);
    expect(j.origins.keys, [event.id]);
  });

  test(
    'preset addresses cannot be overridden or restored from external input',
    () {
      final preset = ModelProfile.presets.first;
      final modified = ModelProfile.fromJson({
        ...preset.toJson(),
        'endpoint': 'https://gateway.example',
        'protocol': 'messages',
      });
      expect(
        BriefProvider.target(modified).toString(),
        'https://api.openai.com/v1/responses',
      );
      expect(modified.wire, ModelProtocol.responses);
      expect(modified.toJson().keys, unorderedEquals(['service', 'model']));
      expect(
        () => BriefProvider.target(
          ModelProfile(
            service: preset.service,
            model: preset.model,
            endpoint: 'https://gateway.example',
          ),
        ),
        throwsArgumentError,
      );
    },
  );

  test('every preset targets the publisher with its native authentication and schema', () async {
    const hosts = {
      ModelService.openAI: 'api.openai.com',
      ModelService.anthropic: 'api.anthropic.com',
      ModelService.gemini: 'generativelanguage.googleapis.com',
      ModelService.deepSeek: 'api.deepseek.com',
      ModelService.mistral: 'api.mistral.ai',
      ModelService.xai: 'api.x.ai',
      ModelService.alibaba: 'dashscope-intl.aliyuncs.com',
      ModelService.moonshot: 'api.moonshot.ai',
      ModelService.zai: 'api.z.ai',
      ModelService.bigmodel: 'open.bigmodel.cn',
      ModelService.minimax: 'api.minimax.io',
      ModelService.cohere: 'api.cohere.ai',
      ModelService.amazon: 'bedrock-runtime.us-east-1.amazonaws.com',
    };
    expect(
      ModelProfile.presets.map((m) => m.service).toSet(),
      hosts.keys.toSet(),
    );
    expect(
      ModelProfile.presets.map((m) => m.wire).toSet(),
      ModelProtocol.values.toSet(),
    );
    for (final preset in ModelProfile.presets) {
      final profile = ModelProfile.fromJson(preset.toJson());
      expect(profile.valid, isTrue);
      final wire = profile.wire;
      const rows = '[{"text":"Chip supply","ids":[1]}]';
      final structured =
          {
            ModelService.openAI,
            ModelService.xai,
            ModelService.anthropic,
            ModelService.gemini,
            ModelService.deepSeek,
            ModelService.moonshot,
            ModelService.bigmodel,
          }.contains(profile.service) ||
          (profile.service == ModelService.zai &&
              profile.model.startsWith('glm-5.') &&
              profile.model != 'glm-5.1');
      final summary = structured ? '{"items":$rows}' : rows;
      final client = MockClient((req) async {
        expect(req.url.host, hosts[profile.service]);
        expect(req.url.scheme, 'https');
        expect(req.url.hasQuery, isFalse);
        expect(
          req.headers.keys.where(
            (k) => [
              'authorization',
              'x-api-key',
              'x-goog-api-key',
            ].contains(k.toLowerCase()),
          ),
          hasLength(1),
        );
        expect(req.followRedirects, isFalse);
        expect(req.body, isNot(contains('private purpose')));
        final data = jsonDecode(req.body);
        expect(req.body, contains('professional financial investment'));
        expect(switch (wire) {
          ModelProtocol.messages => data['system'],
          ModelProtocol.converse => data['system'][0]['text'],
          ModelProtocol.generate =>
            data['systemInstruction']['parts'][0]['text'],
          ModelProtocol.responses => data['instructions'],
          ModelProtocol.chat => data['messages'][0]['content'],
        }, BriefProvider.systemInstructions);
        final Json result;
        switch (wire) {
          case ModelProtocol.converse:
            expect(req.url.path, endsWith('/converse'));
            expect(
              data['messages'][0]['content'][0]['text'],
              contains('Chip supply'),
            );
            expect(req.headers['authorization'], 'Bearer temp');
            result = {
              'output': {
                'message': {
                  'content': [
                    {'text': summary},
                  ],
                },
              },
            };
          case ModelProtocol.responses:
            expect(req.url.path, endsWith('/responses'));
            expect(data['input'], contains('Chip supply'));
            expect(data['store'], isFalse);
            expect(req.headers['authorization'], 'Bearer temp');
            result = {
              'output': [
                {'type': 'reasoning'},
                {
                  'type': 'message',
                  'content': [
                    {'type': 'output_text', 'text': summary},
                  ],
                },
              ],
            };
          case ModelProtocol.generate:
            expect(
              req.url.path,
              endsWith('/models/${profile.model}:generateContent'),
            );
            expect(req.headers['x-goog-api-key'], 'temp');
            expect(
              data['contents'][0]['parts'][0]['text'],
              contains('Chip supply'),
            );
            result = {
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {'thought': true, 'text': 'hidden'},
                      {'text': summary},
                    ],
                  },
                },
              ],
            };
          case ModelProtocol.messages:
            expect(req.url.path, endsWith('/messages'));
            expect(req.headers['x-api-key'], 'temp');
            expect(data['model'], profile.model);
            result = {
              'content': [
                {'type': 'text', 'text': summary},
              ],
            };
          case ModelProtocol.chat:
            expect(req.url.path, endsWith('/chat/completions'));
            expect(req.headers['authorization'], 'Bearer temp');
            expect(data['model'], profile.model);
            result = {
              'choices': [
                {
                  'message': {'content': summary},
                },
              ],
            };
        }
        return http.Response(jsonEncode(result), 200);
      });
      final claims = await BriefProvider(
        profile.service,
        client: client,
        token: 'temp',
      ).summarize(profile, [event]);
      expect(claims.single.text, 'Chip supply');
    }
  });

  testWidgets('configure sources, open and persist report in isolated store', (
    tester,
  ) async {
    L10n.applyLanguage('zh');
    final store = MemoryResearchStore();
    final desk = ResearchDesk(transient: true);
    await store.save([agent]);
    desk.journal(agent.id).merge(agent, feed, [event], DateTime.now());
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        home: ExplorePage(store: store, desk: desk),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      if (finder.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          finder,
          300,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await Scrollable.ensureVisible(tester.element(finder), alignment: 0.4);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    expect(find.text('资讯源'), findsNothing);
    await tap(find.byKey(const ValueKey('explore-settings')));
    await tap(find.text('资讯源'));
    final manual = find.byKey(const ValueKey('feed-manual'));
    final catalog = find.byKey(const ValueKey('feed-catalog'));
    for (final button in [manual, catalog]) {
      expect(tester.widget(button), isA<TextButton>());
      expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
    }
    expect(tester.getSize(manual).height, tester.getSize(catalog).height);
    await tap(manual);
    await tap(find.widgetWithText(PopupMenuItem<ResearchBranch>, '工业与建设'));
    await tester.enterText(
      find.byKey(const ValueKey('feed-industry')).last,
      'https://example.com/new',
    );
    await tester.pumpAndSettle();
    await tap(find.text('保存'));
    expect((await store.load()).single.plan.sources.length, 1);
    expect(find.text('Chip supply & demand'), findsNothing);
    await tap(find.byKey(const ValueKey('open-news')));
    expect(find.text('Chip supply & demand'), findsNothing);
    expect(find.text('生成资讯报告'), findsNothing);
    await tap(find.text('example.com'));
    expect(find.text('Chip supply & demand'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('生成资讯报告')).dy,
      lessThan(tester.getTopLeft(find.text('Chip supply & demand')).dy),
    );
    expect(find.text(L10n.t('newsRefreshHint')), findsOneWidget);
    expect(find.text(L10n.t('sourceReportFee')), findsOneWidget);
    expect(find.text(L10n.t('combinedFee')), findsNothing);
    expect(desk.journal(agent.id).reports, isEmpty);
    await tap(find.byIcon(Icons.arrow_back_ios_new));
    expect(find.text(L10n.t('combinedFee')), findsOneWidget);
    await tap(find.text('生成综合报告'));
    expect(find.byKey(const ValueKey('choose-model')), findsOneWidget);
    expect(find.byKey(const ValueKey('catalog')), findsNothing);
    expect(desk.journal(agent.id).reports, isEmpty);
    await tap(find.byIcon(Icons.arrow_back_ios_new));
    final ignored = (
      id: 'unused',
      version: 1,
      branch: event.branch,
      publishedAt: event.publishedAt,
      source: Uri.parse('https://example.com/unused'),
      fact: 'Uncited headline',
    );
    final origin = ResearchReport(
      DateTime.now().subtract(const Duration(minutes: 1)),
      'Source Model',
      [event],
      [
        (text: '独立资讯分析', evidenceIds: {event.id}),
      ],
      sourceId: feed.id,
    );
    await desk.report(agent.id, origin);
    await desk.report(
      agent.id,
      ResearchReport(
        DateTime.now(),
        'test',
        [ignored, event],
        [
          (text: '供需尚待验证', evidenceIds: {event.id}),
        ],
        coverage: 'SO',
        sourceReportKeys: [origin.key],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('更新报告'), findsOneWidget);
    await tap(find.byKey(const ValueKey('view-original')));
    expect(find.text('供需尚待验证'), findsOneWidget);
    await tap(find.byIcon(Icons.arrow_back_ios_new));
    expect(desk.journal(agent.id).reports, hasLength(2));
    await tap(find.byKey(const ValueKey('latest-report')));
    expect(find.text('[1] Chip supply & demand'), findsNothing);
    expect(find.text('供需尚待验证'), findsOneWidget);
    expect(find.text('原文 · 1'), findsOneWidget);
    expect(find.text('摘要 · 1'), findsOneWidget);
    expect(find.text('仅标题 · 0'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(L10n.t('exploreNotice'))).dy,
      lessThan(tester.getTopLeft(find.text('供需尚待验证')).dy),
    );
    for (final (key, title) in [
      ('report-evidence', 'analysisSource'),
      ('report-inputs', 'relatedReports'),
    ]) {
      final tile = find.byKey(ValueKey(key));
      expect(
        find.descendant(of: tile, matching: find.text(L10n.t(title))),
        findsOneWidget,
      );
      expect(tester.widget<ExpansionTile>(tile).subtitle, isNotNull);
    }
    await tap(find.byKey(const ValueKey('report-evidence')));
    expect(find.text('[1] Chip supply & demand'), findsOneWidget);
    expect(find.textContaining('Uncited headline'), findsNothing);
    await tap(find.byKey(const ValueKey('report-inputs')));
    await tap(find.byKey(ValueKey('report-input-${origin.key}')));
    expect(find.text('独立资讯分析'), findsOneWidget);
    await tap(find.byIcon(Icons.arrow_back_ios_new));
    await tap(find.byIcon(Icons.arrow_back_ios_new));
    expect(desk.journal(agent.id).reports.first.events, [ignored, event]);
  });
}
