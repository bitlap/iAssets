import 'package:xml/xml.dart';

import 'feed_protocol.dart';

/// RSS 1.0/RDF, RSS 2.0 and Atom share XML handling, including namespace
/// stripping and rejection of entity declarations before XML parsing.
class XmlFeedProtocol extends FeedProtocol {
  const XmlFeedProtocol();
  @override
  String get label => 'RSS / Atom';
  @override
  Set<String> get mediaTypes => const {
    'application/rss+xml',
    'application/atom+xml',
    'application/rdf+xml',
  };
  @override
  List<String> get paths => const ['/feed/', '/rss.xml', '/atom.xml'];
  static final _link = RegExp(
    r'(?:[./_-](?:rss|atom|feed)(?:\.xml)?/?|/rss\.aspx|\.rdf)$',
    caseSensitive: false,
  );
  @override
  bool matchesLink(String path) => _link.hasMatch(path);
  static final _signature = RegExp(
    r'^\s*(?:<!--(?:[^-]|-(?!->))*-->\s*)*<(?:\?xml\b|(?:[\w.-]+:)?(?:rss|feed|RDF)\b)',
    caseSensitive: false,
  );
  @override
  bool recognizes(String body) => _signature.hasMatch(body);

  static bool _notice(XmlElement node) => node.childElements.any(
    (e) =>
        {'rights', 'copyright', 'license'}.contains(e.name.local) ||
        e.getAttribute('rel') == 'license',
  );
  static String _value(XmlElement node, String key) =>
      node.childElements
          .where((e) => e.name.local == key)
          .firstOrNull
          ?.innerText
          .trim() ??
      '';
  static FeedEntry _entry(XmlElement node) {
    String value(String key) => _value(node, key);
    String first(List<String> names) =>
        names.map(value).firstWhere((s) => s.isNotEmpty, orElse: () => '');
    final link = node.childElements
        .where(
          (e) =>
              e.name.local == 'link' &&
              (e.getAttribute('rel') ?? 'alternate') == 'alternate',
        )
        .firstOrNull;
    return FeedEntry(
      title: value('title'),
      link: link?.getAttribute('href') ?? value('link'),
      guid: first(['guid', 'id']),
      dates: [value('pubDate'), value('published'), value('date')],
      updated: value('updated'),
      notice: _notice(node),
      readExcerpt: () =>
          first(['summary', 'description', 'encoded', 'content']),
    );
  }

  @override
  FeedDocument? decode(String body) {
    if (RegExp(r'<!DOCTYPE|<!ENTITY', caseSensitive: false).hasMatch(body)) {
      throw const FormatException('Doctype');
    }
    final root = XmlDocument.parse(body).rootElement;
    if (!{'rss', 'RDF', 'feed'}.contains(root.name.local)) return null;
    final channels = root.childElements.where((e) => e.name.local == 'channel');
    return FeedDocument(
      root.descendantElements
          .where((e) => {'entry', 'item'}.contains(e.name.local))
          .map(_entry),
      title: _value(channels.firstOrNull ?? root, 'title'),
      notice: _notice(root) || channels.any(_notice),
    );
  }
}
