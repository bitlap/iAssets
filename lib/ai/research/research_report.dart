part of 'research_journal.dart';

/// Journal entries are newest first. Reading a saved report can fall back
/// across locales, unlike model cache hits which require the requested locale.
extension ReadableReports on Iterable<ResearchReport> {
  ResearchReport? get forReading {
    final locale = L10n.currentLocale.toLanguageTag();
    ResearchReport? fallback;
    for (final report in this) {
      if (report.claims.isEmpty) continue;
      if (report.locale == locale) return report;
      fallback ??= report;
    }
    return fallback;
  }
}

Json _encode(PublicEvidence e) => {
  'id': e.id,
  'version': e.version,
  'branch': e.branch.name,
  'time': e.publishedAt.millisecondsSinceEpoch,
  'source': e.source.toString(),
  'fact': e.fact,
};
PublicEvidence _decode(Json j) => (
  id: j['id'],
  version: j['version'],
  branch: ResearchBranch.values.byName(j['branch']),
  publishedAt: DateTime.fromMillisecondsSinceEpoch(j['time']),
  source: Uri.parse(j['source']),
  fact: j['fact'],
);

/// Save facts, not localized display strings. A later language change must
/// never require a new model call just to display the period comparison.
class ReportReview {
  ReportReview(MemoryReview view)
    : days = view.days,
      end = view.boundary.add(Duration(days: view.days)),
      current = view.current,
      previous = view.previous,
      revisions = view.revisions,
      sinceReport = view.sinceReport,
      sources = Map.unmodifiable(view.sources);
  final int days, current, previous, revisions;
  final int? sinceReport;
  final DateTime end;
  final Map<String, int> sources;
  Json toJson() => {
    'days': days,
    'end': end.millisecondsSinceEpoch,
    'current': current,
    'previous': previous,
    'revisions': revisions,
    'since': sinceReport,
    'sources': sources,
  };
  ReportReview.fromJson(Json j)
    : days = j['days'],
      end = DateTime.fromMillisecondsSinceEpoch(j['end']),
      current = j['current'],
      previous = j['previous'],
      revisions = j['revisions'],
      sinceReport = j['since'],
      sources = Map<String, int>.unmodifiable(j['sources']);
}

class ReportFeedback {
  ReportFeedback({
    required int rating,
    required String comment,
    required DateTime updated,
    ModelProfile? rememberFor,
  }) : this._(
         rating,
         comment.trim(),
         updated,
         rememberFor == null ? null : _key(rememberFor),
       );

  ReportFeedback._(this.rating, this.comment, this.updated, this._profile) {
    if (rating < 0 || rating > 5 || (rating == 0 && comment.isEmpty)) {
      throw const FormatException('Invalid feedback');
    }
  }

  final int rating;
  final String comment;
  final DateTime updated;
  final String? _profile;
  static String _key(ModelProfile p) => researchId(jsonEncode(p.toJson()));
  bool get shared => _profile != null;
  bool sharedWith(ModelProfile p) =>
      p.service != ModelService.rules && _profile == _key(p);

  Json toJson() => {
    'rating': rating,
    'comment': comment,
    'updated': updated.microsecondsSinceEpoch,
    'profile': _profile,
  };
  factory ReportFeedback.fromJson(Json data) => ReportFeedback._(
    data['rating'],
    data['comment'],
    DateTime.fromMicrosecondsSinceEpoch(data['updated']),
    data['profile'],
  );
}

/// Counts for the material actually analyzed, before citation pruning.
/// Combined reports roll up their contributing sources, not every subscription.
typedef ReportSelection = ({
  int candidates,
  int selected,
  int originals,
  int summaries,
});

