import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding, AppLifecycleState;
import 'package:intl/intl.dart';
import 'package:sqlite3/sqlite3.dart' show Database, Row;
import 'package:workmanager/workmanager.dart';

import '../../l10n/l10n.dart';
import '../../services/pro_service.dart';
import '../core/research_agent.dart';
import '../core/research_failure.dart';
import '../core/research_limits.dart';
import '../core/research_plan.dart';
import '../core/research_runtime.dart';
import '../feeds/economic_calendar.dart';
import '../feeds/economic_reminders.dart';
import '../feeds/feed_source.dart';
import '../feeds/official_data.dart';
import '../feeds/market_data.dart';
import '../feeds/feed_throttle.dart';
import '../feeds/protocols/feed_protocols.dart';
import '../models/model_calls.dart';
import '../models/model_capabilities.dart';
import '../models/research_models.dart';
import '../models/web_research.dart';
import '../platform/manual_report_session.dart';
import '../platform/research_channel.dart';
import '../storage/automation_ledger.dart';
import '../storage/report_store.dart';
import '../storage/article_cache.dart';
import '../storage/article_files.dart';
import '../storage/headline_translations.dart';
import '../storage/research_credential.dart';
import '../storage/research_database.dart';
import '../storage/research_store.dart';
import 'combined_sources.dart';
import 'research_journal.dart';

export '../platform/research_channel.dart';
export 'research_journal.dart';

part 'research_memory.dart';
part 'research_alerts.dart';
part 'report_generation.dart';
part 'report_cache.dart';
part 'manual_report.dart';
part 'report_automation.dart';

const exploreRefreshTask = 'explore-refresh';
bool get _mobile => Platform.isAndroid || Platform.isIOS;

class _SubscriptionChanged implements Exception {
  const _SubscriptionChanged();
}

typedef FeedBatch = ({
  List<PublicEvidence> events,
  Map<String, String> bodies,
  Map<String, String> guids,
  int fetched,
});

typedef ReportDraft = ({
  bool remember,
  int rating,
  String comment,
  String? note,
});

typedef FeedRefreshProgress = ({int completed, int total, int added});

/// Android workers have a separate engine. iOS reuses the foreground engine.
/// Caches are independent of private agent configuration. A generation check
/// rejects late network responses after editing, deletion or expiration.
class ResearchDesk extends ChangeNotifier {
  ResearchDesk({
    this.directory,
    this.transient = false,
    this.fetcher,
    this.alertSender,
    this.protocols = FeedProtocols.standard,
  });
  final Future<void> Function(String category, String body)? alertSender;
  final FeedProtocols protocols;
  static final shared = ResearchDesk();
  final Directory? directory;
  final bool transient;
  final Future<List<PublicEvidence>> Function(FeedSource)? fetcher;
  final _journals = <String, Journal>{};
  final _manual = <String, ManualReportTask>{};
  final _recentReports = <String, ({String agentId, int key})>{};
  final _automating = <String>{};
  final _attempted = <(String, ReportKind), int>{};
  final automationErrors = <(String, ReportKind), ResearchFailure>{};
  void _reportStateChanged() => notifyListeners();
  bool automating(String id) => _automating.contains(id);
  final _busy = <String, Completer<void>>{};
  final _retrying = <String, String>{};
  bool retrying(String agent, String source) => _retrying[agent] == source;
  final _progress = <String, FeedRefreshProgress>{};
  FeedRefreshProgress? refreshProgress(String id) => _progress[id];
  final alertFailures = <String>{};
  void _setAlertFailure(Set<String> ids, bool failed) {
    final before = alertFailures.length;
    if (failed) {
      alertFailures.addAll(ids);
    } else {
      alertFailures.removeAll(ids);
    }
    if (alertFailures.length != before) notifyListeners();
  }

