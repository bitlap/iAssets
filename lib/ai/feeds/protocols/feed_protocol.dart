/// Untrusted publisher metadata. Validation, IDs and archive policy belong to
/// FeedSource, regardless of the format that supplied the fields.
class FeedEntry {
  const FeedEntry({
    required this.title,
    required this.link,
    this.guid = '',
    this.dates = const [],
    this.updated = '',
    this.notice = false,
    this.readExcerpt,
  });

  final String title, link, guid, updated;
  // Only read for eligible custom subscriptions, after entry validation.
  final String Function()? readExcerpt;
  final List<String> dates;
  final bool notice;
}

class FeedDocument {
  static const maxEntries = 200;
  const FeedDocument(this.entries, {this.title = '', this.notice = false});
  final Iterable<FeedEntry> entries;
  final String title;
  final bool notice;
}

/// A stateless document adapter. No network, storage or model access.
abstract class FeedProtocol {
  const FeedProtocol();
  String get label;
  Set<String> get mediaTypes;
  List<String> get paths => const [];
  bool matchesLink(String path) => false;

  /// Cheap signature shared by direct discovery and normal refresh.
  bool recognizes(String body);

  /// Return null for a different schema sharing a signature. Throw
  /// FormatException for malformed or disallowed documents of this schema.
  FeedDocument? decode(String body);
}