class ResearchReport {
  ResearchReport(
    this.time,
    this.model,
    this.events,
    this.claims, {
    List<StockImpact>? impacts,
    this.review,
    this.feedbackCount = 0,
    this.selection,
    List<String> insufficientSources = const [],
    List<String> omittedSources = const [],
    List<ResearchStock> stocks = const [],
    Iterable<String>? stockIds,
    this.originalCount,
    this.coverage,
    this.generationTime,
    this.manualTaskId,
    Map<String, int> noteVersions = const {},
    this.sourceId,
    this.requestKey,
    this.prompts,
    List<int> sourceReportKeys = const [],
    this.topic,
    this.cached = false,
    String? locale,
  }) : impacts = impacts ?? claims.stockImpacts,
       insufficientSources = List.unmodifiable(insufficientSources),
       omittedSources = List.unmodifiable(omittedSources),
       stockIds = Set.unmodifiable(
         stockIds ?? _stockScope(stocks, events, claims),
       ),
       _sourceReportKeys = List.unmodifiable(sourceReportKeys),
       noteVersions = Map.unmodifiable(noteVersions),
       locale = locale ?? L10n.currentLocale.toLanguageTag();
  final String locale;
  final Duration? generationTime;
  final String? manualTaskId;
  // Local market-qualified identifiers at generation, never model input.
  final Set<String> stockIds;
  final int feedbackCount;
  final List<String> insufficientSources;
  final List<String> omittedSources;
  final ReportSelection? selection;

  static ReportSelection? combineSelections(List<ResearchReport> reports) {
    var candidates = 0, selected = 0, originals = 0, summaries = 0;
    for (final r in reports) {
      final s = r.selection;
      if (s == null) return null;
      candidates += s.candidates;
      selected += s.selected;
      originals += s.originals;
      summaries += s.summaries;
    }
    return (
      candidates: candidates,
      selected: selected,
      originals: originals,
      summaries: summaries,
    );
  }

  final int? originalCount;

  /// One input level per event in packet order, never the article text.
  final String? coverage;
  static String? combinedCoverage(
    List<ResearchReport> reports,
    List<PublicEvidence> packet,
  ) {
    final levels = <String, String>{};
    for (final r in reports) {
      final codes = r.coverage;
      if (codes == null || codes.length != r.events.length) continue;
      for (final (i, event) in r.events.indexed) {
        levels[event.id] = codes[i];
      }
    }
    if (packet.any((e) => !levels.containsKey(e.id))) return null;
    return packet.map((e) => levels[e.id]).join();
  }

  ({int originals, int summaries, int titles})? get selectionCounts {
    final s = selection;
    if (s == null) return inputCounts;
    return (
      originals: s.originals,
      summaries: s.summaries,
      titles: s.selected - s.originals - s.summaries,
    );
  }

  ({int originals, int summaries, int titles})? get inputCounts {
    final codes = coverage;
    if (codes == null ||
        codes.length != events.length ||
        !RegExp(r'^[OST]+$').hasMatch(codes)) {
      return null;
    }
    return (
      originals: 'O'.allMatches(codes).length,
      summaries: 'S'.allMatches(codes).length,
      titles: 'T'.allMatches(codes).length,
    );
  }

  final Map<String, int> noteVersions;
  bool get isCombined => review == null && sourceId == null;
  int get noteCount => noteVersions.length;
  int get key => time.microsecondsSinceEpoch;
  bool links(ResearchNote note) =>
      note.origin == key || noteVersions.containsKey(note.id);
  Iterable<ResearchNote> linkedNotes(ResearchAgent agent) =>
      agent.notes.where(links);

  late final List<PublicEvidence> citations = _citations();

  List<PublicEvidence> _citations() {
    final used = claims.expand((c) => c.evidenceIds).toSet();
    return List.unmodifiable(events.where((event) => used.contains(event.id)));
  }

  // Remember an opt-out even before any feedback or note exists.
  bool _memoryOff = false;
  bool remembers(ResearchAgent agent) =>
      !_memoryOff &&
      (feedback?.sharedWith(agent.profile) ?? true) &&
      !agent.notes.any((n) => n.origin == key && !n.remember);

  ReportFeedback? _feedback;
  ReportFeedback? get feedback => _feedback;

  bool matchesHistory(String query, String scope) {
    final words = query.trim().toLowerCase().split(RegExp(r'\s+'));
    if (words.first.isEmpty) return true;
    final text = [
      scope,
      model,
      locale,
      time.toIso8601String().split('T').first,
      topic ?? '',
      _feedback?.comment ?? '',
      for (final claim in claims) claim.text,
      for (final item in citations) ...[item.fact, item.source.host],
    ].join(' ').toLowerCase();
    return words.every(text.contains);
  }

