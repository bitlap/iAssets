import 'dart:io';

import 'package:assets/ai/feeds/economic_calendar.dart';
import 'package:assets/ai/feeds/economic_reminders.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/storage/research_database.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/notification_access.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final event = DateTime.utc(2027, 1, 8, 13, 30);
  final dates = [
    (time: event, code: 'CPI'),
    (time: event, code: 'NFP'),
    (time: event, code: 'CPI'),
  ];
  late EconomicReminders service;
  late Directory root;
  late DateTime now;
  late List<dynamic> pending;
  bool fail = false;
  setUp(() async {
    await initializeDateFormatting();
    L10n.applyLanguage('zh');
    root = await Directory.systemTemp.createTemp();
    now = event.subtract(const Duration(hours: 2));
    pending = [];
    fail = false;
    service = EconomicReminders(
      EconomicCalendar(ResearchDatabase(root), clock: () => now),
    );
    messenger.setMockMethodCallHandler(NotificationAccess.channel, (
      call,
    ) async {
      expect(call.method, 'economic');
      if (fail) throw PlatformException(code: 'schedule');
      pending = call.arguments as List;
      return null;
    });
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(NotificationAccess.channel, null);
    await root.delete(recursive: true);
  });
  test('one local alert per release time, replaces on language, lead and calendar changes', () async {
    expect(await service.minutes(), 0);
    await service.sync(dates);
    expect(pending, isEmpty);
    for (final lead in EconomicReminders.choices) {
      await service.sync(dates, lead: lead);
      expect(
        pending.single['time'],
        '${event.subtract(Duration(minutes: lead)).millisecondsSinceEpoch}',
      );
      expect(pending.single['body'], startsWith('消费者价格指数 · 就业报告 · '));
    }
    L10n.applyLanguage('en');
    await service.sync(dates);
    expect(pending.single['title'], 'US economic calendar');
    final moved = event.add(const Duration(days: 1));
    await service.sync([(code: 'CPI', time: moved)]);
    expect(pending.single['event'], '${moved.millisecondsSinceEpoch}');
    await Future.wait([service.sync(dates, lead: 0), service.sync(dates)]);
    expect(pending, isEmpty);
    expect(await service.minutes(), 0);
    expect(parseResearchAlert('explore:calendar:bls'), economicAlert);
    expect(parseResearchAlert('explore:calendar:foo'), isNull);
  });
  test('never repeat after scheduled time, including off then on', () async {
    await service.sync(dates, lead: 60);
    now = event.subtract(const Duration(minutes: 45));
    await service.sync(dates, lead: 0);
    await service.sync(dates, lead: 15);
    expect(pending, isEmpty);
  });
  test(
    'failed scheduling keeps previous preference, bounded future batch refills',
    () async {
      fail = true;
      await expectLater(
        service.sync(dates, lead: 30),
        throwsA(isA<PlatformException>()),
      );
      expect(await service.minutes(), 0);
      fail = false;
      final many = List.generate(
        15,
        (i) => (time: event.add(Duration(days: i)), code: 'PPI'),
      );
      await service.sync(many.reversed.toList(), lead: 30);
      expect(pending.length, 12);
      expect(pending.first['event'], '${event.millisecondsSinceEpoch}');
      now = event;
      await service.sync(many);
      expect(pending.first['event'], '${many[1].time.millisecondsSinceEpoch}');
      await service.sync([]);
      expect(pending, isEmpty);
    },
  );
}
