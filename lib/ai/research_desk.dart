import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:workmanager/workmanager.dart';
import 'package:sqlite3/sqlite3.dart' show Row;

import 'research_database.dart';

import '../l10n/l10n.dart';
import 'feed_source.dart';
import 'feed_protocols.dart';
import 'research_agent.dart';
import 'research_failure.dart';
import 'research_runtime.dart';
import 'research_store.dart';

part 'research_memory.dart';

const exploreRefreshTask = 'explore-refresh';
bool get _mobile => Platform.isAndroid || Platform.isIOS;
const exploreChannel = MethodChannel('org.bitlap.assets/explore');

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

class ResearchReport {
  ResearchReport(
    this.time,
    this.model,
    this.events,
    this.claims, {
    this.review,
    this.feedbackCount = 0,
    this.noteCount = 0,
    this.sourceId,
    this.requestKey,
    this.topic,
    this.cached = false,
    String? locale,
  }) : locale = locale ?? L10n.currentLocale.toLanguageTag();
  final String locale;
  final int noteCount, feedbackCount;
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
      for (final item in events) ...[item.fact, item.source.host],
    ].join(' ').toLowerCase();
    return words.every(text.contains);
  }

  final String? sourceId, requestKey;
  final bool cached;
  final ReportReview? review;
  final String? topic;
  final DateTime time;
  final String model;
  final List<PublicEvidence> events;
  final List<ResearchClaim> claims;
  Json toJson() => {
    'time': time.microsecondsSinceEpoch,
    'review': review?.toJson(),
    'noteCount': noteCount,
    'feedbackCount': feedbackCount,
    'feedback': _feedback?.toJson(),
    'sourceId': sourceId,
    'requestKey': requestKey,
    'locale': locale,
    'cached': cached,
    'topic': topic,
    'model': model,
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
          review: j['review'] is Json
              ? ReportReview.fromJson(j['review'])
              : null,
          locale: j['locale'],
          noteCount: j['noteCount'] ?? 0,
          feedbackCount: j['feedbackCount'] ?? 0,
          sourceId: j['sourceId'],
          requestKey: j['requestKey'],
          cached: j['cached'] == true,
          topic: j['topic'],
        )
        .._feedback = j['feedback'] is Json
            ? ReportFeedback.fromJson(j['feedback'])
            : null;
}

class Journal {
  Journal();
  final events = <String, PublicEvidence>{};
  final checked = <String, int>{};
  final attempts = <String, int>{};
  final reports = <ResearchReport>[];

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
      for (final r in selected.take(3))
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
    if (events.length > 250) {
      final sorted = events.values.toList()
        ..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
      for (final e in sorted.skip(250)) {
        excerpts.remove(e.id);
        events.remove(e.id);
        origins.remove(e.id);
      }
    }
    changes.removeWhere((id) => !events.containsKey(id));
    return notify;
  }
}

class _SubscriptionChanged implements Exception {
  const _SubscriptionChanged();
}

/// Android workers have a separate engine. iOS reuses the foreground engine.
/// Caches are independent of private agent configuration. A generation check
/// rejects late network responses after editing, deletion or expiration.
class ResearchDesk extends ChangeNotifier {
  ResearchDesk({
    this.directory,
    this.transient = false,
    this.fetcher,
    this.protocols = FeedProtocols.standard,
  });
  final FeedProtocols protocols;
  static final shared = ResearchDesk();
  final Directory? directory;
  final bool transient;
  final Future<List<PublicEvidence>> Function(FeedSource)? fetcher;
  final _journals = <String, Journal>{};
  final _busy = <String>{};
  final alertFailures = <String>{};
  final failed = <String>{};
  final _failures = <String, Map<String, ResearchFailure>>{};
  Map<String, ResearchFailure> failures(String agent) =>
      Map.unmodifiable(_failures[agent] ?? const <String, ResearchFailure>{});
  void _resetErrors(String id) {
    alertFailures.remove(id);
    _failures.remove(id);
    failed.remove(id);
  }

