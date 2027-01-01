part of 'research_desk.dart';

// Keep names, URLs and article text out of the notification payload.
String researchSourceKey(String agentId, String sourceId) =>
    researchId('$agentId|$sourceId');

String researchReportKey(String agentId, int reportId) =>
    '${researchId(agentId)}.${researchId('$agentId|$reportId')}';

typedef ResearchAlert = ({bool reports, String key});

const ResearchAlert economicAlert = (reports: false, key: 'bls-calendar');

// Internal route only. External payloads always identify an individual task.
const ResearchAlert continuedReportList = (
  reports: true,
  key: 'continued-list',
);

final _taskPattern = RegExp(r'^report-[0-9]{1,20}-[0-9]{1,20}$');

extension ReportTaskAlert on ResearchAlert {
  String? get taskId => reports && _taskPattern.hasMatch(key) ? key : null;
}

ResearchAlert? parseResearchAlert(String destination) {
  final parts = destination.split(':');
  if (parts.length != 3 || parts.first != 'explore') return null;
  return switch (parts[1]) {
    'calendar' when parts.last == 'bls' => economicAlert,
    'task' when _taskPattern.hasMatch(parts.last) => (
      reports: true,
      key: parts.last,
    ),
    'feed' => (reports: false, key: parts.last),
    'reports'
        when parts.last != continuedReportList.key &&
            !_taskPattern.hasMatch(parts.last) =>
      (reports: true, key: parts.last),
    _ => null,
  };
}

/// One refresh pass. Count agents separately from shared article URLs.
class _AlertBatch {
  final feeds = <String, Map<String, String>>{};
  final reports = <ReportKind, Set<(String, int)>>{};

  void addFeed(ResearchAgent agent, Map<String, String> stories) {
    if (agent.plan.alerts && stories.isNotEmpty) {
      (feeds[agent.id] ??= {}).addAll(stories);
    }
  }

  void addReports(ResearchAgent agent, ReportKind kind, Set<int> keys) {
    if (agent.plan.schedule(kind).notify && keys.isNotEmpty) {
      (reports[kind] ??= {}).addAll(keys.map((k) => (agent.id, k)));
    }
  }
}

extension _ResearchAlerts on ResearchDesk {
  String _count(int n) =>
      NumberFormat.decimalPattern(L10n.intlLocale).format(n);

  Future<void> _sendFeeds(_AlertBatch batch) async {
    if (batch.feeds.isEmpty || transient || !_canNotify) return;
    final ids = batch.feeds.keys.toSet();
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final stories = batch.feeds.values.expand((items) => items.keys).toSet();
      final reservation = await archive.reserveAlert(now, stories);
      if (reservation == null) return;
      var sent = false;
      try {
        final agents = batch.feeds.entries
            .where(
              (entry) => entry.value.keys.any(reservation.stories.contains),
            )
            .toList();
        // Only route to a story that survived cross-agent deduplication.
        final owner = agents.last;
        final source = owner.value.entries
            .lastWhere((item) => reservation.stories.contains(item.key))
            .value;
        sent = await _sendAlert(ids, 'feed', [
          L10n.t('exploreUpdate'),
          '${L10n.t("exploreAgents")} · ${_count(agents.length)}',
          '${L10n.t("reportNews")} · ${_count(reservation.stories.length)}',
        ], targetKey: researchSourceKey(owner.key, source));
      } finally {
        if (!sent) await archive.releaseAlert(now, reservation.previous);
      }
    } catch (_) {
      _setAlertFailure(ids, true);
    }
  }

  Future<void> _sendReports(_AlertBatch batch) async {
    if (batch.reports.isEmpty || transient || !_canNotify) return;
    final reports = batch.reports.values.expand((group) => group);
    final ids = reports.map((item) => item.$1).toSet();
    final latest = reports.reduce((a, b) => a.$2 > b.$2 ? a : b);
    await _sendAlert(ids, 'reports', [
      '${L10n.t("exploreReport")} · ${L10n.t("operationCompleted")}',
      for (final kind in ReportKind.values)
        if (batch.reports[kind] case final keys?)
          '${L10n.t(kind.label)} · ${_count(keys.length)}',
    ], targetKey: researchReportKey(latest.$1, latest.$2));
  }

  bool get _canNotify => _mobile || alertSender != null;

  Future<bool> _sendAlert(
    Set<String> ids,
    String category,
    List<String> parts, {
    required String targetKey,
  }) async {
    try {
      final body = parts.join('  ');
      if (alertSender case final send?) {
        await send(category, body);
      } else {
        await exploreChannel.invokeMethod('alert', {
          'id': 'research.$category',
          'body': body,
          'targetKey': targetKey,
        });
      }
      _setAlertFailure(ids, false);
      return true;
    } catch (_) {
      _setAlertFailure(ids, true);
      return false;
    }
  }
}