  // Opening an agent can overlap a stock pull or a scheduled refresh.
  // Flush only once the last participant has committed its updates.
  _AlertBatch _feedAlerts = _AlertBatch();
  int _feedPasses = 0;
  // Do not retry a failed URL for every subscriber in the same refresh pass.
  final _passFailures = <String, ResearchFailure>{};
  Future<void> _withFeedAlerts(Future<void> Function(_AlertBatch) run) async {
    _feedPasses++;
    try {
      await run(_feedAlerts);
    } finally {
      if (--_feedPasses == 0) {
        _passFailures.clear();
        final completed = _feedAlerts;
        _feedAlerts = _AlertBatch();
        await _sendFeeds(completed);
      }
    }
  }

  final failed = <String>{};
  final _failures = <String, Map<String, ResearchFailure>>{};
  Map<String, ResearchFailure> failures(String agent) =>
      Map.unmodifiable(_failures[agent] ?? const <String, ResearchFailure>{});
  void _resetErrors(String id) {
    _feedAlerts.feeds.remove(id);
    final task = _manual[id];
    if (task != null) {
      if (task.running) {
        task.cancel();
      } else {
        _manual.remove(id);
      }
    }
    _attempted.removeWhere((k, _) => k.$1 == id);
    automationErrors.removeWhere((k, _) => k.$1 == id);
    _progress.remove(id);
    alertFailures.remove(id);
    _failures.remove(id);
    failed.remove(id);
  }

  final _generation = <String, int>{};
  // Memory edits invalidate queued report authorizations, never news refreshes.
  final _memoryRevision = <String, int>{};
  void _memoryChanged(String id) {
    _memoryRevision[id] = (_memoryRevision[id] ?? 0) + 1;
  }

  void notesEdited(ResearchAgent before, ResearchAgent after) {
    const runtime = ResearchRuntime();
    if (!mapEquals(
      ResearchNote.versions(runtime.reportNotes(before)),
      ResearchNote.versions(runtime.reportNotes(after)),
    )) {
      _memoryChanged(before.id);
    }
  }

  final _requests = <String, Future<FeedBatch>>{};
  late final _throttle = FeedThrottle(archive.db);
  // Keep a small window of public responses for agents sharing a source.
  final _recent = <String, FeedBatch>{};
  Future<void>? _ready;
  int _epoch = 0;
  int _revision = 0;
  late final headlines = HeadlineTranslations(transient ? null : archive.db);
  late final archive = ResearchArchive(ResearchDatabase(directory));
  Future<ResearchAgent> stopSharing(ResearchAgent agent) async {
    final id = agent.id;
    _memoryChanged(id);
    if (!transient) await archive.stopSharing(id);
    journal(id).stopSharing();
    final updated = agent.copyWith(
      notes: [
        for (final n in agent.notes)
          n.remember ? n.edited(n.text, remember: false) : n,
      ],
    );
    notifyListeners();
    return updated;
  }

  Future<void> clearMemory(String id) async {
    _generation[id] = (_generation[id] ?? 0) + 1;
    _recent.clear();
    if (!transient) await archive.clear(id);
    final j = journal(id);
    _resetErrors(id);
    j.clearMemory();
    notifyListeners();
  }

  final transferRevision = ValueNotifier<int>(0);
  bool get working => _busy.isNotEmpty;
  Future<void> reloadTransferred() async {
    if (transient) return;
    if (_ready != null) {
      await _ready;
      final fresh = await archive.load();
      _journals
        ..clear()
        ..addAll(fresh);
      _syncBadge();
      notifyListeners();
    }
    transferRevision.value++;
  }

  bool busy(String id) => _busy.containsKey(id);
  Journal journal(String id) => _journals.putIfAbsent(id, Journal.new);
  Future<void> load() => _ready ??= _load().catchError((Object e) {
    _ready = null;
    throw e;
  });
  Future<void> _load() async {
    if (transient) return;
    _journals.addAll(await archive.load());
    _loaded = true;
    _syncBadge();
    if (latestUnread != null) notifyListeners();
  }

