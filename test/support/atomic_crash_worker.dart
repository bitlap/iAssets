import 'dart:async';
import 'dart:io';

import 'package:assets/services/serde/atomic_document.dart';

Future<void> main(List<String> args) async {
  Future<void> pause() async {
    stdout.writeln('READY');
    await stdout.flush();
    await Completer<void>().future;
  }

  final document = AtomicDocument(
    args[0],
    'aggregate.json',
    fault: (stage) async {
      if (stage == args[1]) await pause();
    },
  );
  await document.locked(() async {
    await document.write({'stocks': 2, 'operations': 2, 'dividends': 2});
    if (args[1] == 'afterCommit') await pause();
  });
}
