import 'dart:convert';

import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_failure.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:assets/ai/models/model_capabilities.dart';
import 'package:assets/ai/models/research_models.dart';
import 'package:assets/ai/research/combined_sources.dart';
import 'package:assets/ai/research/research_journal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Json response(ModelProtocol wire, String payload, {bool truncated = false}) {
  final split = payload.length ~/ 2;
  final chunks = [payload.substring(0, split), payload.substring(split)];
  List<Json> parts([String? type]) => [
    for (final text in chunks) {'type': ?type, 'text': text},
  ];
  return switch (wire) {
    ModelProtocol.chat => {
      'choices': [
        {
          'finish_reason': truncated ? 'length' : 'stop',
          'message': {'reasoning_content': 'ignore', 'content': parts('text')},
        },
      ],
    },
    ModelProtocol.responses => {
      'status': truncated ? 'incomplete' : 'completed',
      'output': [
        {'type': 'reasoning'},
        {
          'type': 'message',
          'phase': 'commentary',
          'content': [
            {'type': 'output_text', 'text': 'Working'},
          ],
        },
        {
          'type': 'message',
          'role': 'assistant',
          'content': parts('output_text'),
        },
      ],
    },
    ModelProtocol.messages => {
      'stop_reason': truncated ? 'max_tokens' : 'end_turn',
      'content': [
        {'type': 'thinking', 'thinking': 'ignore'},
        ...parts('text'),
      ],
    },
    ModelProtocol.generate => {
      'candidates': [
        {
          'finishReason': truncated ? 'MAX_TOKENS' : 'STOP',
          'content': {
            'parts': [
              {'thought': true, 'text': 'ignore'},
              ...parts(),
            ],
          },
        },
      ],
    },
    ModelProtocol.converse => {
      'stopReason': truncated ? 'max_tokens' : 'end_turn',
      'output': {
        'message': {
          'content': [
            {'reasoningContent': {}},
            ...parts(),
          ],
        },
      },
    },
  };
}

