import 'dart:convert';
import 'dart:io';

import 'package:assets/services/serde/atomic_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final stage in ['afterTemporaryWrite', 'beforeCommit', 'afterCommit']) {
    test(
      'SIGKILL $stage leaves a complete old or new aggregate and releases the lock',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'atomic-crash-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final document = AtomicDocument(directory.path, 'aggregate.json');
        await document.write({'stocks': 1, 'operations': 1, 'dividends': 1});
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
          'test/support/atomic_crash_worker.dart',
          directory.path,
          stage,
        ]);
        final stderr = worker.stderr.transform(utf8.decoder).join();
        try {
          await worker.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter())
              .firstWhere((line) => line == 'READY')
              .timeout(const Duration(seconds: 20));
          expect(worker.kill(ProcessSignal.sigkill), isTrue);
          await worker.exitCode;
          final expected = stage == 'afterCommit' ? 2 : 1;
          expect(
            await document
                .locked(document.read)
                .timeout(const Duration(seconds: 5)),
            {'stocks': expected, 'operations': expected, 'dividends': expected},
          );
        } finally {
          worker.kill(ProcessSignal.sigkill);
          await worker.exitCode;
          expect(await stderr, isEmpty);
        }
      },
    );
  }
}