  List<int> _sourceReportKeys;
  List<int> get sourceReportKeys => _sourceReportKeys;
  final ReportPrompts? prompts;
  PromptKind get promptKind => review != null
      ? PromptKind.trend
      : isCombined
      ? PromptKind.combined
      : PromptKind.source;

  final String? sourceId, requestKey;
  final bool cached;
  final ReportReview? review;
  final String? topic;
  final DateTime time;
  final String model;
  final List<PublicEvidence> events;
  final List<ResearchClaim> claims;
  final List<StockImpact> impacts;
  Json get metadata => {
    if (impacts.isNotEmpty) 'impacts': [for (final i in impacts) i.toJson()],
    if (_memoryOff) 'memoryOff': true,
    'review': review?.toJson(),
    if (manualTaskId != null) 'manualTaskId': manualTaskId,
    if (generationTime case final duration?)
      'elapsedMs': duration.inMilliseconds,
    'noteVersions': noteVersions,
    'feedbackCount': feedbackCount,
    if (omittedSources.isNotEmpty) 'omittedSources': omittedSources,
    if (insufficientSources.isNotEmpty)
      'insufficientSources': insufficientSources,
    if (selection case final s?)
      'selection': [s.candidates, s.selected, s.originals, s.summaries],
    if (stockIds.isNotEmpty) 'stockIds': stockIds.toList(),
    if (coverage != null) 'coverage': coverage,
    if (originalCount != null) 'originalCount': originalCount,
    'sourceId': sourceId,
    'requestKey': requestKey,
    'locale': locale,
    'cached': cached,
    'model': model,
  };

  Json toJson() => {
    ...metadata,
    'time': key,
    'topic': topic,
    'feedback': _feedback?.toJson(),
    if (sourceReportKeys.isNotEmpty) 'sourceReportKeys': sourceReportKeys,
    if (prompts case final saved?)
      'prompts': {'role': saved.role, 'task': saved.task},
    'events': events.map(_encode).toList(),
    'claims': [
      for (final c in claims) {'text': c.text, 'ids': c.evidenceIds.toList()},
    ],
  };
  factory ResearchReport.fromJson(Json j) =>
      ResearchReport(
          DateTime.fromMicrosecondsSinceEpoch(j['time']),
          j['model'],
          (j['events'] as List).cast<Json>().map(_decode).toList(),
          [
            for (final c in j['claims'])
              (
                text: c['text'] as String,
                evidenceIds: (c['ids'] as List).cast<String>().toSet(),
              ),
          ],
          impacts: StockImpact.parse(
            j['impacts'],
            cited: {
              for (final c in j['claims']) ...(c['ids'] as List).cast<String>(),
            },
          ),
          review: j['review'] is Json
              ? ReportReview.fromJson(j['review'])
              : null,
          locale: j['locale'],
          prompts: switch (j['prompts']) {
            {'role': String role, 'task': String task} => (
              role: role,
              task: task,
            ),
            _ => null,
          },
          noteVersions:
              (j['noteVersions'] as Map?)?.cast<String, int>() ?? const {},
          feedbackCount: j['feedbackCount'] ?? 0,
          selection: switch (j['selection']) {
            [int c, int n, int o, int s]
                when c >= n && n >= o + s && o >= 0 && s >= 0 =>
              (candidates: c, selected: n, originals: o, summaries: s),
            _ => null,
          },
          insufficientSources:
              (j['insufficientSources'] as List?)?.cast<String>() ?? const [],
          omittedSources:
              (j['omittedSources'] as List?)?.cast<String>() ?? const [],
          stockIds: (j['stockIds'] as List?)?.cast<String>() ?? const [],
          originalCount: j['originalCount'],
          coverage: j['coverage'],
          manualTaskId: j['manualTaskId'] as String?,
          generationTime: j['elapsedMs'] == null
              ? null
              : Duration(milliseconds: j['elapsedMs']),
          sourceId: j['sourceId'],
          sourceReportKeys:
              (j['sourceReportKeys'] as List?)?.cast<int>() ?? const [],
          requestKey: j['requestKey'],
          cached: j['cached'] == true,
          topic: j['topic'],
        )
        .._memoryOff = j['memoryOff'] == true
        .._feedback = j['feedback'] is Json
            ? ReportFeedback.fromJson(j['feedback'])
            : null;
}
