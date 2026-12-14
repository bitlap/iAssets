import 'package:assets/services/serde/atomic_document.dart';
import 'package:assets/services/serde/stock_snapshot.dart';
import 'package:assets/services/serde/replicated_document.dart';
import 'dart:io';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory local, cloud;
  setUpAll(() async {
    local = await initializeTestStorage();
    cloud = await Directory.systemTemp.createTemp('iassets-cloud-feedback-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('org.bitlap.assets/icloud'),
          (_) async => cloud.path,
        );
    await SettingsService.setSyncSettings(true);
  });
  tearDownAll(() async {
    await local.delete(recursive: true);
    await cloud.delete(recursive: true);
  });

  test(
    'local commit survives a cloud write failure and retry clears the pending status',
    () async {
      final blocked = File('${cloud.path}/stock_state.json.replicas');
      await blocked.writeAsString('blocked');
      await IcloudStorage.saveStocks([stock(symbol: 'SAFE')], null, null);
      expect(IcloudStorage.pendingCloudError, isA<FileSystemException>());
      expect((await IcloudStorage.loadStocks()).$1.single.symbol, 'SAFE');
      await blocked.delete();
      await IcloudStorage.saveStocks([stock(symbol: 'SAFE')], null, null);
      expect(IcloudStorage.pendingCloudError, isNull);
      final replica = Directory(
        '${cloud.path}/stock_state.json.replicas',
      ).listSync().whereType<File>().single;
      final json = AtomicDocument(
        cloud.path,
        'stock_state.json',
      ).decode(await replica.readAsString());
      expect(
        StockSnapshot.fromEntities(
          ReplicatedDocument.fromJson(json).visible,
        ).stocks.single.symbol,
        'SAFE',
      );
      expect(
        await File('${cloud.path}/stocks.json').exists(),
        isFalse,
        reason: 'Only account-checked replicas are published',
      );
    },
  );

  test(
    'a local write failure is propagated instead of reporting a successful save',
    () async {
      final replica = Directory(
        '${cloud.path}/stock_state.json.replicas',
      ).listSync().whereType<File>().single;
      final before = await replica.readAsString();
      final file = File('${local.path}/stocks.json');
      await file.delete();
      await Directory(file.path).create();
      await expectLater(
        IcloudStorage.saveStocks([stock(symbol: 'FAIL')], null, null),
        throwsA(isA<FileSystemException>()),
      );
      // 成功保存过的云端文件不能被失败的本地操作覆盖。
      expect(await replica.readAsString(), before);
    },
  );
}
