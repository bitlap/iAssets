import 'dart:async';
import 'dart:io';
import 'package:assets/services/serde/storage_transaction.dart';

Future<void> main(List<String> args) async {
  await StorageTransaction.importAtomically(
    args[0],
    ['stock_state.json', 'asset_state.json'],
    () async {
      await File(
        '${args[0]}/stock_state.json',
      ).writeAsString('after', flush: true);
      await File(
        '${args[0]}/asset_state.json',
      ).writeAsString('after', flush: true);
    },
    fault: (phase) async {
      if (phase == args[1]) {
        stdout.writeln('READY');
        await Completer<void>().future;
      }
    },
  );
}
