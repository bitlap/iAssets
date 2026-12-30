import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:assets/ai/models/research_models.dart';
import 'package:assets/ai/models/model_capabilities.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const stocks = [
    ResearchStock('a', 'AAA', 'Alpha'),
    ResearchStock('b', 'BBB', 'Beta'),
  ];
  final events = [
    for (final n in [1, 2, 3])
      (
        id: '$n',
        version: 1,
        branch: ResearchBranch.chips,
        publishedAt: DateTime(2026, 1, n),
        source: Uri.parse('https://example.com/$n'),
        fact: 'story $n',
      ),
  ];
  const impact = {
    'stock': 1,
    'symbol': 'AAA',
    'direction': 'negative',
    'severity': 1,
    'reason': 'Higher costs',
    'ids': [1, 2],
    'change': 'stronger',
  };
  List<ResearchClaim> decode(Object? rows, {DateTime? boundary}) =>
      BriefProvider.decode(
        jsonEncode({
          'items': [
            {
              'ids': [1, 2],
              'text': 'Costs rose.',
            },
          ],
          'stockImpacts': rows,
        }),
        events,
        stocks: stocks,
        boundary: boundary,
      );
  test(
    'Validate each ticker, direction, intensity and citations independently',
    () {
      for (final bad in [
        {'stock': 0},
        {'symbol': 'BBB'},
        {
          'ids': [3],
        },
        {
          'ids': [1, 1],
        },
        {'ids': []},
        {'reason': ' '},
        {'direction': 'neutral'},
        {'severity': 4},
        {'severity': '2'},
        {'severity': 1.0},
      ]) {
        final result = decode([
          {...impact, ...bad},
        ]);
        expect(result.single.text, 'Costs rose.');
        expect(result.stockImpacts, isEmpty, reason: '$bad');
      }
      expect(decode('bad').single.text, 'Costs rose.');
      final good = decode([
        impact,
        impact,
        {
          ...impact,
          'stock': 2,
          'symbol': 'BBB',
          'direction': 'positive',
          'severity': 3,
        },
      ]);
      expect(good.stockImpacts.map((i) => i.stock.code), ['BBB', 'AAA']);
      expect(good.stockImpacts.last.change, isNull);
      expect(
        decode([
          {...impact, 'direction': 'uncertain', 'severity': null, 'ids': []},
        ]).stockImpacts.single.severity,
        isNull,
      );
      expect(
        decode([
          {...impact, 'direction': 'neutral', 'severity': 0},
        ]).stockImpacts.single.severity,
        0,
      );
    },
  );
  test('Trend requires actual citations from both periods', () {
    expect(
      decode([
        impact,
      ], boundary: DateTime(2026, 1, 2)).stockImpacts.single.change,
      ImpactChange.stronger,
    );
    expect(
      decode([
        impact,
      ], boundary: DateTime(2026, 1, 3)).stockImpacts.single.change,
      isNull,
    );
  });
  test('Only stock reports request impacts, preserving screening and macro formats', () {
    expect(BriefProvider.prompt(events, 'en'), isNot(contains('stockImpacts')));
    expect(
      BriefProvider.screeningPrompt(events, stocks),
      isNot(contains('stockImpacts')),
    );
    expect(
      BriefProvider.prompt(events, 'en', stocks: stocks),
      contains('stockImpacts'),
    );
    for (final p in ModelProfile.presets) {
      expect(
        jsonEncode(p.outputOptions(screening: true, impacts: true)),
        isNot(contains('stockImpacts')),
      );
      final format = jsonEncode(
        p.outputOptions(screening: false, impacts: true, trend: true),
      );
      if (format.contains('properties')) {
        expect(format, contains('stockImpacts'));
        expect(format, contains('change'));
      }
    }
  });
  test(
    'One HTTP request returns both companies with no local identifiers',
    () async {
      const profile = ModelProfile(
        service: ModelService.deepSeek,
        model: 'deepseek-flash',
      );
      var count = 0;
      final provider = BriefProvider(
        profile.service,
        token: 'fixture-token',
        stocks: const [
          ResearchStock('private-a', 'AAA', 'A'),
          ResearchStock('private-b', 'BBB', 'B'),
        ],
        client: MockClient((r) async {
          count++;
          expect(r.body, contains('stockImpacts'));
          expect(r.body, isNot(contains('private-')));
          final payload = jsonEncode({
            'items': [
              {
                'ids': [1, 2],
                'text': 'Orders rose.',
              },
            ],
            'stockImpacts': [
              impact,
              {...impact, 'stock': 2, 'symbol': 'BBB'},
            ],
          });
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': payload},
                },
              ],
            }),
            200,
          );
        }),
      );
      final result = await PublicResearch(providers: [provider]).summarize(
        profile: profile,
        events: events,
        authorize: (_, _) async => true,
      );
      expect(result.stockImpacts, hasLength(2));
      expect(count, 1);
    },
  );
}
