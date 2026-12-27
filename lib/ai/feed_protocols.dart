import 'feed_protocol.dart';
import 'json_feed_protocol.dart';
import 'xml_feed_protocol.dart';

export 'feed_protocol.dart';

class FeedProtocols {
  const FeedProtocols._(this.adapters);
  FeedProtocols(Iterable<FeedProtocol> adapters)
    : adapters = List.unmodifiable(adapters);
  static const standard = FeedProtocols._([
    XmlFeedProtocol(),
    JsonFeedProtocol(),
  ]);
  final List<FeedProtocol> adapters;

  String get label => adapters.map((a) => a.label).join(' / ');
  Iterable<String> get paths => adapters.expand((a) => a.paths);
  bool recognizes(String body) => adapters.any((a) => a.recognizes(body));

  bool matchesLink(String href, String? contentType) {
    final type = contentType?.split(';').first.trim().toLowerCase();
    final path = Uri.tryParse(href)?.path ?? '';
    return adapters.any(
      (a) => a.mediaTypes.contains(type) || a.matchesLink(path),
    );
  }

  FeedDocument decode(String body) {
    for (final adapter in adapters) {
      if (!adapter.recognizes(body)) continue;
      final document = adapter.decode(body);
      if (document != null) return document;
    }
    throw const FormatException('Unsupported feed');
  }
}