  ({String agentId, String sourceId})? get latestUnread {
    ({String agentId, String sourceId})? target;
    var latest = 0;
    for (final agent in _journals.entries) {
      for (final source in agent.value.unread.entries) {
        if (source.value <= latest) continue;
        latest = source.value;
        target = (agentId: agent.key, sourceId: source.key);
      }
    }
    return target;
  }

  Future<void>? _workerMerge;

  Future<void> loadForAlert() async {
    final warm = _ready != null;
    await load();
    if (Platform.isAndroid && warm && !transient) await _mergeWorkerUpdates();
  }

  Future<void> _mergeWorkerUpdates() => _workerMerge ??= _readWorkerUpdates()
      .whenComplete(() => _workerMerge = null);

  Future<void> _readWorkerUpdates() async {
    final epoch = _epoch, revision = _revision;
    var changed = false;
    // A WorkManager engine can commit while the foreground isolate sleeps.
    final fresh = await archive.load();
    if (epoch != _epoch || revision != _revision) return;
    for (final entry in fresh.entries) {
      final id = entry.key, newer = entry.value;
      final current = journal(id);
      if (busy(id) || automating(id)) continue;
      final known = current.reports.map((r) => r.key).toSet();
      if (newer.reports.any((r) => !known.contains(r.key))) {
        current.reports
          ..clear()
          ..addAll(newer.reports);
        changed = true;
      }
      if (!newer.checked.entries.any(
        (e) => e.value > (current.checked[e.key] ?? 0),
      )) {
        continue;
      }
      if (current.checked.entries.any(
        (e) => e.value > (newer.checked[e.key] ?? 0),
      )) {
        continue;
      }
      newer.reports
        ..clear()
        ..addAll(current.reports);
      _journals[id] = newer;
      changed = true;
      for (final e in newer.checked.entries) {
        if (e.value > (current.checked[e.key] ?? 0)) {
          _failures[id]?.remove(e.key);
        }
      }
      if (_failures[id]?.isNotEmpty != true) failed.remove(id);
    }
    if (changed) notifyListeners();
  }

  // Resolve after the archive and agents are loaded, even on a cold launch.
  ({String agentId, String sourceId})? notificationTarget(
    List<ResearchAgent> agents,
    String key,
  ) {
    ({String agentId, String sourceId})? fallback;
    var latest = 0;
    for (final agent in agents) {
      final unread = journal(agent.id).unread;
      for (final spec in agent.plan.sources) {
        final source = FeedSource(spec.address, spec.branch).id;
        final target = (agentId: agent.id, sourceId: source);
        if (key.isNotEmpty && researchSourceKey(agent.id, source) == key) {
          return target;
        }
        final stamp = unread[source] ?? 0;
        if (stamp > latest) {
          latest = stamp;
          fallback = target;
        }
      }
    }
    return fallback;
  }

  ({String agentId, ResearchReport? report})? reportAlertTarget(
    List<ResearchAgent> agents,
    String key,
  ) {
    if (key.isNotEmpty) {
      final owner = key.split('.').first;
      final agent = agents.where((a) => researchId(a.id) == owner).firstOrNull;
      if (agent == null) return null;
      final report = journal(agent.id).reports
          .where((r) => researchReportKey(agent.id, r.key) == key)
          .firstOrNull;
      return (agentId: agent.id, report: report);
    }
    // Older notifications did not identify the report or its agent.
    ({String agentId, ResearchReport report})? latest;
    for (final agent in agents) {
      for (final report in journal(agent.id).reports) {
        if (latest == null || report.key > latest.report.key) {
          latest = (agentId: agent.id, report: report);
        }
      }
    }
    return latest;
  }

  Future<void> markSourceRead(String agent, String source, int stamp) =>
      _acknowledge(agent, {source: stamp});

  // Snapshot before selection starts a refresh. Later arrivals stay unread.
  Future<void> markAgentRead(String agent) =>
      _acknowledge(agent, {...?_journals[agent]?.unread});

