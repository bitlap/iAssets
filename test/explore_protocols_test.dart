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
