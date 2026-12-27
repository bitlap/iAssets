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
    await calls.run(request, () async => combined, authorize: () async => true);
    expect((await calls.cached(request))!.single.evidenceIds, {'a', 'b'});
    for (final response in [
      '[{"text":"GDP, Third Quarter","ids":[1]}]',
      '[{"text":"Growth was 7%.","ids":[1,2]}]',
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
    expect(report, contains('find and read the original public article'));
    expect(report, contains('site:<source>'));
    expect(report, contains('quoted exact headline'));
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
  test('model instructions and response checks exclude recommendations', () {
    expect(
      BriefProvider.systemInstructions,
      contains('professional financial investment'),
    );
    expect(
      BriefProvider.systemInstructions,
      contains('Never issue buy, sell or hold'),
    );
    expect(BriefProvider.prompt(items, 'zh-CN'), contains('Synthesize'));
    for (final value in ['建议持有', '卖出', 'Buy now', 'hold rating']) {
      expect(
        BriefProvider.decode('[{"text":"$value","ids":[1]}]', items),
        isEmpty,
      );
    }
  });
}
