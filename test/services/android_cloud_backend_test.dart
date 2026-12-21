import 'dart:convert';
import 'dart:io';

import 'package:assets/services/platform/google_drive_backend.dart';
import 'package:assets/services/platform/google_session.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class Session implements GoogleSession {
  String? id = 'account-a';
  int refreshed = 0;
  @override
  String? get accountId => id;
  @override
  Future<void> initialize() async {}
  @override
  Future<String> accessToken({bool prompt = false}) async {
    expect(prompt, isFalse);
    return 'test-access-token';
  }

  @override
  Future<void> invalidate(String token) async {
    refreshed++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late Session session;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('drive-test-');
    session = Session();
  });
  tearDown(() async {
    await directory.delete(recursive: true);
  });
  const name = 'stock_state.json';
  const content = '{"format":1,"payload":{"records":[]}}';
  final digest = sha256.convert(utf8.encode(content)).toString();
  Map<String, Object> file(String id) => {
    'id': id,
    'appProperties': {'name': name, 'device': 'device-a', 'digest': digest},
  };
  http.Response json(Object value) => http.Response(
    jsonEncode(value),
    200,
    headers: {'content-type': 'application/json'},
  );

  test(
    'paginated snapshots remain independent and unchanged data is not uploaded',
    () async {
      var posts = 0;
      final cloud = GoogleDriveBackend(
        session: session,
        supportDirectory: () async => directory,
        client: MockClient((request) async {
          expect(request.headers['Authorization'], 'Bearer test-access-token');
          if (request.method == 'POST') {
            posts++;
            return json({'id': 'created'});
          }
          if (request.url.queryParameters['alt'] == 'media') {
            return http.Response(content, 200);
          }
          expect(request.url.queryParameters['spaces'], 'appDataFolder');
          return request.url.queryParameters['pageToken'] == null
              ? json({
                  'files': [file('replica-a')],
                  'nextPageToken': 'page-2',
                })
              : json({
                  'files': [file('replica-b')],
                });
        }),
      );
      final root = (await cloud.container())!;
      await cloud.prepare();
      expect(
        await cloud.readReplica(name, 'replica-a.json', 'google:account-a'),
        content,
      );
      expect(await Directory('$root/$name.replicas').list().length, 2);
      await cloud.writeReplica(name, 'device-a', content, 'google:account-a');
      expect(posts, 0);
      await cloud.writeReplica(name, 'device-b', content, 'google:account-a');
      expect(posts, 1);
      await cloud.writeReplica(name, 'device-b', content, 'google:account-a');
      expect(posts, 1);
    },
  );

  test(
    'partial download and checksum failure preserve the prior complete mirror',
    () async {
      var invalid = false;
      final cloud = GoogleDriveBackend(
        session: session,
        supportDirectory: () async => directory,
        client: MockClient((request) async {
          if (request.url.queryParameters['alt'] == 'media') {
            return http.Response(invalid ? 'incomplete' : content, 200);
          }
          return json({
            'files': [file('replica-a')],
          });
        }),
      );
      final root = (await cloud.container())!;
      await cloud.prepare();
      invalid = true;
      await expectLater(cloud.prepare(), throwsFormatException);
      expect(
        await File('$root/$name.replicas/replica-a.json').readAsString(),
        content,
      );
    },
  );

  test(
    'account change while downloading never publishes to either account',
    () async {
      late GoogleDriveBackend cloud;
      cloud = GoogleDriveBackend(
        session: session,
        supportDirectory: () async => directory,
        client: MockClient((request) async {
          session.id = 'account-b';
          return json({'files': []});
        }),
      );
      final root = (await cloud.container())!;
      await expectLater(
        cloud.prepare(),
        throwsA(
          isA<PlatformException>().having(
            (e) => e.code,
            'code',
            'cloud_account_changed',
          ),
        ),
      );
      expect(await Directory(root).exists(), isFalse);
      await expectLater(
        cloud.writeReplica(name, 'device', content, 'google:account-a'),
        throwsA(isA<PlatformException>()),
      );
    },
  );

  test(
    'expired access token refreshes once without prompting for consent',
    () async {
      var calls = 0;
      final cloud = GoogleDriveBackend(
        session: session,
        supportDirectory: () async => directory,
        client: MockClient((request) async {
          return calls++ == 0 ? http.Response('', 401) : json({'files': []});
        }),
      );
      await cloud.container();
      await cloud.prepare();
      expect(calls, 2);
      expect(session.refreshed, 1);
    },
  );
}
