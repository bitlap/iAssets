import 'research_types.dart';

enum ReportKind {
  news('reportNews', 'autoNewsHint'),
  combined('reportCombined', 'autoCombinedHint'),
  trend('reportTrend', 'autoTrendHint');

  const ReportKind(this.label, this.hint);
  final String label, hint;
}

/// Wall-clock time in the device's local timezone. Monday is 1, daily is 0.
/// Enabling a schedule never backfills an occurrence before consent.
class ReportSchedule {
  const ReportSchedule({
    this.enabledSince,
    this.minute = 480,
    this.weekday = 0,
    this.notify = false,
  });
  final int? enabledSince;
  final int minute, weekday;
  final bool notify;
  bool get enabled => enabledSince != null;
  bool get valid =>
      minute >= 0 &&
      minute < 1440 &&
      weekday >= 0 &&
      weekday <= 7 &&
      (enabledSince ?? 0) >= 0;

  ReportSchedule change({
    bool? enabled,
    int? minute,
    int? weekday,
    bool? notify,
    DateTime? now,
  }) {
    final reset =
        (minute != null && minute != this.minute) ||
        (weekday != null && weekday != this.weekday) ||
        !this.enabled;
    return ReportSchedule(
      enabledSince: !(enabled ?? this.enabled)
          ? null
          : reset
          ? (now ?? DateTime.now()).millisecondsSinceEpoch
          : enabledSince,
      minute: minute ?? this.minute,
      weekday: weekday ?? this.weekday,
      notify: notify ?? this.notify,
    );
  }

  /// Catch up at most the most recent missed slot, even across DST changes.
  DateTime? due(DateTime now) {
    if (!enabled || !valid) return null;
    final local = now.toLocal();
    DateTime at(int daysAgo) => DateTime(
      local.year,
      local.month,
      local.day - daysAgo,
      minute ~/ 60,
      minute % 60,
    );
    final offset = weekday == 0 ? 0 : (local.weekday - weekday) % 7;
    var slot = at(offset);
    if (slot.isAfter(local)) slot = at(offset + (weekday == 0 ? 1 : 7));
    return slot.millisecondsSinceEpoch < enabledSince! ? null : slot;
  }

  Json toJson() => {
    'since': enabledSince,
    'minute': minute,
    'weekday': weekday,
    'notify': notify,
  };
  factory ReportSchedule.fromJson(Json j) => ReportSchedule(
    enabledSince: j['since'],
    minute: j['minute'],
    weekday: j['weekday'],
    notify: j['notify'],
  );
}