  final _generation = <String, int>{};
  final _requests =
      <
        String,
        Future<({List<PublicEvidence> events, Map<String, String> bodies})>
      >{};
  Future<void>? _ready;
  int _epoch = 0;
  int _revision = 0;
  late final archive = ResearchArchive(ResearchDatabase(directory));
  Future<void> clearMemory(String id) async {
    _generation[id] = (_generation[id] ?? 0) + 1;
    if (!transient) await archive.clear(id);
    final j = journal(id);
    for (final report in j.reports) {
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
    _resetErrors(id);
    j.events.clear();
    j.origins.clear();
    j.excerpts.clear();
    j.attempts.clear();
    j.checked.clear();
    j.changes.clear();
    j.lastAlert = 0;
    notifyListeners();
  }

  bool busy(String id) => _busy.contains(id);
  Journal journal(String id) => _journals.putIfAbsent(id, Journal.new);
  Future<void> load() => _ready ??= _load().catchError((Object e) {
    _ready = null;
    throw e;
  });
  Future<void> _load() async {
    if (transient) return;
    _journals.addAll(await archive.load());
  }

  Future<void> setFeedback(
    String id,
    ResearchReport report,
    ReportFeedback? feedback,
  ) async {
    if (!journal(id).reports.contains(report)) {
      throw StateError('Report not found');
    }
    if (!transient) await archive.setFeedback(id, report, feedback);
    report._feedback = feedback;
    notifyListeners();
  }

  Future<void> report(
    String id,
    ResearchReport report, {
    bool remove = false,
  }) async {
    if (!transient) await archive.report(id, report, remove);
    final history = journal(id).reports;
    if (remove) {
      history.remove(report);
    } else {
      history.insert(0, report);
    }
    notifyListeners();
  }

  Future<void> edited(ResearchAgent before, ResearchAgent? after) async {
    _revision++;
    final id = before.id;
    _generation[id] = (_generation[id] ?? 0) + 1;
    _resetErrors(id);
    if (after == null) {
      _journals.remove(id);
    } else {
      final j = journal(id);
      final active = {
        for (final f in after.plan.sources) FeedSource(f.address, f.branch).id,
      };
      for (final f in before.plan.sources) {
        final key = FeedSource(f.address, f.branch).id;
        if (active.contains(key)) continue;
        j.events.removeWhere(
          (id, e) => e.branch == f.branch && (j.origins[id] ?? key) == key,
        );
        j.checked.remove(key);
        j.attempts.remove(key);
      }
      j.excerpts.removeWhere((id, _) => !j.events.containsKey(id));
      j.origins.removeWhere((id, _) => !j.events.containsKey(id));
      j.changes.removeWhere((id) => !j.events.containsKey(id));
    }
    if (!transient) {
      await archive.edited(id, after == null, {
        if (after != null)
          for (final f in after.plan.sources)
            FeedSource(f.address, f.branch).id,
      });
    }
    notifyListeners();
  }

  Future<({List<PublicEvidence> events, Map<String, String> bodies})> _fetch(
    FeedSource feed,
    bool Function() stillLinked,
    DateTime? deadline,
  ) async {
    if (fetcher != null) {
      return (events: await fetcher!(feed), bodies: <String, String>{});
    }
    final result = await feed.fetch(
      (topicId: '', cursor: null),
      stillLinked: stillLinked,
      deadline: deadline,
    );
    return (events: result.events, bodies: feed.excerpts);
  }

  Future<void> refresh(
    ResearchAgent a, {
    bool manual = false,
    String? sourceId,
    DateTime? deadline,
  }) async {
    if (transient ||
        a.plan.paused ||
        (!manual && a.plan.hours == 0) ||
        !_busy.add(a.id)) {
      return;
    }
    final generation = _generation[a.id], epoch = _epoch;
    bool valid() => generation == _generation[a.id] && epoch == _epoch;
    notifyListeners();
    try {
      await load();
      if (!valid()) return;
      final j = journal(a.id);
      final issues = _failures.putIfAbsent(a.id, () => {});
      final feeds = [
        for (final e in a.plan.sources)
          FeedSource(e.address, e.branch, protocols: protocols),
      ];
      feeds.sort((x, y) {
        if (manual && x.isSearch != y.isSearch) return x.isSearch ? 1 : -1;
        return (j.attempts[x.id] ?? 0).compareTo(j.attempts[y.id] ?? 0);
      });
      final updates = Stopwatch()..start();
      for (final feed in feeds) {
        if (sourceId != null && sourceId != feed.id) continue;
        if (!valid() ||
            (deadline != null && DateTime.now().isAfter(deadline))) {
          break;
        }
        final now = DateTime.now().millisecondsSinceEpoch;
        if (!manual &&
            (now - (j.checked[feed.id] ?? 0) <
                    Duration(hours: a.plan.hours).inMilliseconds ||
                now - (j.attempts[feed.id] ?? 0) < 600000)) {
          continue;
        }
        j.attempts[feed.id] = now;
        try {
          final items = await _requests.putIfAbsent(
            feed.id,
            () => _fetch(feed, valid, deadline).whenComplete(() {
              _requests.remove(feed.id);
            }),
          );
          if (!valid()) return;
          final committed = await archive.ingest(
            a,
            feed.id,
            items.events,
            items.bodies,
            now,
            j.lastAlert,
            scheduledFeed: Platform.isAndroid && !manual ? feed : null,
          );
          if (!valid()) return;
          j.merge(
            a,
            feed,
            committed.accepted,
            DateTime.fromMillisecondsSinceEpoch(now),
            bodies: items.bodies,
          );
          final alert = committed.alert;
          issues.remove(feed.id);
          if (alert) j.lastAlert = now;
          if (updates.elapsedMilliseconds >= 200) {
            notifyListeners();
            updates.reset();
          }
          if (alert && valid() && _mobile) {
            try {
              await exploreChannel.invokeMethod('alert', {
                'id': a.id,
                'body': L10n.t('exploreUpdate'),
              });
              if (valid()) alertFailures.remove(a.id);
            } catch (_) {
              if (valid()) alertFailures.add(a.id);
            }
          }
        } on _SubscriptionChanged {
          return;
        } catch (error) {
          if (!valid()) return;
          issues[feed.id] = ResearchFailure.from(error);
        }
      }
      if (valid()) {
        if (issues.isNotEmpty) {
          failed.add(a.id);
        } else {
          failed.remove(a.id);
        }
      }
    } finally {
      _busy.remove(a.id);
      notifyListeners();
    }
  }

  int? scheduleError;
  Future<void> schedule(List<ResearchAgent> agents) async {
    if (!_mobile || transient) return;
    final active = agents.where((a) => !a.plan.paused);
    final intervals =
        active
            .where((a) => a.plan.hours > 0 && a.plan.sources.isNotEmpty)
            .map((a) => a.plan.hours)
            .toList()
          ..sort();
    final hours = intervals.firstOrNull ?? 0;
    if (Platform.isAndroid) {
      if (hours == 0) {
        await Workmanager().cancelByUniqueName(exploreRefreshTask);
      } else {
        final interval = Duration(hours: hours);
        await Workmanager().registerPeriodicTask(
          exploreRefreshTask,
          exploreRefreshTask,
          frequency: interval,
          initialDelay: interval,
          constraints: Constraints(networkType: NetworkType.connected),
          existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
        );
      }
    }
    final code = await exploreChannel.invokeMethod<int>('schedule', {
      'hours': hours,
      'daily': active
          .map((a) => a.plan.dailyMinute)
          .whereType<int>()
          .toSet()
          .toList(),
      'body': L10n.t('exploreDaily'),
    });
    scheduleError = code == 0 ? null : code;
    notifyListeners();
  }

  Future<bool> catchUp({
    bool background = false,
    bool reschedule = true,
  }) async {
    if (!_mobile || transient) return false;
    final epoch = _epoch, revision = _revision;
    try {
      final agents = await const SqliteResearchStore().load();
      if (agents.isEmpty) {
        if (Platform.isAndroid &&
            !background &&
            reschedule &&
            await const SqliteResearchStore().initialized()) {
          await schedule(agents);
        }
        return true;
      }
      final alreadyLoaded = _ready != null;
      await load();
      if (epoch != _epoch || revision != _revision) return false;
      if (Platform.isAndroid && alreadyLoaded && !background && reschedule) {
        // A WorkManager engine can commit while the foreground isolate sleeps.
        final fresh = await archive.load(includeReports: false);
        if (epoch != _epoch || revision != _revision) return false;
        for (final entry in fresh.entries) {
          final id = entry.key, newer = entry.value;
          final current = journal(id);
          if (busy(id) ||
              !newer.checked.entries.any(
                (e) => e.value > (current.checked[e.key] ?? 0),
              )) {
            continue;
          }
          if (current.checked.entries.any(
            (e) => e.value > (newer.checked[e.key] ?? 0),
          )) {
            continue;
          }
          newer.reports.addAll(current.reports);
          _journals[id] = newer;
          for (final e in newer.checked.entries) {
            if (e.value > (current.checked[e.key] ?? 0)) {
              _failures[id]?.remove(e.key);
            }
          }
          if (_failures[id]?.isNotEmpty != true) failed.remove(id);
        }
      }
      if (!background && reschedule) {
        try {
          await schedule(agents);
        } on PlatformException {
          scheduleError = -1;
          notifyListeners();
        }
      }
      final deadline = background
          ? DateTime.now().add(const Duration(seconds: 10))
          : null;
      final active = agents
          .where((a) => a.plan.hours > 0 && !a.plan.paused)
          .toList();
      int last(ResearchAgent a) =>
          journal(a.id).attempts.values.fold(0, (a, b) => a > b ? a : b);
      active.sort((a, b) => last(a).compareTo(last(b)));
      for (final a in active) {
        if (epoch != _epoch ||
            revision != _revision ||
            (deadline != null && DateTime.now().isAfter(deadline))) {
          break;
        }
        await refresh(a, deadline: deadline);
      }
      return epoch == _epoch && !active.any((a) => failed.contains(a.id));
    } catch (_) {
      return false;
    }
  }

  Future<void> install() async {
    if (!Platform.isIOS) return;
    exploreChannel.setMethodCallHandler((call) async {
      if (call.method == 'expired') {
        _epoch++;
        return null;
      }
      if (call.method == 'refresh') return catchUp(background: true);
      throw MissingPluginException();
    });
    try {
      try {
        await exploreChannel.invokeMethod('protect');
      } finally {
        await exploreChannel.invokeMethod('ready');
      }
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }
}
