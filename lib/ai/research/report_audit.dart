part of 'research_journal.dart';

/// Describes the cited material, not the probability of a conclusion being true.
class ReportAudit {
  ReportAudit(this.report, {required this.stale});
  final ResearchReport report;
  final bool stale;

  late final hosts = report.citations
      .map((e) => e.source.host.replaceFirst(RegExp(r'^www\.'), ''))
      .toSet();
  late final levels = <String, String>{
    if (report.inputCounts != null)
      for (final (i, e) in report.events.indexed) e.id: report.coverage![i],
  };
  bool get comparable {
    final review = report.review;
    if (review == null || review.days == 0) return true;
    final boundary = review.end.subtract(Duration(days: review.days));
    return report.citations.any((e) => e.publishedAt.isBefore(boundary)) &&
        report.citations.any((e) => !e.publishedAt.isBefore(boundary));
  }

  String get label {
    final cited = report.citations;
    final originals = cited.where((e) => levels[e.id] == 'O').length;
    if (stale ||
        !comparable ||
        !cited.any((e) => levels[e.id] == 'O' || levels[e.id] == 'S')) {
      return 'weakEvidence';
    }
    if (hosts.length >= 2 && originals * 2 >= cited.length) {
      return 'broadEvidence';
    }
    return 'limitedEvidence';
  }
}

extension ResearchComparison on ResearchReport {
  ResearchReport? previousIn(Iterable<ResearchReport> reports) => reports
      .where(
        (r) =>
            r.time.isBefore(time) &&
            r.claims.isNotEmpty &&
            r.sourceId == sourceId &&
            r.review?.days == review?.days &&
            r.topic == topic &&
            r.locale == locale,
      )
      .fold<ResearchReport?>(
        null,
        (best, r) => best == null || r.time.isAfter(best.time) ? r : best,
      );

  ({int added, int revised, int removed}) changesFrom(ResearchReport previous) {
    final old = {for (final e in previous.citations) e.id: e};
    final current = {for (final e in citations) e.id: e};
    return (
      added: current.keys.where((id) => !old.containsKey(id)).length,
      revised: current.keys
          .where((id) => old.containsKey(id) && old[id] != current[id])
          .length,
      removed: old.keys.where((id) => !current.containsKey(id)).length,
    );
  }
}
