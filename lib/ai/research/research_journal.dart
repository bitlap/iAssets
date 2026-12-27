import 'dart:convert';

import '../../l10n/l10n.dart';
import '../core/research_limits.dart';
import '../feeds/feed_source.dart';
import '../core/research_runtime.dart';
import '../core/research_agent.dart';

part 'research_report.dart';
part 'memory_review.dart';

class Journal {
  Journal();

  void clearMemory() {
    for (final report in reports) {
      final f = report.feedback;
      if (f != null && f._profile != null) {
        report._feedback = ReportFeedback._(
          f.rating,
          f.comment,
          f.updated,
          null,
        );
      }
    }
    events.clear();
    origins.clear();
    excerpts.clear();
    attempts.clear();
    checked.clear();
    manualAt.clear();
    changes.clear();
    lastAlert = 0;
  }

  List<ResearchReport> reportsFor(ResearchNote note) => [
    for (final report in reports)
      if (report.links(note)) report,
  ];

  /// Count once per list build, across all revisions of each story.
  Map<String, int> citationCounts() {
    final counts = <String, int>{};
    for (final report in reports) {
      for (final id in report.citations.map((e) => e.id).toSet()) {
        counts[id] = (counts[id] ?? 0) + 1;
      }
    }
    return counts;
  }

  /// A candidate in the report packet is not necessarily a cited source.
  Iterable<({ResearchReport report, PublicEvidence event, String finding})>
  citationsFor(String eventId) sync* {
    for (final report in reports) {
      final claim = report.claims
          .where((claim) => claim.evidenceIds.contains(eventId))
          .firstOrNull;
      if (claim == null) continue;
      final event = report.events.where((e) => e.id == eventId).firstOrNull;
      if (event != null) {
        yield (report: report, event: event, finding: claim.text);
      }
    }
  }

  void updateFeedback(ResearchReport report, ReportFeedback? feedback) {
    if (!reports.contains(report)) throw StateError('Report not found');
    report._feedback = feedback;
  }

  final events = <String, PublicEvidence>{};
  final manualAt = <String, int>{};
  final checked = <String, int>{};
  final attempts = <String, int>{};
  final reports = <ResearchReport>[];

  void removeReport(ResearchReport removed) {
    reports.remove(removed);
    for (final report in reports) {
      if (report.sourceReportKeys.contains(removed.key)) {
        report._sourceReportKeys = List.unmodifiable(
          report.sourceReportKeys.where((key) => key != removed.key),
        );
      }
    }
  }

  // Export only explicitly selected fields. Never send a complete report snapshot.
  List<Json> feedbackFor(ModelProfile profile) {
    final selected =
        reports
            .where(
              (r) =>
                  r.claims.isNotEmpty &&
                  r.feedback?.sharedWith(profile) == true,
            )
            .toList()
          ..sort((a, b) => b.feedback!.updated.compareTo(a.feedback!.updated));
    return [
      for (final r in selected.take(ResearchLimits.feedbackEntries))
        {
          'priorFinding': r.claims.first.text,
          if (r.feedback!.rating > 0) 'stars': r.feedback!.rating,
          if (r.feedback!.comment.isNotEmpty) 'comment': r.feedback!.comment,
        },
    ];
  }

  final excerpts = <String, String>{};
  final origins = <String, String>{};
  final changes = <String>{};
  int lastAlert = 0;
  List<PublicEvidence> visible(
    ResearchAgent agent, {
    String? origin,
    bool bySource = false,
  }) {
    final allowed = agent.plan.sources
        .map((e) => FeedSource(e.address, e.branch).id)
        .toSet();
    final ordered =
        events.values
            .where(
              (e) =>
                  (origins[e.id] == null
                      ? agent.plan.sources.any((s) => s.branch == e.branch)
                      : allowed.contains(origins[e.id])) &&
                  (origin == null || origin == origins[e.id]),
            )
            .toList()
          ..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
    final seen = <(String?, Uri, String)>{};
    return ordered
        .where(
          (e) => seen.add((bySource ? origins[e.id] : null, e.source, e.fact)),
        )
        .toList();
  }

  Json toJson() => {
    'events': events.values.map(_encode).toList(),
    'excerpts': excerpts,
    'origins': origins,
    'checked': checked,
    'manualAt': manualAt,
    'attempts': attempts,
    'changes': changes.toList(),
    'reports': reports.map((e) => e.toJson()).toList(),
    'lastAlert': lastAlert,
  };
  factory Journal.fromJson(Json j) {
    final journal = Journal();
    for (final e in (j['events'] as List).cast<Json>().map(_decode)) {
      journal.events[e.id] = e;
    }
    return journal
      ..excerpts.addAll((j['excerpts'] as Json?)?.cast<String, String>() ?? {})
      ..origins.addAll((j['origins'] as Json?)?.cast<String, String>() ?? {})
      ..manualAt.addAll((j['manualAt'] as Json?)?.cast<String, int>() ?? {})
      ..checked.addAll((j['checked'] as Json).cast<String, int>())
      ..attempts.addAll((j['attempts'] as Json).cast<String, int>())
      ..reports.addAll(
        (j['reports'] as List).cast<Json>().map(ResearchReport.fromJson),
      )
      ..changes.addAll((j['changes'] as List).cast<String>())
      ..lastAlert = j['lastAlert'];
  }

  /// First import is silent. Equal timestamps with a corrected title still
  /// invalidate old reports, but replaying an identical item is a no-op.
  bool merge(
    ResearchAgent a,
    FeedSource feed,
    List<PublicEvidence> batch,
    DateTime now, {
    Map<String, String> bodies = const {},
  }) {
    final first = !checked.containsKey(feed.id);
    var notify = false;
    for (final e in const ResearchRuntime().select(batch)) {
      origins[e.id] = feed.id;
      final old = events[e.id];
      if (old == null || old.version <= e.version) {
        excerpts[e.id] = bodies[e.id] ?? '';
      }
      if (old != null &&
          (old.version > e.version ||
              (old.version == e.version && old.fact == e.fact))) {
        continue;
      }
      if (old != null && old.fact != e.fact) changes.add(e.id);
      if (!first &&
          (old == null || old.fact != e.fact) &&
          (old != null ||
              now.difference(e.publishedAt) < const Duration(days: 1))) {
        notify = true;
      }
      events[e.id] = e;
    }
    checked[feed.id] = now.millisecondsSinceEpoch;
    if (events.length > ResearchLimits.recentEvents) {
      final sorted = events.values.toList()
        ..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
      for (final e in sorted.skip(ResearchLimits.recentEvents)) {
        excerpts.remove(e.id);
        events.remove(e.id);
        origins.remove(e.id);
      }
    }
    changes.removeWhere((id) => !events.containsKey(id));
    return notify;
  }
}
