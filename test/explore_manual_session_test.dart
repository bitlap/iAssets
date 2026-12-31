import 'dart:async';

import 'package:assets/widgets/explore/report_resume.dart';
import 'package:assets/ai/core/research_failure.dart';
import 'package:assets/ai/core/research_limits.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/platform/manual_report_session.dart';
import 'package:assets/ai/platform/research_channel.dart';
import 'package:flutter/widgets.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(
    () => messenger.setMockMethodCallHandler(exploreChannel, (_) async => null),
  );
  tearDown(
    () => messenger.setMockMethodCallHandler(androidReportChannel, null),
  );
  tearDown(() => messenger.setMockMethodCallHandler(exploreChannel, null));

  testWidgets('only pause and resume opens progress, explicit links win', (
    tester,
  ) async {
    final gate = ReportResume();
    var count = 0;
    void send(AppLifecycleState state) => gate.transition(state, () => count++);
    send(AppLifecycleState.inactive);
    send(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
    expect(count, 0);
    for (final before in [true, false]) {
      send(AppLifecycleState.paused);
      if (before) gate.overrideDestination();
      send(AppLifecycleState.resumed);
      if (!before) gate.overrideDestination();
      await tester.pump(const Duration(seconds: 1));
      expect(count, 0);
    }
    send(AppLifecycleState.paused);
    send(AppLifecycleState.inactive);
    send(AppLifecycleState.resumed);
    send(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
    expect(count, 1);
  });

  test(
    'only accepted iOS continued sessions qualify and retain the wire ID',
    () async {
      for (final reply in [
        'continued:report-2-1',
        'report-2-1',
        'lease',
        'continued:other',
        null,
      ]) {
        final calls = <String>[];
        messenger.setMockMethodCallHandler(exploreChannel, (call) async {
          if (call.method == 'beginManualReport') return reply;
          calls.add(call.arguments['id'] as String);
          return null;
        });
        final session = await ManualReportSession.begin(
          requestId: 'report-2-1',
          title: 'Test',
        );
        expect(session.continued, reply == 'continued:report-2-1');
        session.progress('reportWriting');
        await session.finish();
        if (session.continued) expect(calls, ['report-2-1', 'report-2-1']);
      }
    },
  );

  void background(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  void foreground(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  testWidgets(
    'Android progress uses one task and keeps the model deadline in background',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final calls = <String>[];
      messenger.setMockMethodCallHandler(androidReportChannel, (call) async {
        calls.add(call.method);
        expect(call.arguments['id'], 'android');
        if (call.method == 'beginManualReport') {
          expect(call.arguments['channel'], L10n.t('reportDisplay'));
          return 'android';
        }
        return null;
      });
      final session = await ManualReportSession.begin(
        requestId: 'android',
        title: 'Report',
        android: true,
      );
      final response = Completer<String>();
      final expired = expectLater(
        session.waitForModel(response.future),
        throwsA(isA<TimeoutException>()),
      );
      background(tester);
      session.progress('reportWriting');
      await tester.pump(ResearchLimits.modelTimeout);
      await expired;
      foreground(tester);
      response.complete('late');
      await session.finish();
      await session.finish();
      await tester.pump();
      expect(calls, [
        'beginManualReport',
        'manualReportProgress',
        'endManualReport',
      ]);
    },
  );

  testWidgets('Android service denial leaves foreground requests cancellable', (
    tester,
  ) async {
    final methods = <String>[];
    messenger.setMockMethodCallHandler(androidReportChannel, (call) async {
      methods.add(call.method);
      return null;
    });
    final session = await ManualReportSession.begin(
      requestId: 'denied',
      title: 'Report',
      android: true,
    );
    session.progress('reportWriting');
    final response = Completer<String>();
    final stopped = expectLater(
      session.waitForModel(response.future),
      throwsStateError,
    );
    await session.finish();
    await stopped;
    response.complete('late');
    await tester.pump();
    expect(methods, ['beginManualReport']);
  });

  testWidgets('suspension does not expire or resend a manual model POST', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final released = <String>[];
    messenger.setMockMethodCallHandler(exploreChannel, (call) async {
      if (call.method == 'beginManualReport') return 'lease';
      expect(call.method, 'endManualReport');
      released.add(call.arguments['id'] as String);
      return null;
    });
    final session = await ManualReportSession.begin(
      requestId: 'lease',
      title: 'Generate report',
    );
    final pending = Completer<http.Response>();
    var sends = 0;
    final result = researchRequest(
      http.Request('POST', Uri.https('example.com', '/report')),
      client: MockClient((_) {
        sends++;
        return pending.future;
      }),
      responseDeadline: session.waitForModel,
    );
    await tester.pump();
    background(tester);
    await tester.pump(const Duration(minutes: 2));
    foreground(tester);
    await tester.pump(const Duration(seconds: 1));
    pending.complete(http.Response('done', 200));
    expect(await result, 'done');
    expect(sends, 1);
    await session.finish();
    expect(released, ['lease']);
  });

  testWidgets(
    'background completion and service errors are delivered without waiting for resume',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final session = await ManualReportSession.begin(
        requestId: 'lease',
        title: 'Generate report',
      );
      background(tester);
      final response = Completer<String>();
      final result = session.waitForModel(response.future);
      await tester.pump(const Duration(minutes: 1));
      response.complete('report');
      expect(await result, 'report');
      final error = ResearchFailure.httpStatus(504);
      await expectLater(
        session.waitForModel(Future.error(error)),
        throwsA(same(error)),
      );
      foreground(tester);
      await session.finish();
    },
  );

  testWidgets(
    'a stalled request still times out after returning and ignores late errors',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final session = await ManualReportSession.begin(
        requestId: 'lease',
        title: 'Generate report',
      );
      final pending = Completer<String>();
      final failure = expectLater(
        session.waitForModel(pending.future),
        throwsA(isA<TimeoutException>()),
      );
      background(tester);
      await tester.pump(const Duration(minutes: 2));
      foreground(tester);
      await tester.pump(ResearchLimits.modelTimeout);
      await failure;
      pending.completeError(StateError('late'));
      await tester.pump();
      await session.finish();
    },
  );

  test(
    'report mode reads without writing and persists explicit changes',
    () async {
      var system = false;
      messenger.setMockMethodCallHandler(exploreChannel, (call) async {
        expect(call.method, 'reportProgressMode');
        if (call.arguments.containsKey('system')) {
          system = call.arguments['system'];
        }
        return system;
      });
      expect(await ManualReportSession.systemProgress(), false);
      expect(await ManualReportSession.systemProgress(enabled: true), true);
      expect(await ManualReportSession.systemProgress(), true);
      expect(await ManualReportSession.systemProgress(enabled: false), false);
    },
  );

  testWidgets('a new batch is shown even when progress is clamped', (
    tester,
  ) async {
    final updates = <String>[];
    messenger.setMockMethodCallHandler(exploreChannel, (call) async {
      if (call.method == 'beginManualReport') return 'multi';
      if (call.method == 'manualReportProgress') {
        updates.add("${call.arguments['units']} ${call.arguments['subtitle']}");
      }
      return null;
    });
    final session = await ManualReportSession.begin(
      requestId: 'multi',
      title: 'Report',
    );
    session.segment(800, 900, index: 2, total: 3);
    session.progress('reportCombining');
    session.segment(800, 900, index: 0, total: 2);
    session.progress('reportCombining');
    session.progress('reportCombining');
    session.progress('reportCombining', counts: '12');
    session.progress('reportCombining', counts: '12');
    expect(session.units, 884);
    await session.finish();
    final stage = L10n.t('reportCombining');
    expect(updates, [
      '884 $stage · 3/3',
      '884 $stage · 1/2',
      '884 $stage · 1/2\n12',
    ]);
  });

  testWidgets(
    'system progress is monotonic, localized and omits private details',
    (tester) async {
      final units = <int>[];
      final endings = <bool>[];
      messenger.setMockMethodCallHandler(exploreChannel, (call) async {
        final args = Map<String, dynamic>.from(call.arguments);
        expect(args['id'], 'lease');
        if (call.method == 'beginManualReport') {
          expect(args['locale'], L10n.currentLocale.toLanguageTag());
          expect(args['cancel'], L10n.t('btnCancel'));
          expect(args['shortTitle'], 'Report');
          return args['id'];
        }
        if (call.method == 'manualReportProgress') {
          expect(args.keys, unorderedEquals(['id', 'units', 'subtitle']));
          expect(
            args['subtitle'],
            args['units'] == 995 ? L10n.t('reportSaving') : endsWith(' · 2/2'),
          );
          units.add(args['units']);
        } else {
          expect(call.method, 'endManualReport');
          endings.add(args['success']);
        }
        return null;
      });
      final session = await ManualReportSession.begin(
        requestId: 'lease',
        title: 'Generate report',
        shortTitle: 'Report',
      );
      session.segment(0, 800, index: 1, total: 2);
      session.progress('reportReading');
      session.progress('reportReading');
      session.progress('reportWriting');
      session.progress('reportScreening');
      session.segment(900, 1000);
      session.progress('reportSaving');
      await session.finish(success: true);
      session.progress('reportWriting');
      await session.finish();
      expect(units, [520, 620, 620, 995]);
      expect(endings, [true]);
    },
  );

  testWidgets(
    'cancellation releases an in-flight request and ignores a late response',
    (tester) async {
      final ended = <String>[];
      messenger.setMockMethodCallHandler(exploreChannel, (call) async {
        if (call.method == 'beginManualReport') return 'lease';
        expect(call.arguments['success'], false);
        ended.add(call.arguments['id']);
        return null;
      });
      final session = await ManualReportSession.begin(
        requestId: 'lease',
        title: 'Generate report',
      );
      final response = Completer<String>();
      final waiting = expectLater(
        session.waitForModel(response.future),
        throwsStateError,
      );
      await session.finish();
      await waiting;
      response.complete('late');
      await tester.pump();
      expect(ended, ['lease']);
    },
  );

  testWidgets(
    'short background fallback has no progress messages or queued retry',
    (tester) async {
      final methods = <String>[];
      messenger.setMockMethodCallHandler(exploreChannel, (call) async {
        methods.add(call.method);
        if (call.method == 'beginManualReport') return 'short';
        expect(call.arguments['id'], 'short');
        return null;
      });
      final session = await ManualReportSession.begin(
        requestId: 'lease',
        title: 'Generate report',
      );
      session.progress('reportReading');
      await session.finish(success: true);
      expect(methods, ['beginManualReport', 'endManualReport']);
    },
  );
}
