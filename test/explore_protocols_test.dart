import 'dart:convert';
import 'dart:io';

import 'package:assets/ai/feeds/feed_discovery.dart';
import 'package:assets/ai/feeds/protocols/feed_protocols.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// No associated product code or bundled catalog entry.
class _Bulletin extends FeedProtocol {
  @override
  String get label => 'Bulletin';
  @override
  Set<String> get mediaTypes => const {'application/x-bulletin'};
  @override
  List<String> get paths => const ['/bulletins'];
  @override
  bool recognizes(String body) => body.startsWith('BULLETIN ');
  @override
  FeedDocument decode(String body) => FeedDocument([
    FeedEntry(
      title: body.substring(9),
      link: '/news/1',
      guid: 'event1',
      dates: const ['2025-01-01'],
      readExcerpt: () => 'test',
    ),
  ], title: 'Updates');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'discovery and saved feeds share verified addresses and client rules',
    () async {
      const old = 'https://news.lgensol.com/feed/';
      const current = '${old}atom/';
      final seen = <String>[];
      final service = FeedDiscovery(
        client: MockClient((request) async {
          seen.add(request.url.toString());
          if (request.url.host == 'blog.se.com') {
            expect(request.headers.containsKey('User-Agent'), isFalse);
          } else {
            expect(request.headers['User-Agent'], startsWith('iAssets/'));
          }
          return http.Response(
            '<feed><entry><title>News</title><id>x</id><link href="/1"/><updated>2026-01-01</updated></entry></feed>',
            200,
          );
        }),
      );
      addTearDown(service.close);
      expect(
        (await service.discover(Uri.parse(old), {})).single.address,
        current,
      );
      expect(await service.discover(Uri.parse(current), {old}), isEmpty);
      const blog = 'https://blog.se.com/feed/';
      expect(
        (await service.discover(Uri.parse(blog), {})).single.address,
        blog,
      );
      expect(seen, [current, current, blog]);
    },
  );
  test(
    'legacy feeds use the same publisher Atom without changing history',
    () async {
      for (final legacy in [
        'https://news.lgensol.com/feed/',
        'https://americanpacificmining.com/feed/',
      ]) {
        final updated = '${legacy}atom/';
        var calls = 0;
        final f = FeedSource(
          legacy,
          ResearchBranch.company,
          client: MockClient((r) async {
            calls++;
            expect(r.headers['User-Agent'], startsWith('iAssets/'));
            expect(r.url.toString(), updated);
            return http.Response(
              '<feed><entry><title>News</title><summary>Private text</summary><id>x</id><link href="/1"/><updated>2026-01-01</updated></entry></feed>',
              200,
            );
          }),
        );
        expect(
          (await f.fetch((topicId: '', cursor: null))).events.single.fact,
          'News',
        );
        expect(calls, 1);
        expect(f.id, researchId('company|$legacy'));
        expect(
          f.cacheKey,
          FeedSource(updated, ResearchBranch.company).cacheKey,
        );
        expect(f.excerpts, isEmpty);
        expect(
          ResearchPlan.canonicalFeedUrl('$legacy?lang=en'),
          '$legacy?lang=en',
        );
      }
    },
  );

  test('legacy encoding must be declared in the XML header', () async {
    Future<String> read(String xml) => researchRequest(
      http.Request(
        'GET',
        Uri.parse('https://www.eia.gov/rss/todayinenergy.xml'),
      ),
      limit: 1024,
      client: MockClient(
        (r) async => http.Response.bytes(latin1.encode(xml), 200),
      ),
    );
    const header = '<?xml version="1.0" encoding="ISO-8859-1"?>';
    expect(await read('$header<rss>München</rss>'), contains('München'));
    await expectLater(
      read('<rss>$header München</rss>'),
      throwsFormatException,
    );
  });

  test('a registered adapter supports discovery, fetch and persistent agent refresh', () async {
    final protocols = FeedProtocols([
      ...FeedProtocols.standard.adapters,
      _Bulletin(),
    ]);
    const body = 'BULLETIN Results';
    final client = MockClient(
      (r) async => switch (r.url.path) {
        '/' => http.Response(
          '<link type="Application/X-Bulletin; charset=utf-8" href="/custom">',
          200,
        ),
        '/custom' || '/bulletins' => http.Response(body, 200),
        _ => http.Response('', 404),
      },
    );
    final discovery = FeedDiscovery(protocols: protocols, client: client);
    addTearDown(discovery.close);
    final specs = await discovery.discover(
      Uri.parse('https://example.org/'),
      {},
    );
    expect(specs.map((e) => e.address), [
      'https://example.org/bulletins',
      'https://example.org/custom',
    ]);
    final spec = specs.last;
    expect(spec.purpose, 'Updates');
    expect(FeedProtocols.standard.recognizes(body), isFalse);
    final feed = FeedSource(
      spec.address,
      spec.branch,
      client: client,
      protocols: protocols,
    );
    final fetched = await feed.fetch((topicId: '', cursor: null));
    expect(
      fetched.events.single.source.toString(),
      'https://example.org/news/1',
    );
    final dir = await Directory.systemTemp.createTemp('agent-protocol-');
    addTearDown(() => dir.delete(recursive: true));
    final desk = ResearchDesk(
      directory: dir,
      protocols: protocols,
      fetcher: (source) async => source.parse(body),
    );
    final agent = ResearchAgent(
      id: 'test',
      name: 'Example',
      plan: ResearchPlan(subscriptions: [spec]),
    );
    await desk.refresh(agent, manual: true);
    final reopened = ResearchDesk(directory: dir, protocols: protocols);
    await reopened.load();
    expect(
      reopened.journal(agent.id).events.values.single,
      fetched.events.single,
    );
  });

  test('different wire formats preserve stable evidence and version', () {
    final source = FeedSource(
      'https://example.org/feed',
      ResearchBranch.company,
    );
    final formats = [
      '<rss><channel><item><guid>x</guid><title>A</title><link>/a</link><pubDate>2025-01-01</pubDate></item></channel></rss>',
      '<rdf:RDF xmlns:rdf="urn:rdf"><item><guid>x</guid><title>A</title><link>/a</link><date>2025-01-01</date></item></rdf:RDF>',
      '<atom:feed xmlns:atom="urn:atom"><atom:entry><id>x</id><title>A</title><link href="/a"/><updated>2025-01-01</updated></atom:entry></atom:feed>',
      for (final v in ['1', '1.1'])
        '{"version":"https://jsonfeed.org/version/$v","items":[{"id":"x","title":"A","url":"/a","date_published":"2025-01-01"}]}',
    ];
    expect(formats.map((s) => source.parse(s).single).toSet(), hasLength(1));
    expect(() => source.parse('{"items":[]}'), throwsFormatException);
    expect(
      () => source.parse('<rss><!ENTITY x "bad"></rss>'),
      throwsFormatException,
    );
  });

  test('all adapters share the archive limit and excerpt policy', () {
    final source = FeedSource(
      'https://example.org/feed',
      ResearchBranch.company,
      protocols: FeedProtocols([_Bulletin()]),
    );
    source.parse('BULLETIN test');
    expect(source.excerpts.values.single, 'test');
    source.parse('BULLETIN test', catalog: true);
    expect(source.excerpts, isEmpty);
    final json = FeedSource('https://example.org/feed', ResearchBranch.company);
    final items = List.generate(
      250,
      (i) =>
          '{"id":"$i","title":"Example","url":"/$i","date_published":"2025-01-01"}',
    );
    expect(
      json.parse(
        '{"version":"https://jsonfeed.org/version/1.1","items":[${items.join(',')}]}',
      ),
      hasLength(200),
    );
  });
}
