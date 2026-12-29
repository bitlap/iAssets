import 'dart:convert';
import 'dart:io';

import 'package:assets/ai/models/model_calls.dart';
import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/storage/research_database.dart';
import 'package:assets/ai/models/research_models.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  PublicEvidence item(String id, String title) => (
    id: id,
    version: 1,
    branch: ResearchBranch.macro,
    publishedAt: DateTime(2026),
    source: Uri.parse('https://www.bea.gov/$id'),
    fact: title,
  );
  final items = [
    item('a', 'GDP, Third Quarter'),
    item('b', 'Personal Income and Outlays, November 2026'),
  ];
  test('only explicitly linked names and symbols enter company context and the cache key', () {
    const stocks = [
      ResearchStock('internal-id', 'EXMP', 'Example Company', 'private-alias'),
    ];
    final prompt = BriefProvider.prompt(items, 'en', stocks: stocks);
    expect(prompt, contains('"name":"Example Company","code":"EXMP"'));
    expect(prompt, isNot(contains('internal-id')));
    expect(prompt, isNot(contains('private-alias')));
    expect(prompt, isNot(contains('isHeld')));
    expect(BriefProvider.prompt(items, 'en'), isNot(contains('EXMP')));
    const profile = ModelProfile(service: ModelService.openAI, model: 'test');
    expect(
      ModelRequest(profile, items, 'en', null, stocks: stocks).fingerprint,
      isNot(ModelRequest(profile, items, 'en', null).fingerprint),
    );
  });

  test('multiple citations survive the model cache and stale or unsupported claims are rejected', () async {
    final dir = await Directory.systemTemp.createTemp('analysis-');
    addTearDown(() => dir.delete(recursive: true));
    final calls = ModelCalls(ResearchDatabase(dir), 'test');
    const profile = ModelProfile(service: ModelService.openAI, model: 'test');
    final request = ModelRequest(profile, items, 'en', null);
    final combined = BriefProvider.decode(
      '[{"text":"The reporting periods differ.","ids":[1,2]}]',
      items,
    );
    final fresh = await calls.run(
      request,
      () async => [
        (text: 'Invalid source', evidenceIds: {'a', 'absent'}),
        ...combined,
      ],
      authorize: () async => true,
    );
    expect(fresh.single.evidenceIds, {'a', 'b'});
    expect((await calls.cached(request))!.single.evidenceIds, {'a', 'b'});
    for (final response in [
      '[{"text":"GDP, Third Quarter","ids":[1]}]',
      '[{"text":"Change","ids":[1,3]}]',
      '[{"text":"Change","ids":[1,1]}]',
      '[{"text":"Change","ids":[]}]',
    ]) {
      expect(BriefProvider.decode(response, items), isEmpty);
    }
  });
  test('original article lookup is scoped to selected source reports', () {
    final screening = BriefProvider.screeningPrompt(items, const []);
    expect(screening, contains('Do not browse'));
    final report = BriefProvider.prompt(items, 'zh-CN');
    expect(report, contains('Do not browse'));
    expect(report, isNot(contains('site:<source>')));
    expect(report, contains('headline-only'));
    expect(report, contains('Simplified Chinese'));
    expect(report, contains('"source":"www.bea.gov"'));
    expect(report, isNot(contains('https://')));
    final historical = BriefProvider.prompt(
      items,
      'en',
      boundary: DateTime.utc(2026),
    );
    expect(historical, contains('Do not browse'));
    expect(historical, isNot(contains('site:<source>')));
  });
  test('system instructions constrain advice without blocking descriptive language', () {
    expect(
      BriefProvider.systemInstructions,
      contains('professional financial investment'),
    );
    expect(
      BriefProvider.systemInstructions,
      contains('Never issue buy, sell or hold'),
    );
    expect(BriefProvider.prompt(items, 'zh-CN'), contains('Synthesize'));
    for (final value in [
      '公司卖出资产，交易金额为 1.2 亿。',
      'The buy-back plan covers 12% of shares.',
      'The hold rating is unchanged.',
    ]) {
      expect(
        BriefProvider.decode(
          '[{"text":"$value","ids":[1]}]',
          items,
        ).single.text,
        value,
      );
    }
  });

  test(
    'keep long valid paragraphs in order and never salvage partial citations',
    () {
      final rows = [
        null,
        {
          'ids': [1, 4],
          'text': 'bad citation',
        },
        {
          'ids': [1],
          'text': ' ',
        },
        {
          'ids': [2],
          'text': 'GDP, Third Quarter',
        },
        for (var i = 0; i < 7; i++)
          {
            'ids': [1],
            'text': 'Finding $i ${"x" * 690}',
          },
        {
          'ids': [1],
          'text': 'Conclusion',
        },
        {
          'ids': [1],
          'text': 'Conclusion',
        },
      ];
      final claims = BriefProvider.decode(jsonEncode({'items': rows}), items);
      expect(claims, hasLength(8));
      expect(claims.first.text, startsWith('Finding 0'));
      expect(claims.last.text, 'Conclusion');
      expect(claims.every((c) => c.evidenceIds.single == 'a'), isTrue);
    },
  );
}