  Future<void> _acknowledge(String agent, Map<String, int> stamps) async {
    final unread = _journals[agent]?.unread;
    if (unread == null || stamps.isEmpty) return;
    stamps.removeWhere((source, stamp) => unread[source] != stamp);
    if (stamps.isEmpty) return;
    try {
      if (!transient) await archive.markRead(agent, stamps);
    } catch (_) {
      // Keep the indicator until the acknowledgement can be persisted.
      return;
    }
    if (!identical(unread, _journals[agent]?.unread)) return;
    final before = unread.length;
    unread.removeWhere((source, stamp) => stamps[source] == stamp);
    if (before != unread.length) notifyListeners();
  }

  Future<ResearchAgent> setReportMemory(
    ResearchAgent agent,
    ResearchReport report,
    bool enabled,
  ) => saveContributions(agent, report, (
    remember: enabled,
    rating: report.feedback?.rating ?? 0,
    comment: report.feedback?.comment ?? '',
    note: null,
  ));

  Future<ResearchAgent> saveContributions(
    ResearchAgent agent,
    ResearchReport report,
    ReportDraft draft, {
    Future<void> Function(ResearchAgent)? saveDemo,
  }) async {
    final id = agent.id;
    if (!journal(id).reports.contains(report)) {
      throw StateError('Report not found');
    }
    final enabled = draft.remember;
    final old = report.feedback;
    final feedback = draft.rating == 0 && draft.comment.isEmpty
        ? null
        : ReportFeedback(
            rating: draft.rating,
            comment: draft.comment,
            updated:
                old != null &&
                    old.rating == draft.rating &&
                    old.comment == draft.comment
                ? old.updated
                : DateTime.now(),
            rememberFor: enabled ? agent.profile : null,
          );
    // A missing editor leaves the original note intact. Empty text removes it.
    final previous = agent.notes
        .where((n) => n.origin == report.key)
        .firstOrNull;
    final text = draft.note;
    final changed = text != null && text != (previous?.text ?? '');
    final replacement = !changed || text.isEmpty
        ? null
        : previous?.edited(text, remember: enabled) ??
              ResearchNote(
                text,
                DateTime.now(),
                origin: report.key,
                remember: enabled,
              );
    final updated = agent.copyWith(
      notes: [
        ?replacement,
        for (final n in agent.notes)
          if (!changed || n != previous)
            n.origin == report.key && n.remember != enabled
                ? n.edited(n.text, remember: enabled)
                : n,
      ],
    );
    _memoryChanged(id);
    if (transient) {
      await saveDemo?.call(updated);
    } else {
      await archive.saveContributions(
        id,
        report.key,
        enabled,
        feedback,
        changed ? previous : null,
        replacement,
      );
    }
    journal(id).updateMemory(report, enabled, feedback);
    notifyListeners();
    return updated;
  }

  Future<void> setFeedback(
    String id,
    ResearchReport report,
    ReportFeedback? feedback,
  ) async {
    if (!journal(id).reports.contains(report)) {
      throw StateError('Report not found');
    }
    if (report.feedback?.shared == true || feedback?.shared == true) {
      _memoryChanged(id);
    }
    if (!transient) await archive.setFeedback(id, report, feedback);
    journal(id).updateFeedback(report, feedback);
    notifyListeners();
  }

  Future<void> report(
    String id,
    ResearchReport report, {
    bool remove = false,
    String? cacheKey,
  }) async {
    if (!transient) {
      await archive.report(id, report, remove, cacheKey: cacheKey);
    }
    final history = journal(id).reports;
    if (remove) {
      _memoryChanged(id);
      journal(id).removeReport(report);
    } else {
      history.insert(0, report);
    }
    notifyListeners();
  }

