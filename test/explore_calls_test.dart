import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assets/ai/models/model_calls.dart';
import 'package:assets/ai/models/model_capabilities.dart';
import 'package:assets/ai/models/model_tokens.dart';
import 'package:assets/ai/core/research_failure.dart';
import 'package:assets/ai/core/research_limits.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/storage/research_database.dart';
import 'package:assets/ai/storage/research_credential.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/models/research_models.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const profile = ModelProfile(service: ModelService.deepSeek, model: 'test');
  late Directory directory;
  late ModelCalls calls;
  final day = DateTime(2026, 12, 31, 23, 59);
  final tomorrow = DateTime(2027);
  PublicEvidence event(int n, String title, {int version = 1, int hours = 0}) =>
      (
        id: 'id$n',
        version: version,
        branch: ResearchBranch.company,
        publishedAt: day.add(Duration(hours: hours)),
        source: Uri.parse('https://example.org/$n'),
        fact: title,
      );
  final events = [event(1, 'ABC update'), event(2, 'XYZ update')];
  final request = ModelRequest(profile, events, 'en', null);
  Future<bool> allow() async => true;
  Future<List<ResearchClaim>> result() async => [
    (text: 'Update', evidenceIds: {'id1'}),
  ];

  test(
    'trend requests accept 200 headlines and resolve citation 200',
    () async {
      final packet = List.generate(200, (i) => event(i, 'Headline $i'));
      final provider = BriefProvider(
        profile.service,
        token: 'test',
        trend: true,
        client: MockClient((req) async {
          expect(req.body, contains('Headline 199'));
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': '[{"ids":[200],"text":"Demand shifted across the period."}]',
                  },
                },
              ],
            }),
            200,
          );
        }),
      );
      final claims = await provider.summarize(profile, packet);
      expect(claims.single.evidenceIds, {'id199'});
      await expectLater(
        provider.summarize(profile, [...packet, event(201, 'Extra')]),
        throwsArgumentError,
      );
    },
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('model-tests');
    calls = ModelCalls(ResearchDatabase(directory), 'one');
  });
  tearDown(() async => directory.delete(recursive: true));

  test('a cancellation at the debit boundary costs no model call', () async {
    await expectLater(
      calls.lookup(
        () async => fail('sent after cancellation'),
        authorize: () async => false,
      ),
      throwsA(isA<Exception>()),
    );
    expect((await calls.usage()).total, 0);
  });

  test(
    'only a change to the visible screening preview costs a new call',
    () async {
      Future<List<int>> check(String summary) => calls.screen(
        profile,
        events,
        [],
        () async => [],
        authorize: allow,
        summaries: {'id1': summary},
      );
      final prefix = 'x' * ResearchLimits.screeningSummaryRunes;
      await check(prefix);
      await check('${prefix}more');
      expect((await calls.usage()).total, 1);
      await check('new summary');
      expect((await calls.usage()).total, 2);
    },
  );

  test('abstention survives reopening without reading or charging, transport and empty replies retry', () async {
    var reads = 0;
    Future<List<ResearchClaim>> run(
      ModelCalls client,
      ModelRequest input,
      Exception error,
    ) => client.run(
      input,
      () async => throw error,
      authorize: allow,
      beforeSend: () async {
        reads++;
      },
    );
    const abstain = InsufficientEvidence();
    const failed = ResearchFailure('aiReportEmpty');
    await expectLater(
      run(calls, request, abstain),
      throwsA(isA<InsufficientEvidence>()),
    );
    final reopened = ModelCalls(ResearchDatabase(directory), 'one');
    await expectLater(
      run(reopened, request, failed),
      throwsA(isA<InsufficientEvidence>()),
    );
    expect(reads, 1);
    expect((await calls.usage()).total, 1);
    final changed = ModelRequest(
      profile,
      events,
      'en',
      null,
      summarySignature: 'changed',
    );
    for (final error in [
      failed,
      const ResearchFailure('aiReportFormat'),
      const SocketException('offline'),
    ]) {
      await expectLater(run(reopened, changed, error), throwsA(same(error)));
    }
    expect(reads, 4);
    expect((await calls.usage()).total, 4);
  });

  test(
    'custom remote model needs a nonblank credential before probing',
    () async {
      const remote = ModelProfile(
        service: ModelService.custom,
        model: 'test',
        endpoint: 'https://example.com/v1',
      );
      for (final key in ['', '   ']) {
        final provider = BriefProvider(
          ModelService.custom,
          token: key,
          client: MockClient((_) async => fail('unexpected network call')),
        );
        expect(await calls.test(remote, provider), isFalse);
        expect(calls.verified(remote, key), isFalse);
      }
      expect((await calls.usage()).total, 0);
    },
  );

  test(
    'model budget is shared across agents without mixing their caches',
    () async {
      final key = ResearchCredential.forModel(profile);
      final a = ModelCalls(calls.db, 'first', budget: key.budget);
      final b = ModelCalls(calls.db, 'second', budget: key.budget);
      await a.configure(CallLimit.total, 1);
      await a.reserve();
      expect((await b.usage()).exhausted, isTrue);
      await expectLater(b.reserve(), throwsA(isA<LimitReached>()));
      expect((await calls.usage()).total, 0);
    },
  );

  test('only verified credentials can be used for reports', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final saved = ResearchCredential(
      ResearchAgent(id: 'one', name: 'first', profile: profile),
    );
    final other = ResearchCredential(
      ResearchAgent(
        id: 'two',
        name: 'second',
        profile: const ModelProfile(
          service: ModelService.deepSeek,
          model: 'different',
        ),
      ),
    );
    var reads = 0;
    messenger.setMockMethodCallHandler(exploreChannel, (call) async {
      if (call.method == 'saveKey') return null;
      if (call.method == 'hasKey') {
        return call.arguments['account'] == saved.account;
      }
      if (call.method == 'readKey') {
        reads++;
        expect(call.arguments['account'], saved.account);
        return 'key';
      }
      throw StateError('Unexpected method');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(exploreChannel, null));
    expect(await saved.forReport(calls.db), isNull);
    expect(reads, 0);
    final provider = BriefProvider(
      profile.service,
      token: 'key',
      client: MockClient(
        (request) async => http.Response(
          r'{"choices":[{"message":{"content":"[{\"id\":1,\"text\":\"OK\"}]"}}]}',
          200,
        ),
      ),
    );
    expect(await calls.test(profile, provider), isTrue);
    await saved.saveTested(calls, profile, 'key');
    // A successful probe is never permission to send research data.
    expect(await saved.forReport(calls.db), isNull);
    expect(reads, 0);
    await saved.setReportSharing(calls.db, true);
    expect(await other.allowsReports(calls.db), isFalse);
    expect(await saved.allowsReports(ResearchDatabase(directory)), isTrue);
    expect(await saved.forReport(calls.db), 'key');
    expect(await other.forReport(calls.db), isNull);
    expect(await saved.capabilities(calls.db), isEmpty);
    await saved.recordCapabilities(calls.db, {ModelFeature.search});
    expect(await other.capabilities(calls.db), isEmpty);
    expect(await saved.capabilities(ResearchDatabase(directory)), {
      ModelFeature.search,
    });
    await saved.clearVerification(calls.db);
    expect(await saved.allowsReports(calls.db), isFalse);
    expect(await saved.forReport(calls.db), isNull);
    expect(reads, 1);
    expect(await saved.capabilities(calls.db), isEmpty);
    await saved.saveTested(calls, profile, 'key');
    await saved.setReportSharing(calls.db, true);
    await saved.recordCapabilities(calls.db, {ModelFeature.structured});
    await saved.saveTested(calls, profile, 'key');
    expect(await saved.capabilities(calls.db), {ModelFeature.structured});
    final replacement = BriefProvider(
      profile.service,
      token: 'another',
      client: provider.client,
    );
    expect(await calls.test(profile, replacement), isTrue);
    await saved.saveTested(calls, profile, 'another');
    expect(await saved.allowsReports(calls.db), isFalse);
    expect(await saved.capabilities(calls.db), isEmpty);
  });

  test('unlimited by default, limits survive restart and changes, daily rolls over', () async {
    expect((await calls.usage()).mode, CallLimit.unlimited);
    await calls.reserve(now: day);
    await calls.configure(CallLimit.daily, 1);
    await expectLater(calls.reserve(now: day), throwsA(isA<LimitReached>()));
    final other = ModelCalls(ResearchDatabase(directory), 'one');
    expect((await other.usage(now: tomorrow)).today, 0);
    await other.reserve(now: tomorrow);
    await calls.configure(CallLimit.total, 2);
    await expectLater(
      other.reserve(now: tomorrow.add(const Duration(days: 1))),
      throwsA(isA<LimitReached>()),
    );
    expect((await ModelCalls(calls.db, 'two').usage()).total, 0);
    await calls.configure(CallLimit.unlimited, 0);
    await calls.reserve();
    expect((await calls.usage()).total, 3);
    await expectLater(calls.configure(CallLimit.daily, 0), throwsArgumentError);
  });

  test('simultaneous reservations never overdraw', () async {
    await calls.configure(CallLimit.total, 2);
    final accepted = await Future.wait(
      List.generate(7, (_) async {
        try {
          await calls.reserve();
          return true;
        } on LimitReached {
          return false;
        }
      }),
    );
    expect(accepted.where((v) => v), hasLength(2));
    expect((await calls.usage()).total, 2);
  });

  test('provider usage counts cache and reasoning only when separate', () {
    for (final wire in ModelProtocol.values) {
      final fields = switch (wire) {
        ModelProtocol.chat => {'prompt_tokens': 12, 'completion_tokens': 7},
        ModelProtocol.responses => {
          'input_tokens': 12,
          'output_tokens': 7,
          'output_tokens_details': {'reasoning_tokens': 5},
        },
        ModelProtocol.messages => {
          'input_tokens': 2,
          'cache_creation_input_tokens': 6,
          'cache_read_input_tokens': 4,
          'output_tokens': 7,
        },
        ModelProtocol.generate => {
          'promptTokenCount': 12,
          'cachedContentTokenCount': 4,
          'candidatesTokenCount': 2,
          'thoughtsTokenCount': 5,
        },
        ModelProtocol.converse => {
          'inputTokens': 2,
          'cacheReadInputTokens': 6,
          'cacheWriteInputTokens': 4,
          'outputTokens': 7,
        },
      };
      final key = wire == ModelProtocol.generate ? 'usageMetadata' : 'usage';
      expect(readModelTokens(wire, {key: fields}), (input: 12, output: 7));
      expect(readModelTokens(wire, {}), isNull);
      expect(readModelTokens(wire, {key: 'unknown'}), isNull);
    }
    expect(
      readModelTokens(ModelProtocol.chat, {
        'usage': {'prompt_tokens': -1, 'completion_tokens': 4},
      }),
      isNull,
    );
  });

  test(
    'token counters share a model budget, reset daily and persist totals',
    () async {
      final other = ModelCalls(calls.db, 'another', budget: calls.budget);
      await calls.reserve(now: day);
      await calls.recordTokens((input: 11, output: 2));
      expect((await other.usage(now: day)).todayTokens, (
        input: 11,
        output: 2,
        reported: 1,
      ));
      expect((await other.usage(now: tomorrow)).todayTokens.reported, 0);
      await calls.reserve(now: day);
      await other.reserve(now: tomorrow);
      await other.reserve(now: tomorrow);
      await Future.wait([
        other.recordTokens((input: 13, output: 5)),
        calls.recordTokens((input: 20, output: 3), startedAt: day),
        calls.recordTokens((input: 1, output: 1)),
      ]);
      await calls.configure(CallLimit.daily, 10);
      final state = await calls.usage(now: tomorrow);
      expect(state.totalTokens, (input: 45, output: 11, reported: 4));
      expect(state.todayTokens, (input: 14, output: 6, reported: 2));
      expect(
        (await ModelCalls(calls.db, 'unrelated').usage()).totalTokens.reported,
        0,
      );
      await calls.db.run((db) => ResearchDatabase.remove(db, 'one'));
      expect((await calls.usage()).totalTokens.reported, 0);
    },
  );

  test('probe sends only fixed test text, rejects malformed output, respects quota', () async {
    await calls.configure(CallLimit.total, 2);
    var count = 0;
    final provider = BriefProvider(
      profile.service,
      token: 'test-key',
      client: MockClient((req) async {
        count++;
        expect(req.headers['authorization'], 'Bearer test-key');
        expect(
          jsonDecode(req.body)['messages'].single['content'],
          BriefProvider.probeText,
        );
        return http.Response(
          jsonEncode({
            'usage': {'prompt_tokens': 5, 'completion_tokens': 3},
            'choices': [
              {
                'message': {
                  'content': count == 1 ? '[{"id":1,"text":"OK"}]' : '[]',
                },
              },
            ],
          }),
          200,
        );
      }),
    );
    expect(await calls.test(profile, provider), isTrue);
    expect(ModelCalls(calls.db, 'one').verified(profile, 'test-key'), isTrue);
    expect(calls.verified(profile, 'different'), isFalse);
    await expectLater(
      ResearchCredential.forModel(profile).saveTested(calls, profile, 'wrong'),
      throwsStateError,
    );
    expect(ModelCalls(calls.db, 'two').verified(profile, 'test-key'), isFalse);
    expect(await calls.test(profile, provider), isFalse);
    expect(calls.verified(profile, 'test-key'), isFalse);
    await expectLater(
      calls.test(profile, provider),
      throwsA(isA<LimitReached>()),
    );
    expect(count, 2);
    expect((await calls.usage()).totalTokens, (
      input: 10,
      output: 6,
      reported: 2,
    ));
  });

  test('one shared remote call for selected headlines', () async {
    final batch = [event(1, 'ABC news'), event(13, 'XYZ news')];
    final req = ModelRequest(profile, batch, 'en', null);
    var count = 0;
    final provider = BriefProvider(
      profile.service,
      token: 'test-key',
      onTokens: calls.recordTokens,
      client: MockClient((r) async {
        count++;
        expect(r.body, contains('XYZ news'));
        expect(r.body, contains('ABC news'));
        expect(r.body, isNot(contains('Private')));
        return http.Response(
          jsonEncode({
            'usage': {'prompt_tokens': 33, 'completion_tokens': 9},
            'choices': [
              {
                'message': {'content': '[{"id":1,"text":"News"}]'},
              },
            ],
          }),
          200,
        );
      }),
    );
    Future<List<ResearchClaim>> send() => provider.summarize(profile, batch);
    await calls.configure(CallLimit.total, 1);
    await Future.wait(
      List.generate(5, (_) => calls.run(req, send, authorize: allow)),
    );
    final reopened = ModelCalls(ResearchDatabase(directory), 'one');
    expect(
      (await reopened.run(req, send, authorize: allow)).single.text,
      'News',
    );
    expect(count, 1);
    expect((await reopened.usage()).total, 1);
    expect((await reopened.usage()).totalTokens, (
      input: 33,
      output: 9,
      reported: 1,
    ));
  });

  test('manual regeneration bypasses cached claims and replaces them only on success', () async {
    await calls.run(request, result, authorize: allow);
    await expectLater(
      calls.run(
        request,
        () async => throw const FormatException('invalid'),
        authorize: allow,
        regenerate: true,
      ),
      throwsFormatException,
    );
    expect((await calls.cached(request))!.single.text, 'Update');
    await calls.run(
      request,
      () async => [
        (text: 'Fresh result', evidenceIds: {'id1'}),
      ],
      authorize: allow,
      regenerate: true,
    );
    expect(
      (await calls.run(request, result, authorize: allow)).single.text,
      'Fresh result',
    );
    expect((await calls.usage()).total, 3);
  });

  ModelCalls peer() => ModelCalls(calls.db, 'other', budget: calls.budget);
  test(
    'queued agents respect a shared 429 without spending another call',
    () async {
      final started = Completer<void>(), finish = Completer<void>();
      var sends = 0;
      final failure = ResearchFailure.httpStatus(429, retryAfter: '60');
      final first = calls.run(request, () async {
        sends++;
        started.complete();
        await finish.future;
        throw failure;
      }, authorize: allow);
      final check1 = expectLater(first, throwsA(same(failure)));
      await started.future;
      final second = peer().run(request, () async {
        sends++;
        return result();
      }, authorize: allow);
      final check2 = expectLater(second, throwsA(same(failure)));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      finish.complete();
      await Future.wait([check1, check2]);
      expect(sends, 1);
      expect((await calls.usage()).total, 1);
    },
  );
  test('concurrent optional searches leave one call for analysis', () async {
    await calls.configure(CallLimit.total, 2);
    final values = await Future.wait([
      calls.lookup(() async => 1),
      peer().lookup(() async => 2),
    ]);
    expect(values.whereType<int>(), hasLength(1));
    expect((await calls.usage()).total, 1);
    await peer().run(request, result, authorize: allow);
    expect((await calls.usage()).total, 2);
  });
  test('cancellation while queued skips dispatch and accounting', () async {
    final started = Completer<void>(), finish = Completer<void>();
    var active = true;
    final first = calls.run(request, () async {
      started.complete();
      await finish.future;
      return result();
    }, authorize: allow);
    await started.future;
    final second = peer().run(request, result, authorize: () async => active);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    active = false;
    finish.complete();
    await first;
    expect(await second, isEmpty);
    expect((await calls.usage()).total, 1);
  });
  test('cache keyed by researcher, period, input version, provider and language, survives time changes and clears', () async {
    await calls.run(request, result, authorize: allow);
    expect(await calls.cached(request), isNotNull);
    expect(await ModelCalls(calls.db, 'other').cached(request), isNull);
    for (final changed in [
      ModelRequest(profile, events, 'zh', null),
      ModelRequest(profile, events, 'en', day),
      ModelRequest(
        profile,
        [event(1, 'ABC update', version: 2), events.last],
        'en',
        null,
      ),
      ModelRequest(
        const ModelProfile(service: ModelService.mistral, model: 'test'),
        events,
        'en',
        null,
      ),
    ]) {
      expect(await calls.cached(changed), isNull);
    }
    await calls.db.run((d) => d.execute('UPDATE model_cache SET created=0'));
    expect(await calls.cached(request), isNotNull);
    await calls.run(request, result, authorize: allow);
    await ResearchArchive(calls.db).clear('one');
    expect(await calls.cached(request), isNull);
    expect((await calls.usage()).total, 1);
    await calls.db.run((d) => ResearchDatabase.remove(d, 'one'));
    expect((await calls.usage()).total, 0);
  });

  test(
    'cancellation is free, failures are charged once and never cached',
    () async {
      expect(
        await calls.run(request, result, authorize: () async => false),
        isEmpty,
      );
      expect((await calls.usage()).total, 0);
      await expectLater(
        calls.run(
          request,
          () async => throw const HttpException('failed'),
          authorize: allow,
        ),
        throwsA(isA<HttpException>()),
      );
      expect(await calls.cached(request), isNull);
      expect((await calls.usage()).total, 1);
      expect(await calls.run(request, result, authorize: allow), isNotEmpty);
      expect((await calls.usage()).total, 2);
    },
  );
  test(
    'screen every article and rank survivors only through the model',
    () async {
      final items = List.generate(70, (i) => event(i, 'Indirect story $i'));
      final seen = <String>[];
      final chosen = await screenHeadlines(items, (batch) async {
        if (seen.length < items.length) {
          seen.addAll(batch.map((e) => e.id));
          return [
            for (var i = 0; i < batch.length && i < 5; i++) batch.length - i,
          ];
        }
        expect(batch, hasLength(15));
        return [11, 1];
      });
      expect(seen, items.map((e) => e.id));
      expect(chosen.map((e) => e.id), ['id69', 'id31']);
      expect(await screenHeadlines(items, (batch) async => []), isEmpty);
    },
  );
  test(
    'deep reading takes the newest relevant stories across batches',
    () async {
      final items = List.generate(40, (i) => event(i, 'Story $i', hours: i));
      var batches = 0;
      final chosen = await screenHeadlines(items, (batch) async {
        batches++;
        return [
          for (final (i, e) in batch.indexed)
            if (e.id != 'id39') i + 1,
        ];
      }, newestFirst: true);
      expect(batches, 2);
      expect(chosen.map((e) => e.id), List.generate(8, (i) => 'id${38 - i}'));
    },
  );
  test(
    'screening sends public hosts and titles only and caches empty results',
    () async {
      const stocks = [ResearchStock('internal', 'NVDA', 'NVIDIA', 'private')];
      var count = 0;
      final provider = BriefProvider(
        profile.service,
        token: 'test',
        stocks: stocks,
        client: MockClient((r) async {
          count++;
          final text = jsonDecode(r.body)['messages'].last['content'] as String;
          expect(text, contains('"source":"example.org"'));
          expect(text, contains('XYZ update'));
          expect(text, contains('NVDA'));
          for (final v in [
            'private',
            'internal',
            'example.org/',
            '2026',
            'summary',
          ]) {
            expect(text, isNot(contains(v)));
          }
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': '[]'},
                },
              ],
            }),
            200,
          );
        }),
      );
      await calls.configure(CallLimit.total, 1);
      Future<List<int>> run() => calls.screen(
        profile,
        events,
        stocks,
        () => provider.screen(profile, events),
        authorize: allow,
      );
      await Future.wait([run(), run()]);
      expect(await run(), isEmpty);
      expect(count, 1);
      expect((await calls.usage()).total, 1);
      await expectLater(
        calls.screen(
          profile,
          events,
          [],
          () => provider.screen(profile, events),
          authorize: allow,
        ),
        throwsA(isA<LimitReached>()),
      );
      for (final v in ['[0]', '[3]', '[1,1]', '["1"]']) {
        expect(() => BriefProvider.selection(v, 2), throwsFormatException);
      }
    },
  );
}
