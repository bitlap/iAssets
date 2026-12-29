import 'dart:convert';

import 'feed_protocol.dart';

class JsonFeedProtocol extends FeedProtocol {
  const JsonFeedProtocol();
  @override
  String get label => 'JSON Feed';
  @override
  Set<String> get mediaTypes => const {'application/feed+json'};
  @override
  List<String> get paths => const ['/feed.json'];
  static final _link = RegExp(
    r'[./_-](?:rss|atom|feed)\.json/?$',
    caseSensitive: false,
  );
  @override
  bool matchesLink(String path) => _link.hasMatch(path);
  @override
  bool recognizes(String body) => body.trimLeft().startsWith('{');

  @override
  FeedDocument? decode(String body) {
    final data = jsonDecode(body);
    if (data is! Map ||
        !{
          'https://jsonfeed.org/version/1',
          'https://jsonfeed.org/version/1.1',
        }.contains(data['version'])) {
      return null;
    }
    final items = data['items'];
    if (items is! List) throw const FormatException('JSON Feed items');
    return FeedDocument(
      items
          .take(FeedDocument.maxEntries)
          .whereType<Map>()
          .where((e) => e['id'] is String)
          .map((row) {
            String value(String k) =>
                row[k] is String ? (row[k] as String).trim() : '';
            return FeedEntry(
              guid: value('id'),
              title: value('title'),
              link: value('url'),
              dates: [value('date_published')],
              updated: value('date_modified'),
              readExcerpt: () => value('summary'),
            );
          }),
      title: data['title'] is String ? data['title'] : '',
    );
  }
}
