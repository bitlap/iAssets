import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assets/services/serde/storage_transaction.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  setUp(
    () async => root = await Directory.systemTemp.createTemp('import-atomic-'),
  );
  tearDown(() => root.delete(recursive: true));
  test(
    'failure restores all existing files and deletes newly created scopes',
    () async {
      final stock = File('${root.path}/stock_state.json');
      final asset = File('${root.path}/asset_state.json');
      await stock.writeAsString('before');
      await expectLater(
        StorageTransaction.importAtomically(
          root.path,
          ['stock_state.json', 'asset_state.json'],
          () async {
            expect(StorageTransaction.importing, isTrue);
            await stock.writeAsString('after');
            await asset.writeAsString('new');
            throw StateError('late import failure');
          },
        ),
        throwsStateError,
      );
      expect(await stock.readAsString(), 'before');
      expect(await asset.exists(), isFalse);
      expect(
        await File('${root.path}/$importTransactionFile').exists(),
        isFalse,
      );
      expect(StorageTransaction.importing, isFalse);
    },
  );
  test('concurrent reader sees only the fully committed transaction', () async {
    final entered = Completer<void>(), release = Completer<void>();
    final stock = File('${root.path}/stock_state.json'),
        asset = File('${root.path}/asset_state.json');
    final importing = StorageTransaction.importAtomically(
      root.path,
      ['stock_state.json', 'asset_state.json'],
      () async {
        await stock.writeAsString('after');
        entered.complete();
        await release.future;
        await asset.writeAsString('after');
      },
    );
    await entered.future;
    var read = false;
    final reader = StorageTransaction.guard(root.path, () async {
      read = true;
      expect(await stock.readAsString(), 'after');
      expect(await asset.readAsString(), 'after');
    });
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(read, isFalse);
    release.complete();
    await importing;
    await reader;
  });
  for (final phase in ['prepared', 'beforeCommit']) {
    test(
      'process interruption at $phase rolls back before the next read',
      () async {
        await File('${root.path}/stock_state.json').writeAsString('before');
        final config = File('.dart_tool/package_config.json').absolute;
        final packages =
            (jsonDecode(await config.readAsString()) as Map)['packages']
                as List;
        final flutter = packages.cast<Map>().singleWhere(
          (p) => p['name'] == 'flutter',
        );
        final sdk = Directory.fromUri(
          config.uri.resolve(flutter['rootUri'] as String),
        ).parent.parent.path;
        final worker = await Process.start('$sdk/bin/cache/dart-sdk/bin/dart', [
          '--packages=.dart_tool/package_config.json',
          'test/support/import_crash_worker.dart',
          root.path,
          phase,
        ]);
        final errors = worker.stderr.transform(utf8.decoder).join();
        try {
          await worker.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter())
              .firstWhere((line) => line == 'READY')
              .timeout(const Duration(seconds: 20));
          expect(worker.kill(ProcessSignal.sigkill), isTrue);
          await worker.exitCode;
          await StorageTransaction.guard(root.path, () async {
            expect(
              await File('${root.path}/stock_state.json').readAsString(),
              'before',
            );
            expect(
              await File('${root.path}/asset_state.json').exists(),
              isFalse,
            );
          }).timeout(const Duration(seconds: 5));
        } finally {
          worker.kill(ProcessSignal.sigkill);
          await worker.exitCode;
          expect(await errors, isEmpty);
        }
      },
    );
  }
}
