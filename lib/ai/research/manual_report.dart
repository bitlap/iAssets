part of 'research_desk.dart';

/// Session state belongs to the agent. Only the completed report is archived.
class ManualReportTask extends ChangeNotifier {
  ManualReportTask._(this.kind, this.sourceId, this.topic, this.days);

  final ReportKind kind;
  final String? sourceId, topic;
  final int days;
  final _clock = Stopwatch()..start();
  Duration get elapsed => _clock.elapsed;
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
    notifyListeners();
  }

  void _update(String key, String text) {
    if (cancelled || !running) return;
    stage = key;
    detail = text;
    notifyListeners();
  }
}

extension ManualReports on ResearchDesk {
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
    Future<bool> Function()? requestSharing,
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
    try {
      final j = journal(id);
      var events = visible;
      final combined = kind == ReportKind.combined;
      if (combined && events.isEmpty && !agent.plan.paused && !transient) {
        task._update('exploreNews', '');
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
        requestSharing: requestSharing == null
            ? null
            : () async {
                if (!active() || !await requestSharing()) {
                  task.cancel();
                  return false;
                }
                return active();
              },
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
      if (!active() && identical(_manual[id], task)) _manual.remove(id);
      _reportStateChanged();
    }
    return task;
  }
}
