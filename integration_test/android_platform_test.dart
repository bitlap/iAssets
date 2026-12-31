import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:assets/ai/storage/research_database.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/main.dart' as app;
import 'package:assets/services/serde/storage_file_lock.dart';
import 'package:assets/services/platform/google_drive_backend.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android native preferences, credentials and storage locks', (
    tester,
  ) async {
    if (!Platform.isAndroid) return;
    await tester.runAsync(() async {
      const privacy = MethodChannel('org.bitlap.assets/privacy');
      const credentials = MethodChannel('org.bitlap.assets/crypto-storage');
      const reminders = MethodChannel('org.bitlap.assets/deposit-reminders');
      const widget = MethodChannel('org.bitlap.assets/widget-snapshot');
      const build = MethodChannel('org.bitlap.assets/build-channel');
      expect(await build.invokeMethod<bool>('internalPro'), isFalse);
      const id = 'android-platform-test-credential';
      final model = {'account': researchId(id)};
      final before = await privacy.invokeMapMethod<String, bool>('read');
      try {
        await privacy.invokeMethod<void>('setHideAmounts', true);
        final hidden = await privacy.invokeMapMethod<String, bool>('read');
        expect(hidden?['hideAmounts'], isTrue);
        await credentials.invokeMethod<void>('saveConnection', {
          'id': id,
          'value': jsonEncode({
            'id': id,
            'exchange': 'binance',
            'name': 'Test connection',
            'region': 'global',
            'apiKey': 'not-a-real-api-key',
            'secret': 'not-a-real-secret',
          }),
        });
        // The activity's report bridge must coexist with credentials and schedules.
        await androidReportChannel.invokeMethod<void>('endManualReport', {
          'id': 'inactive-test-report',
          'success': false,
        });
        await exploreChannel.invokeMethod<void>('saveKey', {
          ...model,
          'value': 'test-token',
        });
        expect(
          await exploreChannel.invokeMethod<bool>('hasKey', model),
          isTrue,
        );
        expect(
          await exploreChannel.invokeMethod<String>('readKey', model),
          'test-token',
        );
        await exploreChannel.invokeMethod<void>('saveKey', {
          ...model,
          'value': 'replacement',
        });
        expect(
          await exploreChannel.invokeMethod<String>('readKey', model),
          'replacement',
        );
        expect(
          await exploreChannel.invokeMethod<int>('schedule', {
            'daily': [600, 720],
            'body': 'Test only',
          }),
          0,
        );
        final values = jsonDecode(
          (await credentials.invokeMethod<String>('readConnections'))!,
        ) as List;
        expect(values.where((row) => row['id'] == id), hasLength(1));
        final device = GoogleDriveBackend();
        final identity = await device.deviceIdentity();
        expect(identity, isNotEmpty);
        expect(await device.deviceIdentity(), identity);
        await reminders.invokeMethod<void>(
          'write',
          jsonEncode({
            'enabled': false,
            'renew': false,
            'minutes': 540,
            'rule': [3, false],
            'overrides': {},
          }),
        );
        expect(
          jsonDecode(
            (await reminders.invokeMethod<String>('read'))!,
          )['enabled'],
          isFalse,
        );
        expect(await reminders.invokeMethod<bool>('authorized'), isA<bool>());
        await reminders.invokeMethod<void>('schedule', [
          {
            'time': DateTime.now()
                .add(const Duration(days: 1))
                .toIso8601String(),
            'title': 'Test',
            'body': 'Test only',
            'dates': 'opaque-test-term',
          },
        ]);
        await reminders.invokeMethod<void>('schedule', <Object>[]);
        await widget.invokeMethod<void>('publish', {
          'schema': 1,
          'hidden': true,
        });
        await expectLater(
          widget.invokeMethod<void>('publish', {'schema': 9}),
          throwsA(isA<PlatformException>()),
        );
      } finally {
        await exploreChannel.invokeMethod<void>('schedule', {
          'daily': <int>[],
          'body': '',
        });
        await exploreChannel.invokeMethod<void>('deleteKey', model);
        expect(
          await exploreChannel.invokeMethod<bool>('hasKey', model),
          isFalse,
        );
        expect(
          await exploreChannel.invokeMethod<String>('readKey', model),
          isNull,
        );
        await credentials.invokeMethod<void>('removeConnections', [id]);
        await privacy.invokeMethod<void>(
          'setHideAmounts',
          before?['hideAmounts'] ?? false,
        );
      }
      final directory = await Directory.systemTemp.createTemp('android-lock-');
      try {
        // Opening a fresh research database exercises the bundled Android
        // native library and the FTS5 schema on the actual device.
        final db = ResearchDatabase(directory);
        expect(
          await db.run(
            (d) => d
                .select(
                  "SELECT count(*) FROM search_index WHERE search_index MATCH 'test'",
                )
                .single
                .values
                .first,
          ),
          0,
        );
        final path = '${directory.path}/storage.lock';
        final first = await StorageFileLock.acquire(path);
        var acquired = false;
        final pending = StorageFileLock.acquire(path).then((lock) {
          acquired = true;
          return lock;
        });
        try {
          await Future<void>.delayed(const Duration(milliseconds: 60));
          expect(acquired, isFalse);
        } finally {
          first.close();
        }
        final second = await pending.timeout(const Duration(seconds: 3));
        expect(acquired, isTrue);
        second.close();
      } finally {
        await directory.delete(recursive: true);
      }
    });
  });

  testWidgets('Android app starts with the native host', (tester) async {
    if (!Platform.isAndroid) return;
    app.main();
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(app.MyApp), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
