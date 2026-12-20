import 'dart:isolate';
import 'dart:convert';
import 'dart:io';

import 'package:assets/services/serde/atomic_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;
  setUp(
    () async =>
        directory = await Directory.systemTemp.createTemp('atomic-doc-'),
  );
  tearDown(() => directory.delete(recursive: true));

  for (final stage in [
    'beforeTemporaryWrite',
    'afterTemporaryWrite',
    'beforeBackupReplace',
    'beforeCommit',
  ]) {
    test('failure at $stage preserves complete previous data', () async {
      final store = AtomicDocument(directory.path, 'state.json');
      final old = {
        'stocks': [1],
        'operations': [2],
        'dividends': [3],
      };
      await store.write(old);
      final broken = AtomicDocument(
        directory.path,
        'state.json',
        fault: (point) async {
          if (point == stage) throw const FileSystemException('injected');
        },
      );
      await expectLater(
        broken.write({'stocks': [], 'operations': [], 'dividends': []}),
        throwsA(isA<FileSystemException>()),
      );
      expect(await store.read(), old);
      expect(
        directory.listSync().where((f) => f.path.endsWith('.tmp')),
        isEmpty,
      );
    });
  }

  test(
    'corruption is reported; explicit recovery retains the damaged original',
    () async {
      final store = AtomicDocument(directory.path, 'state.json');
      await store.write({'n': 1});
      await store.write({'n': 2});
      await store.file.writeAsString('{bad');
      await expectLater(store.read(), throwsFormatException);
      expect(await store.file.readAsString(), '{bad');
      await store.restorePrevious();
      expect(await store.read(), {'n': 1});
      expect(
        directory.listSync().where((f) => f.path.contains('.damaged.')),
        hasLength(1),
      );
    },
  );

  test(
    'serialized readers never observe a partial related-data commit',
    () async {
      final a = AtomicDocument(directory.path, 'state.json');
      final b = AtomicDocument(directory.path, 'state.json');
      await a.write({'n': 0});
      await Future.wait(
        List.generate(
          30,
          (i) => (i.isEven ? a : b).locked(() async {
            final state = (await a.read())!;
            await a.write({'n': (state['n'] as int) + 1});
          }),
        ),
      );
      expect(await a.read(), {'n': 30});
    },
  );

  test('different isolates serialize read-modify-write transactions', () async {
    final store = AtomicDocument(directory.path, 'state.json');
    await store.write({'n': 0});
    final path = directory.path;
    await Future.wait(
      List.generate(
        4,
        (_) => Isolate.run(() async {
          final other = AtomicDocument(path, 'state.json');
          for (var i = 0; i < 8; i++) {
            await other.locked(() async {
              final old = (await other.read())!;
              await Future<void>.delayed(const Duration(milliseconds: 2));
              await other.write({'n': (old['n'] as int) + 1});
            });
          }
        }),
      ),
    );
    expect(await store.read(), {'n': 32});
  });

  test('checksum rejects syntactically valid tampering', () async {
    final store = AtomicDocument(directory.path, 'state.json');
    await store.write({'balance': 10});
    final envelope = jsonDecode(await store.file.readAsString()) as Map;
    envelope['payload']['balance'] = 0;
    await store.file.writeAsString(jsonEncode(envelope));
    await expectLater(store.read(), throwsFormatException);
  });
}
