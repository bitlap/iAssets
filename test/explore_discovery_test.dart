import 'dart:io';

import 'package:assets/ai/feeds/feed_discovery.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const jsonFeed =
    '''{"version":"https://jsonfeed.org/version/1.1","title":"IR news",
"items":[{"id":"a","title":"Earnings & outlook","url":"/post",
"date_published":"2025-01-01T00:00:00Z","content_text":"not needed"}]}''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('lookup sends only exchange and ticker, never name or alias', () async {
    final service = FeedDiscovery(
      client: MockClient((request) async {
        expect(request.url.host, 'query.wikidata.org');
        expect(request.followRedirects, isFalse);
        final query = request.url.queryParameters['query']!;
        expect(query, contains('Q496672'));
        expect(query, contains('"700"'));
        expect(query, isNot(contains('private')));
        return http.Response(
          '{"results":{"bindings":[{"site":{"value":"http://example.org/"}}]}}',
          200,
        );
      }),
    );
    addTearDown(service.close);
    expect(
      await service.website(
        const ResearchStock(
          '116.00700',
          '00700',
          'private name',
          'private alias',
        ),
      ),
      Uri.parse('https://example.org/'),
    );
    expect(
      await service.website(const ResearchStock('105.bad', '"bad', '')),
      isNull,
    );
    expect(
      await service.website(const ResearchStock('unknown.abc', 'ABC', '')),
      isNull,
    );
  });
  test('scan validates formats, skips duplicates and never contacts another origin', () async {
    final sent = <String>[];
    final service = FeedDiscovery(
      client: MockClient((r) async {
        expect(r.url.origin, 'https://example.org');
        expect(r.followRedirects, isFalse);
        sent.add(r.url.path);
        return http.Response(switch (r.url.path) {
          '/' =>
            '''<html><head>
    <link rel="alternate" type="application/feed+json" href="/news">
    <link type="application/rss+xml" href="/known">
    <link type="application/rss+xml" href="https://other.example.com/external">
    <link type="application/atom+xml" href="/news#again">
    </head><body><a href="/results.rss">RSS</a><a href="/more.atom">Atom</a></body></html>''',
          '/news' => jsonFeed,
          '/results.rss' => '<rss><channel><item><title>Title</title><link>/a</link><pubDate>2025-02-01</pubDate></item></channel></rss>',
          '/more.atom' => '<feed><entry><title>Test</title><link href="/b"/><updated>2025-02-01</updated></entry></feed>',
          _ => '<rss><channel/></rss>',
        }, 200);
      }),
    );
    addTearDown(service.close);
    final results = await service.discover(Uri.parse('https://example.org/'), {
      'https://example.org/known',
    });
    expect(results.map((e) => e.address), [
      'https://example.org/more.atom',
      'https://example.org/news',
      'https://example.org/results.rss',
    ]);
    expect(results[1].purpose, 'IR news');
    expect(sent, hasLength(lessThanOrEqualTo(7)));
    expect(sent, isNot(contains('/known')));
    expect(sent.toSet().length, sent.length);
  });
  test(
    'custom feeds prefer the publisher summary, never storing JSON body as one',
    () {
      final f = FeedSource('https://example.org/news', ResearchBranch.company);
      final data = jsonFeed.replaceFirst(
        '"content_text"',
        '"summary":"<b>Quarterly update</b>","content_text"',
      );
      f.parse(data);
      expect(f.excerpts.values.single, 'Quarterly update');
      f.parse(data, catalog: true);
      expect(f.excerpts, isEmpty);
      f.parse(
        '<feed><entry><title>Results</title><link href="/a"/><updated>2025-01-01T00:00:00Z</updated><content>Full article</content><summary>Short version</summary></entry></feed>',
      );
      expect(f.excerpts.values.single, 'Short version');
    },
  );
  test(
    'JSON Feed refresh retains stable headlines and requires valid timestamps',
    () {
      final f = FeedSource('https://example.org/news', ResearchBranch.company);
      final news = f.parse(jsonFeed).single;
      expect(news.fact, 'Earnings & outlook');
      expect(news.source.toString(), 'https://example.org/post');
      expect(f.excerpts, isEmpty);
      expect(f.parse(jsonFeed).single.id, news.id);
      expect(
        () => f.parse(jsonFeed.replaceAll('date_published', 'other')),
        throwsFormatException,
      );
      expect(() => f.parse('{"items":[]}'), throwsFormatException);
    },
  );
  test(
    'discovery rejects known exclusions, credentials and private addresses',
    () {
      for (final site in [
        'https://www.apple.com/',
        'http://example.org',
        'https://127.0.0.1/',
        'https://device.local/',
        'https://example.org:8080/',
        'https://example.org/?token=secret',
      ]) {
        expect(FeedDiscovery.allowed(Uri.parse(site)), isFalse, reason: site);
      }
      for (final ip in [
        '::1',
        'fc00::1',
        '::ffff:127.0.0.1',
        '10.0.0.1',
        '192.168.1.1',
        '172.16.1.1',
        '169.254.1.1',
        '127.0.0.1',
      ]) {
        expect(FeedDiscovery.isPublic(InternetAddress(ip)), isFalse);
      }
    },
  );
}
