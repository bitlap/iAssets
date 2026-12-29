part of 'research_journal.dart';

/// Only source material is indexed. Private notes, watch terms, model output
/// and portfolio access never become evidence for a model.
typedef MemoryEntry = ({
  PublicEvidence event,
  String body,
  int sequence,
  bool corrected,
});
typedef TrackedTopic = ({String term, int unread, int cursor});

enum ReportLinkFilter {
  all,
  linked,
  unlinked;

  int count(int total, int linkedCount) => switch (this) {
    all => total,
    linked => linkedCount,
    unlinked => total - linkedCount,
  };

  bool matches(bool cited) => this == all || (this == linked) == cited;
}

class MemoryReview {
  const MemoryReview({
    required this.entries,
    required this.bins,
    required this.sources,
    required this.sinceReport,
    required this.current,
    required this.linked,
    required this.previous,
    required this.revisions,
    required this.cursor,
    required this.tracking,
    required this.packet,
    required this.days,
    required this.boundary,
  });
  final List<MemoryEntry> entries;
  final List<int> bins;
  final Map<String, int> sources;
  final int? sinceReport;
  final List<TrackedTopic> tracking;
  final List<PublicEvidence> packet;
  final int current, linked, previous, revisions, cursor, days;
  final DateTime boundary;
}
