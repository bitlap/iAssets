part of 'research_desk.dart';

/// Session state belongs to the agent. Only the completed report is archived.
class ManualReportTask extends ChangeNotifier {
  ManualReportTask._(this.kind, this.sourceId, this.topic, this.days);

  static int _nextId = 0;
  final requestId =
      'report-${DateTime.now().microsecondsSinceEpoch}-${++_nextId}';
  ManualReportSession? _session;
  final ReportKind kind;
  final String? sourceId, topic;
  final int days;
  final _clock = Stopwatch()..start();
  int get progressUnits => _session?.units ?? 0;
  Duration get elapsed => _clock.elapsed;
  bool get continued => running && !cancelled && _session?.continued == true;
  bool get running => _clock.isRunning;
  String stage = 'aiGenerating', detail = '', source = '';
  bool _cancelled = false;
  bool get cancelled => _cancelled;
  ResearchReport? result;
  bool reused = false;
  ResearchFailure? failure;
  String? notice;

  void cancel() {
    if (!running || cancelled) return;
    _cancelled = true;
    unawaited(_session?.finish());
    notifyListeners();
  }

  void _update(String key, String text) {
    if (cancelled || !running) return;
    stage = key;
    detail = text;
    notifyListeners();
  }
}

typedef ReportTaskTarget = ({
  String agentId,
  ManualReportTask? job,
  ResearchReport? report,
});

extension ManualReports on ResearchDesk {
  // Never substitute a newer job for a stale tap, even within the same agent.
  ReportTaskTarget? reportTaskTarget(List<ResearchAgent> agents, String id) {
    if (!_taskPattern.hasMatch(id)) return null;
    final recent = _recentReports[id];
    for (final a in agents) {
      final job = _manual[a.id];
      if (job != null && job.requestId == id && !job.cancelled) {
        return (agentId: a.id, job: job, report: null);
      }
      if (recent != null && recent.agentId != a.id) continue;
      final saved = _journals[a.id]?.reports
          .where(
            (r) => recent == null ? r.manualTaskId == id : r.key == recent.key,
          )
          .firstOrNull;
      if (saved != null) return (agentId: a.id, job: null, report: saved);
    }
    return null;
  }

  ResearchAlert? get continuedDestination {
    final active = _manual.values
        .where((job) => job.continued)
        .take(2)
        .toList();
    if (active.isEmpty) return null;
    if (active.length > 1) return continuedReportList;
    return (reports: true, key: active.single.requestId);
  }

  ManualReportTask? manualReport(String id) => _manual[id];
  bool generatingReport(String id) => _manual[id]?.running == true;

  void acknowledgeReport(String id, ManualReportTask task) {
    if (!task.running && identical(_manual[id], task)) {
      _manual.remove(id);
      _reportStateChanged();
    }
  }

  /// The screen may disappear while refreshing inputs, screening or saving.
  /// Only explicit cancellation and changes to the research context invalidate it.
  Future<ManualReportTask?> requestReport(
    ResearchAgent agent,
    List<PublicEvidence> visible, {
    String? sourceId,
    ReportReview? review,
    String? topic,
    DateTime? boundary,
  }) async {
    final id = agent.id;
    if (automating(id) || generatingReport(id)) return null;
    final kind = review != null
        ? ReportKind.trend
        : sourceId != null
        ? ReportKind.news
        : ReportKind.combined;
    final task = ManualReportTask._(kind, sourceId, topic, review?.days ?? 0);
    final language = L10n.currentLocale.toLanguageTag();
    final generation = _generation[id];
    final memoryRevision = _memoryRevision[id];
    bool active() =>
        !task.cancelled &&
        identical(_manual[id], task) &&
        generation == _generation[id] &&
        _memoryRevision[id] == memoryRevision &&
        language == L10n.currentLocale.toLanguageTag();
    _manual[id] = task;
    _reportStateChanged();
    ManualReportSession? session;
    try {
      if (_mobile && !transient) {
        session = task._session = await ManualReportSession.begin(
          requestId: task.requestId,
          android: Platform.isAndroid,
          shortTitle: L10n.t(switch (kind) {
            ReportKind.combined => 'combinedReport',
            ReportKind.news => 'newsReportLabel',
            ReportKind.trend => 'memoryTitle',
          }),
          title: L10n.t(switch (kind) {
            ReportKind.combined => 'generateCombined',
            ReportKind.news => 'generateSource',
            ReportKind.trend => 'memoryCompare',
          }),
        );
        if (!active()) return task;
      } else {
        session = task._session = ManualReportSession.local();
      }
      final j = journal(id);
      var events = visible;
      final combined = kind == ReportKind.combined;
      if (combined && events.isEmpty && !agent.plan.paused && !transient) {
        task._update('exploreNews', '');
        session.progress('exploreNews');
        await refresh(agent, onOpen: true);
        if (!active()) return task;
        events = j.visible(agent, bySource: true);
      }
      final packets = review == null
          ? sourcePackets(agent, events, j.origins)
          : null;
      if (sourceId != null) packets?.removeWhere((key, _) => key != sourceId);
      if (events.isEmpty || packets?.isEmpty == true) {
        task.failure = combined && events.isEmpty && failed.contains(id)
            ? const ResearchFailure('aiRefreshFailed')
            : const ResearchFailure('exploreEmptyFeed');
        return task;
      }
      final previous = j.reports.firstOrNull;
      task._update('aiGenerating', '');
      final result = await generateReport(
        agent,
        events,
        isActive: active,
        session: session,
        manualTaskId: task.requestId,
        regenerate: !agent.reuseReports,
        progress: task._update,
        onSource: (value) => task.source = value,
        onEmpty: () => task.notice = 'exploreEmptyFeed',
        review: review,
        topic: topic?.toLowerCase(),
        boundary: boundary,
        sources: packets,
        combine: combined,
        started: task._clock,
      );
      if (!active()) return task;
      if (result == null) {
        if (task.notice == null) {
          task.failure ??= const ResearchFailure('exploreFailure');
        }
      } else {
        task.result = result;
        task.reused = previous == result || j.reports.firstOrNull != result;
        if (!task.reused &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.paused) {
          await _sendReports(
            _AlertBatch()..addReports(agent, kind, {result.key}),
          );
        }
      }
    } on InsufficientEvidence {
      task.notice = 'weakEvidence';
    } catch (error) {
      task.failure = error is LimitReached
          ? const ResearchFailure('callsFull')
          : ResearchFailure.from(error);
    } finally {
      task._clock.stop();
      // A successful result lives in history. Only the initiating page needs
      // the returned task to open it, even when the report came from cache.
      final current = active();
      if (!current) task.result = null;
      if (task.result case final report?) {
        // Cache hits retain the original report metadata. Keep recent aliases in memory only.
        _recentReports[task.requestId] = (agentId: id, key: report.key);
        if (_recentReports.length > 64) {
          _recentReports.remove(_recentReports.keys.first);
        }
      }
      if (identical(_manual[id], task) && (!current || task.result != null)) {
        _manual.remove(id);
      }
      _reportStateChanged();
      await session?.finish(
        success: current && task.result != null,
        reused: task.reused,
        failureKey: current ? task.notice ?? task.failure?.key : null,
      );
      task._session = null;
    }
    return task;
  }
}