  Future<void> edited(ResearchAgent before, ResearchAgent? after) async {
    _revision++;
    _feedAlerts.feeds.clear();
    final id = before.id;
    _generation[id] = (_generation[id] ?? 0) + 1;
    _resetErrors(id);
    final active = {
      if (after != null)
        for (final f in after.plan.savedSources)
          FeedSource(f.address, f.branch).id,
    };
    final j = after == null ? _journals.remove(id) : journal(id);
    for (final f in before.plan.savedSources) {
      final key = FeedSource(f.address, f.branch).id;
      if (active.contains(key)) continue;
      _recent.remove(FeedSource(f.address, f.branch).cacheKey);
      if (after == null || j == null) continue;
      j.events.removeWhere(
        (id, e) => e.branch == f.branch && (j.origins[id] ?? key) == key,
      );
      j.checked.remove(key);
      j.manualAt.remove(key);
      j.unread.remove(key);
      j.feedKeys.remove(key);
      j.attempts.remove(key);
    }
    if (after != null && j != null) {
      j.excerpts.removeWhere((id, _) => !j.events.containsKey(id));
      j.origins.removeWhere((id, _) => !j.events.containsKey(id));
      j.changes.removeWhere((id) => !j.events.containsKey(id));
    }
    if (!transient) {
      await archive.edited(id, after == null, active);
    }
    notifyListeners();
  }

  Future<FeedBatch> _fetch(
    FeedSource feed,
    bool Function() stillLinked,
    DateTime? deadline,
  ) async {
    if (fetcher != null) {
      return (
        events: await fetcher!(feed),
        guids: feed.guids,
        bodies: feed.excerpts,
        fetched: DateTime.now().millisecondsSinceEpoch,
      );
    }
    final result = await feed.fetch(
      (topicId: '', cursor: null),
      stillLinked: stillLinked,
      deadline: deadline,
    );
    return (
      events: result.events,
      bodies: feed.excerpts,
      guids: feed.guids,
      fetched: DateTime.now().millisecondsSinceEpoch,
    );
  }

  FeedBatch _forSubscription(FeedBatch batch, FeedSource feed) {
    if (identical(batch.guids, feed.guids)) return batch;
    final events = <PublicEvidence>[];
    final bodies = <String, String>{}, guids = <String, String>{};
    for (final e in batch.events) {
      final guid = batch.guids[e.id];
      final id = guid == null ? e.id : feed.eventId(guid);
      if (guid != null) guids[id] = guid;
      if (batch.bodies[e.id] case final body?) bodies[id] = body;
      events.add((
        id: id,
        branch: feed.branch,
        version: e.version,
        source: e.source,
        fact: e.fact,
        publishedAt: e.publishedAt,
      ));
    }
    return (
      events: events,
      bodies: bodies,
      guids: guids,
      fetched: batch.fetched,
    );
  }

  Future<void> refresh(
    ResearchAgent a, {
    bool manual = false,
    bool onOpen = false,
    String? sourceId,
    DateTime? deadline,
  }) => _withFeedAlerts(
    (batch) => _refresh(
      batch,
      a,
      manual: manual,
      onOpen: onOpen,
      sourceId: sourceId,
      deadline: deadline,
    ),
  );

  DateTime? lastNewsUpdate(String agentId) {
    final checked = _journals[agentId]?.checked;
    if (checked == null || checked.isEmpty) return null;
    return DateTime.fromMillisecondsSinceEpoch(
      checked.values.reduce((a, b) => a > b ? a : b),
    );
  }

  // A pull also works with automatic updates off, but respects the feed TTL.
  Future<void> refreshWorkspace(ResearchAgent agent) {
    // Join an automatic refresh for this agent instead of silently ignoring the pull.
    final running = _busy[agent.id];
    if (running != null) return running.future;
    if (transient ||
        agent.plan.sources.isEmpty ||
        generatingReport(agent.id) ||
        automating(agent.id)) {
      return Future.value();
    }
    return _withFeedAlerts((batch) => _refresh(batch, agent, workspace: true));
  }

