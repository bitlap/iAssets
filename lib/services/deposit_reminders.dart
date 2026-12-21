import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../l10n/l10n.dart';
import '../models/asset_account.dart';
import '../models/deposit_term.dart';
import 'serde/replicated_document.dart';
import 'icloud_storage.dart';

typedef ReminderRule = ({int days, bool sameDay});
typedef MaturityAlert = ({TimeDeposit deposit, DateTime time});

/// A missing override inherits global settings. Null explicitly silences one account.
class ReminderSettings {
  bool enabled = true, includeRenewals = false;
  int minutes = 540;
  ReminderRule rule = (days: 3, sameDay: false);
  final overrides = <String, ReminderRule?>{};
  ReminderSettings();
  static ReminderRule _rule(List data) =>
      (days: data.first as int, sameDay: data.last as bool);
  ReminderSettings.decode(String raw) {
    final m = jsonDecode(raw) as Map;
    enabled = m['enabled'];
    includeRenewals = m['renew'];
    minutes = m['minutes'];
    rule = _rule(m['rule']);
    for (final entry in (m['overrides'] as Map).entries) {
      overrides[entry.key] = entry.value == null ? null : _rule(entry.value);
    }
  }
  String encode() => jsonEncode({
    'enabled': enabled,
    'renew': includeRenewals,
    'minutes': minutes,
    'rule': [rule.days, rule.sameDay],
    'overrides': {
      for (final e in overrides.entries)
        e.key: e.value == null ? null : [e.value!.days, e.value!.sameDay],
    },
  });
  ReminderSettings copy() => ReminderSettings.decode(encode());

  List<MaturityAlert> alerts(Iterable<TimeDeposit> deposits, DateTime now) {
    if (!enabled) return [];
    final result = <MaturityAlert>[];
    for (final d in deposits) {
      final ruleForAccount = overrides.containsKey(d.id)
          ? overrides[d.id]
          : d.autoRenew && !includeRenewals
          ? null
          : rule;
      if (ruleForAccount == null || d.durationMonths <= 0) continue;
      final due = d.endDate;
      for (final lead in [
        if (ruleForAccount.days > 0) ruleForAccount.days,
        if (ruleForAccount.sameDay) 0,
      ]) {
        final time = DateTime(
          due.year,
          due.month,
          due.day - lead,
          minutes ~/ 60,
          minutes % 60,
        );
        if (time.isAfter(now) && !time.isBefore(d.startDate)) {
          result.add((deposit: d, time: time));
        }
      }
    }
    return result..sort((a, b) => a.time.compareTo(b.time));
  }
}

class DepositReminders {
  static const channel = MethodChannel('org.bitlap.assets/deposit-reminders');
  static final instance = DepositReminders();
  static const maxRequests = 60;
  static String day(DateTime d) =>
      DateTime(d.year, d.month, d.day).toIso8601String().split('T').first;
  // Only opaque term keys travel with a notification. Same-day deposits may
  // have different overrides, and an account may have rolled since delivery.
  static String target(TimeDeposit d) =>
      '${day(d.endDate)}@${storageFingerprint(DepositTerm(d).id).substring(0, 24)}';

  static Future<List<TimeDeposit>> pendingDeposits() async {
    final assets = await IcloudStorage.loadAssets(renewDeposits: false);
    final terms = DepositTerm.collect(
      assets,
      IcloudStorage.assetSnapshotFor(assets)!.activity,
    );
    final ids = assets.whereType<TimeDeposit>().map((d) => d.id).toSet();
    final now = DateTime.now();
    return [
      for (final t in terms)
        if (!t.paid &&
            (t.current ||
                (t.renewed &&
                    t.deposit.autoRenew &&
                    ids.contains(t.deposit.id) &&
                    day(t.date) == day(now))))
          t.deposit,
    ];
  }

  static String message(Iterable<DateTime> days) {
    final count = days.length;
    final text = L10n.t('reminderBody').replaceAll(
      '{date}',
      days
          .map((d) => DateFormat.yMd(L10n.intlLocale).format(d))
          .toSet()
          .join(' · '),
    );
    if (count < 2) return text;
    return '${L10n.t("reminderTitle")} (${NumberFormat.decimalPattern(L10n.intlLocale).format(count)}) · $text';
  }

  static List<Map<String, Object>> requests(List<MaturityAlert> alerts) {
    final groups = <DateTime, List<TimeDeposit>>{};
    for (final a in alerts) {
      (groups[a.time] ??= []).add(a.deposit);
    }
    return [
      for (final e in groups.entries.take(maxRequests))
        {
          'time': e.key.toIso8601String(),
          'body': message(e.value.map((d) => d.endDate)),
          'title': L10n.t('reminderTitle'),
          'dates': e.value.map(target).toSet().join(','),
        },
    ];
  }

  // Serialize all replacements. An older read must never re-enable cancelled alerts.
  Future<void> _tail = Future.value();
  Future<T> _queue<T>(Future<T> Function() work) {
    final job = _tail.then((_) => work());
    _tail = job.then<void>((_) {}, onError: (Object _, StackTrace st) {});
    return job;
  }

  // A local preference marks setup even if the user declined the system prompt.
  // FirstUse belongs to the guide and may be skipped for existing portfolios.
  Future<void> start() => _queue(() async {
    try {
      final raw = await channel.invokeMethod<String>('read');
      final settings = raw == null
          ? ReminderSettings()
          : ReminderSettings.decode(raw);
      if (raw == null) {
        final granted = await allowed() || await allowed(request: true);
        await channel.invokeMethod<void>('write', settings.encode());
        if (!granted) return;
      }
      if (settings.enabled) await _apply(settings);
    } on MissingPluginException {
      return;
    } catch (e) {
      debugPrint('Starting deposit reminders failed: ${e.runtimeType}');
    }
  });

  Future<ReminderSettings> read() async {
    final raw = await channel.invokeMethod<String>('read');
    return raw == null ? ReminderSettings() : ReminderSettings.decode(raw);
  }

  Future<bool> allowed({bool request = false}) async =>
      await channel.invokeMethod<bool>(request ? 'request' : 'authorized') ??
      false;
  Future<void> _apply(ReminderSettings settings) async {
    final alerts = settings.enabled && await allowed()
        ? settings.alerts(await pendingDeposits(), DateTime.now())
        : <MaturityAlert>[];
    await channel.invokeMethod<void>('schedule', requests(alerts));
  }

  Future<void> save(ReminderSettings settings) => _queue(() async {
    final old = await read();
    try {
      await _apply(settings);
      await channel.invokeMethod<void>('write', settings.encode());
    } catch (_) {
      try {
        await _apply(old);
      } catch (_) {}
      rethrow;
    }
  });
  Timer? _timer;
  void refresh() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 250), () {
      unawaited(
        _queue(() async {
          try {
            final s = await read();
            if (s.enabled) await _apply(s);
          } on MissingPluginException {
            return;
          } catch (e) {
            debugPrint(
              'Rescheduling deposit reminders failed: ${e.runtimeType}',
            );
          }
        }),
      );
    });
  }

  void stop() {
    _timer?.cancel();
  }
}
