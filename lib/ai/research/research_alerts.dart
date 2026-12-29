part of 'research_desk.dart';

/// One refresh pass. Count agents separately from shared article URLs.
class _AlertBatch {
  final feeds = <String, Set<String>>{};
  final reports = <ReportKind, Set<(String, int)>>{};

  void addFeed(ResearchAgent agent, Iterable<String> stories) {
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
      final stories = batch.feeds.values.expand((items) => items).toSet();
      final reservation = await archive.reserveAlert(now, stories);
      if (reservation == null) return;
      var sent = false;
      try {
        final agents = batch.feeds.values
            .where((items) => items.any(reservation.stories.contains))
            .length;
        sent = await _sendAlert(ids, 'feed', [
          L10n.t('exploreUpdate'),
          '${L10n.t("exploreAgents")} · ${_count(agents)}',
          '${L10n.t("reportNews")} · ${_count(reservation.stories.length)}',
        ]);
      } finally {
        if (!sent) await archive.releaseAlert(now, reservation.previous);
      }
    } catch (_) {
      _setAlertFailure(ids, true);
    }
  }

  Future<void> _sendReports(_AlertBatch batch) async {
    if (batch.reports.isEmpty || transient || !_canNotify) return;
    final ids = {
      for (final reports in batch.reports.values)
        for (final r in reports) r.$1,
    };
    await _sendAlert(ids, 'reports', [
      '${L10n.t("exploreReport")} · ${L10n.t("operationCompleted")}',
      for (final kind in ReportKind.values)
        if (batch.reports[kind] case final keys?)
          '${L10n.t(kind.label)} · ${_count(keys.length)}',
    ]);
  }

  bool get _canNotify => _mobile || alertSender != null;

  Future<bool> _sendAlert(
    Set<String> ids,
    String category,
    List<String> parts,
  ) async {
    try {
      final body = parts.join('  ');
      if (alertSender case final send?) {
        await send(category, body);
      } else {
        await exploreChannel.invokeMethod('alert', {
          'id': 'research.$category',
          'body': body,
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