  Future<void> _refresh(
    _AlertBatch batch,
    ResearchAgent a, {
    bool workspace = false,
    bool manual = false,
    bool onOpen = false,
    String? sourceId,
    DateTime? deadline,
  }) async {
    if (transient ||
        (!manual &&
            !workspace &&
            (a.plan.paused || (!onOpen && a.plan.hours == 0))) ||
        busy(a.id)) {
      return;
    }
    _busy[a.id] = Completer<void>();
    final foreground = manual || onOpen || workspace;
    final interval = Duration(hours: a.plan.hours == 0 ? 24 : a.plan.hours)
        .inMilliseconds;
    var completed = 0, added = 0;
    final stories = <String, String>{};
    var total = 0;
    void record() =>
        _progress[a.id] = (completed: completed, total: total, added: added);
    _progress.remove(a.id);
    final generation = _generation[a.id], epoch = _epoch;
    bool valid() => generation == _generation[a.id] && epoch == _epoch;
    try {
      await load();
      if (!valid()) return;
      final j = journal(a.id);
      final issues = _failures.putIfAbsent(a.id, () => {});
      final feeds = [
        for (final e in a.plan.sources)
          FeedSource(
            e.address,
            e.branch,
            protocols: protocols,
            throttle: _throttle,
          ),
      ];
      bool fresh(int? time, int ttl) {
        if (time == null) return false;
        final age = DateTime.now().millisecondsSinceEpoch - time;
        return age >= 0 && age < ttl;
      }

      int ttl(FeedSource feed) =>
          Duration(hours: feed.minimumCacheHours).inMilliseconds;
      int effectiveInterval(FeedSource feed) => manual
          ? ttl(feed)
          : interval > ttl(feed)
          ? interval
          : ttl(feed);
      feeds.removeWhere((feed) {
        if (sourceId != null && sourceId != feed.id) return true;
        final issue = issues[feed.id];
        if (issue?.retryAt?.isAfter(DateTime.now()) == true) return true;
        if (ttl(feed) > 0 && fresh(j.checked[feed.id], ttl(feed))) return true;
        if (manual) {
          return issue == null &&
              fresh(
                j.manualAt[feed.id],
                const Duration(hours: 1).inMilliseconds,
              );
        }
        return fresh(j.checked[feed.id], interval) ||
            fresh(
              j.attempts[feed.id],
              const Duration(minutes: 10).inMilliseconds,
            );
      });
      total = feeds.length;
      if (total == 0) return;
      if (foreground) record();
      notifyListeners();
      feeds.sort((x, y) {
        if (x.isSearch != y.isSearch) return x.isSearch ? 1 : -1;
        final age = (j.attempts[x.id] ?? 0).compareTo(j.attempts[y.id] ?? 0);
        if (age != 0 ||
            OfficialData.matches(x.address) ==
                OfficialData.matches(y.address)) {
          return age;
        }
        return OfficialData.matches(x.address) ? -1 : 1;
      });
      final updates = Stopwatch()..start();
      for (final feed in feeds) {
        if (!valid() ||
            (deadline != null && DateTime.now().isAfter(deadline))) {
          break;
        }
        final retry = issues.containsKey(feed.id);
        if (retry) {
          _retrying[a.id] = feed.id;
          notifyListeners();
        }
        j.attempts[feed.id] = DateTime.now().millisecondsSinceEpoch;
        Future<FeedBatch>? owned;
        try {
          final key = feed.cacheKey;
          final recent = _recent[key];
          final checked = j.checked[feed.id] ?? 0;
          final useScheduled = !manual || ttl(feed) > 0;
          final cached =
              useScheduled &&
                  recent != null &&
                  fresh(recent.fetched, effectiveInterval(feed)) &&
                  recent.fetched > checked
              ? recent
              : await archive.sharedBatch(
                  a.id,
                  feed,
                  checked,
                  manual: !useScheduled,
                  interval: effectiveInterval(feed),
                );
          if (!valid()) return;
          Future<FeedBatch> request() async {
            if (_passFailures[key] case final failure?) throw failure;
            try {
              return await _requests.putIfAbsent(
                key,
                () => owned = _fetch(feed, valid, deadline),
              );
            } catch (error) {
              if (valid() && error is! _SubscriptionChanged) {
                _passFailures[key] = ResearchFailure.from(error);
              }
              rethrow;
            }
          }

          final items = cached ?? await request();
          final local = _forSubscription(items, feed);
          final now = items.fetched;
          if (!valid()) return;
          final committed = await archive.ingest(
            a,
            feed.id,
            local.events,
            local.bodies,
            now,
            feedKey: key,
            guids: local.guids,
            manual: manual,
            scheduledFeed: Platform.isAndroid && !foreground ? feed : null,
          );
          if (!valid()) return;
          if ((_recent[key]?.fetched ?? 0) < now) {
            _recent.remove(key);
            _recent[key] = items;
            if (_recent.length > 16) _recent.remove(_recent.keys.first);
          }
          // SQLite retains excerpts. Read them when the story is opened.
          j.merge(
            a,
            feed,
            committed.accepted,
            DateTime.fromMillisecondsSinceEpoch(now),
          );
          j.feedKeys[feed.id] = key;
          if (manual) j.manualAt[feed.id] = now;
          added += committed.added;
          issues.remove(feed.id);
          if (committed.updates > 0) {
            j.unread[feed.id] = now;
            for (final story in committed.stories) {
              stories[story] = feed.id;
            }
          }
        } on _SubscriptionChanged {
          return;
        } catch (error) {
          if (!valid()) return;
          issues[feed.id] = ResearchFailure.from(error);
        } finally {
          // Keep the response in flight until its checkpoint is visible.
          if (owned != null && identical(_requests[feed.cacheKey], owned)) {
            _requests.remove(feed.cacheKey);
          }
          if (retry) _retrying.remove(a.id);
        }
        completed++;
        if (foreground) record();
        if (retry || completed == 1 || updates.elapsedMilliseconds >= 200) {
          notifyListeners();
          updates.reset();
        }
      }
      if (valid()) {
        batch.addFeed(a, stories);
        if (issues.isNotEmpty) {
          failed.add(a.id);
        } else {
          failed.remove(a.id);
        }
      }
    } finally {
      if (foreground && (!valid() || completed != total)) {
        _progress.remove(a.id);
      }
      _busy.remove(a.id)?.complete();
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
    // One system wake-up can service several independently due schedules.
    final hours = agents.any((a) => a.plan.hasReports)
        ? 1
        : intervals.firstOrNull ?? 0;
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
      // Cancel legacy fixed-time notifications. Only real completions alert.
      'daily': <int>[],
      'body': L10n.t('exploreUpdate'),
    });
    scheduleError = code == 0 ? null : code;
    notifyListeners();
  }

  Future<void>? _stockCheck;

  // A pull on Stocks must never enter report automation or bypass feed TTLs.
  Future<void> checkStockNews() {
    if (transient || !ProService.instance.isPro) return Future.value();
    return _stockCheck ??= _checkStockNews().whenComplete(
      () => _stockCheck = null,
    );
  }

  Future<void> _checkStockNews() async {
    final epoch = _epoch, revision = _revision;
    bool eligible() =>
        epoch == _epoch && revision == _revision && ProService.instance.isPro;
    try {
      final agents = await SqliteResearchStore(directory: directory).load();
      if (!eligible() || agents.isEmpty) return;
      await load();
      await _refreshDueFeeds(agents, eligible: eligible);
    } catch (_) {
      // Source errors are recorded by refresh. Storage failures can wait for
      // the next check and must not change the stock refresh result.
    }
  }

  Future<bool> _refreshDueFeeds(
    List<ResearchAgent> agents, {
    required bool Function() eligible,
    DateTime? deadline,
  }) async {
    final active = agents
        .where((a) => a.plan.hours > 0 && !a.plan.paused)
        .toList();
    int last(ResearchAgent a) =>
        journal(a.id).attempts.values.fold(0, (a, b) => a > b ? a : b);
    active.sort((a, b) => last(a).compareTo(last(b)));
    await _withFeedAlerts((batch) async {
      for (final a in active) {
        if (!eligible() ||
            (deadline != null && DateTime.now().isAfter(deadline))) {
          break;
        }
        await _refresh(batch, a, deadline: deadline);
        if (!eligible()) {
          batch.feeds.remove(a.id);
          break;
        }
      }
    });
    return !active.any((a) => failed.contains(a.id));
  }

  Future<bool> catchUp({
    bool background = false,
    bool reschedule = true,
  }) async {
    if (!_mobile || transient) return false;
    if (!background && reschedule) {
      unawaited(EconomicReminders(EconomicCalendar(archive.db)).refresh());
    }
    final epoch = _epoch, revision = _revision;
    try {
      final agents = await const SqliteResearchStore().load();
      if (agents.isEmpty) {
        _loaded = true;
        _syncBadge();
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
        await _mergeWorkerUpdates();
        if (epoch != _epoch || revision != _revision) return false;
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
          ? DateTime.now().add(Duration(seconds: Platform.isIOS ? 23 : 90))
          : null;
      final feedsOk = await _refreshDueFeeds(
        agents,
        eligible: () => epoch == _epoch && revision == _revision,
        deadline: deadline,
      );
      if (agents.any((a) => a.plan.hasReports)) {
        final pro = ProService.instance;
        if (background && !pro.isPro) await pro.refresh();
        await runReportBatch(
          agents,
          eligible: () => epoch == _epoch && revision == _revision && pro.isPro,
          deadline: deadline,
        );
      }
      return epoch == _epoch && feedsOk;
    } catch (_) {
      return false;
    }
  }

  Iterable<String> _unreadKeys(Journal journal) =>
      journal.unread.keys.map((source) => journal.feedKeys[source] ?? source);

  int agentUnreadSourceCount(String agent) {
    final journal = _journals[agent];
    return journal == null ? 0 : _unreadKeys(journal).toSet().length;
  }

  int get unreadSourceCount =>
      _journals.values.expand(_unreadKeys).toSet().length;

  bool _loaded = false, _badgeEnabled = false;
  int? _badgeCount;
  Future<void> _badgeWrites = Future.value();

  void _syncBadge() {
    if (!_badgeEnabled) return;
    final pro = ProService.instance;
    if (pro.loading || (pro.isPro && !_loaded)) return;
    final count = pro.isPro ? unreadSourceCount : 0;
    if (_badgeCount == count) return;
    _badgeCount = count;
    // Serialize writes so a delayed update cannot undo a later read.
    _badgeWrites = _badgeWrites.then((_) async {
      if (_badgeCount != count) return;
      try {
        await exploreChannel.invokeMethod<void>('newsBadge', {'count': count});
      } on PlatformException {
        if (_badgeCount == count) _badgeCount = null;
      } on MissingPluginException {
        _badgeEnabled = false;
      }
    });
  }

  Future<void> install() async {
    if (!_mobile) return;
    if (Platform.isIOS && !_badgeEnabled && identical(this, shared)) {
      _badgeEnabled = true;
      addListener(_syncBadge);
      ProService.instance.addListener(_syncBadge);
      _syncBadge();
    }
    final channel = Platform.isAndroid ? androidReportChannel : exploreChannel;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'manualReportStopped') {
        for (final task in _manual.values.toList()) {
          if (task.requestId == call.arguments) task.cancel();
        }
        return null;
      }
      if (!Platform.isIOS) throw MissingPluginException();
      if (call.method == 'expired') {
        _epoch++;
        _feedAlerts.feeds.clear();
        return null;
      }
      if (call.method == 'refresh') {
        final ok = await catchUp(background: true);
        await _badgeWrites;
        return ok;
      }
      throw MissingPluginException();
    });
    if (!Platform.isIOS) return;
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
