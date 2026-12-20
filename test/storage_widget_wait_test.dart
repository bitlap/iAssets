import 'dart:async';
import 'dart:io';

import 'package:assets/services/serde/storage_transaction.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  testWidgets('等待就绪同时推进文件事务和测试区域的锁释放定时器', (tester) async {
    final directory = await tester.runAsync(
      () => Directory.systemTemp.createTemp('iassets-wait-'),
    );
    addTearDown(() => directory!.delete(recursive: true));
    final release = Completer<void>();
    var locked = false;
    final holding = StorageTransaction.guard(directory!.path, () async {
      locked = true;
      await release.future;
    });
    await waitForTestCondition(tester, () => locked, description: '首次事务取得锁');
    // 此计时器属于 FakeAsync；只等待真实时间而不 pump 时不会释放事务。
    Timer(const Duration(milliseconds: 30), release.complete);
    var saved = false;
    Object? error;
    final writing =
        StorageTransaction.guard(directory.path, () async {
          final file = File('${directory.path}/value.txt');
          await file.writeAsString('complete', flush: true);
          saved = await file.readAsString() == 'complete';
        }).catchError((Object e) {
          error = e;
          saved = true;
        });
    await waitForTestCondition(tester, () => saved, description: '排队文件事务完成');
    expect(error, isNull);
    await holding;
    await writing;
    expect(StorageTransaction.hasPendingWork, isFalse);
  });
}