void main() {
  final events = <PublicEvidence>[
    for (final id in ['a', 'b'])
      (
        id: id,
        version: 1,
        branch: ResearchBranch.company,
        publishedAt: DateTime.utc(2026),
        source: Uri.parse('https://example.org/$id'),
        fact: 'Quarterly update $id',
      ),
  ];
  final sources = [
    for (final (index, e) in events.indexed)
      ResearchReport(
        DateTime.utc(2026, 1, index + 1),
        'test',
        [e],
        [
          (text: 'Finding', evidenceIds: {e.id}),
        ],
        sourceId: e.id,
      ),
  ];
  final synthesis = ReportSynthesis(sources);
  test(
    'insufficient evidence is distinct from failure and survives history',
    () async {
      final batch = SourceReportBatch();
      await batch.collect(
        'DBT',
        () async => throw const InsufficientEvidence(),
        combine: true,
      );
      expect(batch.finish, throwsA(isA<InsufficientEvidence>()));
      expect(batch.omitted, isEmpty);
      final input = ResearchReport(
        DateTime.utc(2026),
        'model',
        events,
        sources.first.claims,
        sourceId: 'news',
        selection: (candidates: 9, selected: 2, originals: 1, summaries: 1),
      );
      await batch.collect('News', () async => input, combine: true);
      final combined = ResearchReport(
        DateTime.utc(2026),
        'model',
        sources.first.events,
        input.claims,
        insufficientSources: batch.insufficient,
        selection: ResearchReport.combineSelections(batch.finish()),
      );
      final restored = ResearchReport.fromJson(combined.toJson());
      expect(restored.insufficientSources, ['DBT']);
      expect(restored.selection, input.selection);
      expect(restored.selectionCounts, (originals: 1, summaries: 1, titles: 0));
      expect(restored.citations, hasLength(1));
    },
  );
  Future<ResearchReport?> empty() async =>
      throw const ResearchFailure('aiReportEmpty');
  final noBody = isA<ResearchFailure>().having(
    (e) => e.key,
    'key',
    'aiReportEmpty',
  );
  test(
    'combined report retains valid reports on both sides of an empty response',
    () async {
      final batch = SourceReportBatch();
      expect(
        await batch.collect('A', () async => sources.first, combine: true),
        isTrue,
      );
      expect(await batch.collect('DBT', empty, combine: true), isTrue);
      expect(
        await batch.collect('B', () async => sources.last, combine: true),
        isTrue,
      );
      expect(batch.finish(), sources);
      final input = ReportSynthesis(batch.finish());
      expect(input.sourceReportKeys, sources.map((s) => s.key));
      final result = ResearchReport(
        DateTime.utc(2026),
        'test',
        input.events,
        sources.first.claims,
        sourceReportKeys: input.sourceReportKeys,
        omittedSources: batch.omitted,
      );
      expect(ResearchReport.fromJson(result.toJson()).omittedSources, ['DBT']);
      expect(
        ResearchReport.fromJson(sources.first.toJson()).omittedSources,
        isEmpty,
      );
    },
  );
  test('empty batch, single reports, cancellation and other errors never become partial successes', () async {
    final batch = SourceReportBatch();
    await batch.collect('DBT', empty, combine: true);
    expect(batch.finish, throwsA(noBody));
    await expectLater(
      batch.collect('DBT', empty, combine: false),
      throwsA(noBody),
    );
    expect(
      await batch.collect('cancelled', () async => null, combine: true),
      isFalse,
    );
    for (final key in [
      'modelSharing',
      'aiReportFormat',
      'aiReportCitation',
      'callsFull',
    ]) {
      final error = ResearchFailure(key);
      await expectLater(
        batch.collect('B', () async => throw error, combine: true),
        throwsA(same(error)),
      );
    }
    expect(batch.omitted, ['DBT']);
  });
  const report = '[{"ids":[1,2],"text":"两份公告均未确认长期影响。"}]';
  for (final wire in ModelProtocol.values) {
    final custom = ModelProfile(
      service: ModelService.custom,
      model: 'test',
      endpoint: 'https://example.org',
      protocol: wire,
    );
    test(
      '$wire validates screening, source, combined and trend reports for every preset and custom endpoint',
      () async {
        for (final p in [
          custom,
          ...ModelProfile.presets.where((p) => p.wire == wire),
        ]) {
          var calls = 0;
          final client = MockClient((request) async {
            final body = jsonDecode(request.body);
            final prompt = switch (wire) {
              ModelProtocol.responses => body['input'],
              ModelProtocol.generate => body['contents'][0]['parts'][0]['text'],
              ModelProtocol.converse =>
                body['messages'][0]['content'][0]['text'],
              _ => body['messages'].last['content'],
            };
            expect(prompt, isNot(contains('JSON array')));
            expect(prompt, contains('"items"'));
            final rows = calls++ == 0 ? '[2,1]' : report;
            final payload = calls == 2 ? rows : '{"items":$rows}';
            return http.Response.bytes(
              utf8.encode(jsonEncode(response(wire, '```JSON\n$payload\n```'))),
              200,
            );
          });
          final observed = <ModelFeature>{};
          BriefProvider make({
            bool trend = false,
            ReportSynthesis? combined,
            DateTime? boundary,
          }) => BriefProvider(
            p.service,
            token: 'test',
            client: client,
            trend: trend,
            synthesis: combined,
            language: 'zh-CN',
            boundary: boundary,
            onCapabilities: (features) async => observed.addAll(features),
          );
          expect(await make().screen(p, events), [2, 1]);
          observed.clear();
          expect((await make().summarize(p, events)).single.evidenceIds, {
            'a',
            'b',
          });
          expect(observed, isEmpty);
          for (final provider in [
            make(combined: synthesis),
            make(trend: true),
            make(trend: true, boundary: DateTime.utc(2026)),
          ]) {
            final claims = await provider.summarize(p, events);
            expect(claims.single.text, '两份公告均未确认长期影响。');
            expect(claims.single.evidenceIds, {'a', 'b'});
          }
          expect(
            observed.contains(ModelFeature.structured),
            p.supports(ModelFeature.structured),
          );
          expect(calls, 5);
        }
      },
    );
    test(
      '$wire allows selective citations and rejects malformed envelopes',
      () async {
        final replies = [
          response(
            wire,
            '{"items":[{"ids":[1,3],"text":"Bad reference"},{"ids":[1],"text":"Revenue rose 12%"}]}',
          ),
          <String, dynamic>{
            'error': {'message': 'not an assistant message'},
          },
        ];
        final provider = BriefProvider(
          custom.service,
          token: 'test',
          synthesis: synthesis,
          client: MockClient(
            (_) async => http.Response(jsonEncode(replies.removeAt(0)), 200),
          ),
        );
        expect((await provider.summarize(custom, events)).single.evidenceIds, {
          'a',
        });
        await expectLater(
          provider.summarize(custom, events),
          throwsFormatException,
        );
        expect(replies, isEmpty);
      },
    );
    test('$wire explains why no paragraph survived', () async {
      for (final (output, reason) in [
        ('not json', 'aiReportFormat'),
        ('{"items":[null]}', 'aiReportFormat'),
        ('{"items":[]}', 'weakEvidence'),
        ('[]', 'aiReportEmpty'),
        ('{"items":[{"text":" ","ids":[1]}]}', 'aiReportEmpty'),
        ('{"items":[{"text":"No source","ids":[3]}]}', 'aiReportCitation'),
        ('{"items":[{"text":"Source missing"}]}', 'aiReportCitation'),
        (
          '{"items":[{"text":"https://example.org","ids":[1]}]}',
          'aiReportAnalysis',
        ),
      ]) {
        final provider = BriefProvider(
          custom.service,
          token: 'test',
          client: MockClient(
            (_) async => http.Response(jsonEncode(response(wire, output)), 200),
          ),
        );
        await expectLater(
          provider.summarize(custom, events),
          throwsA(
            reason == 'weakEvidence'
                ? isA<InsufficientEvidence>()
                : isA<ResearchFailure>().having((e) => e.key, 'reason', reason),
          ),
          reason: output,
        );
      }
    });
    test('$wire refuses a truncated result even if the text parses', () async {
      final provider = BriefProvider(
        custom.service,
        token: 'test',
        client: MockClient(
          (_) async => http.Response.bytes(
            utf8.encode(jsonEncode(response(wire, report, truncated: true))),
            200,
          ),
        ),
      );
      await expectLater(
        provider.summarize(custom, events),
        throwsA(
          isA<ResearchFailure>().having(
            (e) => e.key,
            'reason',
            'aiIncompleteResponse',
          ),
        ),
      );
    });
  }
  test(
    'accept a separate reasoning prefix but never extract citations from prose',
    () {
      expect(
        BriefProvider.selection(
          '<think>not output [3]</think>\n{"items":[2]}',
          2,
        ),
        [2],
      );
      for (final bad in [
        '[1] extra',
        '{"items":[1],"other":1}',
        '{"items":"[1]"}',
        '<think>[1]',
        '```json\n[1]',
        '[1,1]',
        '{"items":[3]}',
      ]) {
        expect(() => BriefProvider.selection(bad, 2), throwsFormatException);
      }
      for (final invalid in [
        '{"items":[{"ids":[3],"text":"Bad reference"}]}',
      ]) {
        expect(BriefProvider.decode(invalid, events), isEmpty);
      }
    },
  );
}
