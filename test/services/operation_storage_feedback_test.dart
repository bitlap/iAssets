import 'dart:convert';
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
      final blocked = Directory('${cloud.path}/stocks.json');
      await blocked.create();
      await IcloudStorage.saveStocks([stock(symbol: 'SAFE')], null, null);
      expect(IcloudStorage.pendingCloudError, isA<FileSystemException>());
      final stored =
          jsonDecode(await File('${local.path}/stocks.json').readAsString())
              as List;
      expect(stored.single['symbol'], 'SAFE');
      await blocked.delete();
      await IcloudStorage.saveStocks([stock(symbol: 'SAFE')], null, null);
      expect(IcloudStorage.pendingCloudError, isNull);
      expect(
        jsonDecode(await File('${cloud.path}/stocks.json').readAsString()),
        stored,
      );
    },
  );

  test(
    'a local write failure is propagated instead of reporting a successful save',
    () async {
      final file = File('${local.path}/stocks.json');
      await file.delete();
      await Directory(file.path).create();
      await expectLater(
        IcloudStorage.saveStocks([stock(symbol: 'FAIL')], null, null),
        throwsA(isA<FileSystemException>()),
      );
      // 成功保存过的云端文件不能被失败的本地操作覆盖。
      final stored =
          jsonDecode(await File('${cloud.path}/stocks.json').readAsString())
              as List;
      expect(stored.single['symbol'], 'SAFE');
    },
  );
}
