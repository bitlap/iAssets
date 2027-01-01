import 'dart:convert';

import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:assets/ai/feeds/article_reader.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/feeds/market_data.dart';
import 'package:assets/ai/feeds/sec_disclosures.dart';
import 'package:assets/ai/feeds/sec_facts.dart';
import 'package:assets/ai/feeds/starter_agents.dart';
import 'package:assets/ai/feeds/statistic_labels.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'SEC accepts large submission histories only on issuer endpoints',
    () async {
      const id = '0000019617';
      final body = jsonEncode({
        'cik': id,
        'filings': {
          'recent': {'form': []},
        },
        'padding': 'x' * (4 * 1024 * 1024),
      });
      final client = MockClient((r) async => http.Response(body, 200));
      Future<SourcePage> read(String url) => FeedSource(
        url,
        ResearchBranch.company,
        client: client,
      ).fetch((topicId: '', cursor: null));
      expect((await read(MarketData.company(id))).events, isEmpty);
      await expectLater(
        read('https://example.org/feed'),
        throwsFormatException,
      );
    },
  );
  test('valid SEC responses without dollar metrics are not service failures', () async {
    const id = '0000937966';
    expect(
      await SecFacts.parse(
        '{"cik":937966,"facts":{"ifrs-full":{"Revenue":{"units":{"EUR":[]}}}}}',
        id,
      ),
      isEmpty,
    );
    await expectLater(
      SecFacts.parse('{"cik":937966}', id),
      throwsFormatException,
    );
  });
  test('official market labels localize units and retain original data', () {
    const pce = 'US core PCE price index · YoY · November 2026 · +3.4%';
    expect(
      StatisticLabels.local(pce, 'zh-Hans'),
      '美国核心 PCE 物价指数 · 同比 · 2026 年 11 月 · +3.4%',
    );
    expect(StatisticLabels.local(pce, 'en'), isNull);
    expect(
      StatisticLabels.local(
        'US commercial crude excluding SPR · thousand barrels 428,269 · weekly change 4960',
        'zh-Hant',
      ),
      contains('千桶） 428,269 · 較上週變化 4960'),
    );
    expect(
      StatisticLabels.local(
        'SCHEDULE 13G - Company (Subject) · Holder (Filed by)',
        'zh-Hant',
      ),
      contains('Holder （申報方）'),
    );
  });
  test(
    'official indicators stay attached to relevant agents after selection',
    () async {
      final agents = await agentTemplates();
      for (final entry in {
        AgentPreset.inflation: [MarketData.pce, MarketData.core],
        AgentPreset.consumer: [MarketData.census, MarketData.credit],
        AgentPreset.liquidity: [
          MarketData.tga,
          MarketData.fed,
          MarketData.repo,
          MarketData.rrp,
        ],
        AgentPreset.institutions: [
          MarketData.insider,
          MarketData.holdings,
          MarketData.active,
          MarketData.passive,
        ],
        AgentPreset.oil: [
          MarketData.wti,
          MarketData.storage,
          MarketData.crude,
          MarketData.hub,
        ],
        AgentPreset.treasuries: [MarketData.auctions],
      }.entries) {
        final plan = sectorTemplate(
          agents.singleWhere((a) => a.id == entry.key.id),
          {},
        ).plan;
        expect(plan.sources.map((f) => f.address), containsAll(entry.value));
      }
    },
  );
  test('PCE period survives revision without fetching a rolling web page', () {
    final feed = FeedSource(MarketData.pce, ResearchBranch.economic);
    String data(String change) =>
        '<table><tr class="item-fact-row"><td>February 2024</td><td>$change</td></tr></table>';
    final a = feed.parse(data('+2.0%')).single;
    final b = feed.parse(data('+2.1%')).single;
    expect(a.publishedAt, DateTime.utc(2024, 2, 29, 12));
    expect(a.id, b.id);
    expect(a.fact, isNot(b.fact));
    expect(feed.minimumCacheHours, 24);
    expect(ArticleReader.eligible(a), isFalse);
    expect(() => feed.parse(data('ND')), throwsFormatException);
  });
  test('TGA closing line and SOFR selected without mixing other series', () {
    final d = MarketData.parse(
      MarketData.tga,
      jsonEncode({
        'data': [
          for (final label in ['Opening', 'Closing'])
            {
              'record_date': '2026-09-30',
              'account_type': 'Treasury General Account (TGA) $label Balance',
              'open_today_bal': label == 'Closing' ? '800' : '750',
              'close_today_bal': 'null',
            },
        ],
      }),
    ).single;
    expect(d.headline, contains('800 million'));
    expect(MarketData.cacheHours(MarketData.tga), 6);
    expect(
      () => MarketData.parse(
        MarketData.sofr,
        '{"refRates":[{"effectiveDate":"2026-09-01","type":"EFFR","percentRate":4}]}',
      ),
      throwsFormatException,
    );
  });
  test('weekly changes require an adjacent observation and distinguish price from stock', () {
    const body =
        '<table><tr><td>2026-Dec</td><td>12/04</td><td>110</td><td>12/11</td><td>108</td><td>12/25</td><td>101</td></tr></table>';
    final r = MarketData.parse(MarketData.crude, body);
    expect(r.first.headline, isNot(contains('weekly change')));
    expect(r[1].headline, contains('weekly change -2'));
    expect(r[1].headline, contains('thousand barrels'));
  });
  test('retail sales preserves significance flag and never reads inventories as sales', () {
    expect(
      MarketData.retail(
        r'U.S. retail and food services sales for May 2026 were $722.1 billion.<br>May 2026: 0.0* % Change',
      )?.title,
      contains('0.0%* MoM'),
    );
    expect(
      MarketData.retail(r'Retail inventories for May 2026 were $800 billion.'),
      isNull,
    );
  });
  const folder = '/Archives/edgar/data/1234/000000123426000001/';
  const index =
      'https://www.sec.gov/Archives/edgar/data/1234/000000123426000001/0000001234-26-000001-index.htm';
  test('Form 4 excludes 424 and joins parties by accession', () {
    final feed =
        '<feed>${['424B2 - prospectus', '4 - Company', '4 - Reporting'].map((name) => '<entry><title>$name</title><link href="$index"/><updated>2026-11-10T10:00:00Z</updated></entry>').join()}</feed>';
    final result = MarketData.parse(MarketData.insider, feed).single;
    expect(result.headline, '4 - Company · Reporting');
    expect(MarketData.cacheHours(MarketData.insider), 1);
    expect(
      () => MarketData.parse(
        MarketData.company('0000001234'),
        '{"cik":"0000001235"}',
      ),
      throwsFormatException,
    );
  });
  test('13F table limited to one accession and excludes options', () async {
    final requests = <Uri>[];
    final out = await SecDisclosures.read(
      Uri.parse(index),
      '13F-HR - Manager',
      600,
      (uri) async {
        requests.add(uri);
        if (requests.length == 1) {
          return '<table class="tableFile">${['https://bad.example/test.xml', '$folder../test.xml', '${folder}xslForm13F_X02/info.xml', '${folder}info.xml'].map((path) => '<tr><td></td><td></td><td><a href="$path"></a></td><td>INFORMATION TABLE</td></tr>').join()}</table>';
        }
        return '<informationTable>${['Stock', 'Option'].map((n) => '<infoTable><nameOfIssuer>$n</nameOfIssuer><sshPrnamtType>SH</sshPrnamtType><sshPrnamt>99</sshPrnamt><value>120</value>${n == 'Option' ? '<putCall>Call</putCall>' : ''}</infoTable>').join()}</informationTable>';
      },
    );
    expect(requests.last.toString(), 'https://www.sec.gov${folder}info.xml');
    expect(requests.length, 2);
    expect(out, contains('Stock'));
    expect(out, isNot(contains('Option')));
  });
}
