import 'dart:io';
import 'dart:async';

import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/serde/reliable_stock_store.dart';
import 'package:assets/services/serde/sync_account_binding.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'binding remains on the original account until explicit acceptance',
    () async {
      final dir = await Directory.systemTemp.createTemp('sync-binding-');
      addTearDown(() => dir.delete(recursive: true));
      final binding = SyncAccountBinding(dir.path);
      expect(await binding.checkOrBind('first'), isTrue);
      expect(await binding.checkOrBind('second'), isFalse);
      expect(await SyncAccountBinding(dir.path).checkOrBind('first'), isTrue);
      await binding.accept('second');
      expect(await binding.checkOrBind('second'), isTrue);
      expect(await binding.checkOrBind('first'), isFalse);
    },
  );
  test(
    'container change pauses sync, keeps local data and requires confirmation',
    () async {
      final dir = await initializeTestStorage();
      final root = await Directory.systemTemp.createTemp('sync-accounts-');
      addTearDown(() async {
        await dir.delete(recursive: true);
        await root.delete(recursive: true);
      });
      final old = await Directory('${root.path}/old').create(),
          next = await Directory('${root.path}/next').create();
      var cloud = old.path;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('org.bitlap.assets/icloud'),
            (call) async => switch (call.method) {
              'getContainerUrl' => cloud,
              'prepareSync' => {'pending': false},
              _ => null,
            },
          );
      await SettingsService.reload();
      await SettingsService.setSyncSettings(true);
      await IcloudStorage.saveStocks([stock(symbol: 'OLD-ACCOUNT')], {}, {});
      await IcloudStorage.retrySync();
      expect(IcloudStorage.accountChangePending, isFalse);
      cloud = next.path;
      await expectLater(
        IcloudStorage.retrySync(),
        throwsA(
          isA<PlatformException>().having(
            (e) => e.code,
            'code',
            'cloud_account_changed',
          ),
        ),
      );
      expect(IcloudStorage.accountChangePending, isTrue);
      expect(
        (await IcloudStorage.loadStocks()).$1.single.symbol,
        'OLD-ACCOUNT',
      );
      expect(next.listSync(), isEmpty);
      await IcloudStorage.saveStocks([stock(symbol: 'LOCAL-EDIT')], {}, {});
      expect(next.listSync(), isEmpty);
      await IcloudStorage.confirmCurrentAccount();
      expect(IcloudStorage.accountChangePending, isFalse);
      final peerDir = await Directory('${root.path}/peer').create();
      final peer = ReliableStockStore(peerDir.path, cloudDirectory: next.path);
      expect((await peer.read()).stocks.single.symbol, 'LOCAL-EDIT');
      final replicas = Directory('${next.path}/stock_state.json.replicas');
      Future<Map<String, String>> contents() async => {
        for (final file in replicas.listSync().whereType<File>())
          file.path: await file.readAsString(),
      };
      final cloudBefore = await contents();
      await IcloudStorage.importAtomically(() async {
        await IcloudStorage.saveStocks([stock(symbol: 'IMPORTED')], {}, {});
        expect(
          await contents(),
          cloudBefore,
          reason: 'No partial import is published',
        );
      });
      expect(await contents(), cloudBefore);
      await IcloudStorage.retrySync();
      expect((await peer.read()).stocks.single.symbol, 'IMPORTED');
      // Restarting the binding check accepts only the explicitly selected account.
      await IcloudStorage.retrySync();
      expect(IcloudStorage.accountChangePending, isFalse);
      // An in-flight request does not substitute for the post-import request.
      final entered = Completer<void>(), release = Completer<void>();
      var attempts = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('org.bitlap.assets/icloud'),
            (call) async {
              if (call.method == 'getContainerUrl') {
                attempts++;
                if (attempts == 1) {
                  entered.complete();
                  await release.future;
                }
                return next.path;
              }
              return call.method == 'prepareSync' ? {'pending': false} : null;
            },
          );
      final running = IcloudStorage.retrySync();
      await entered.future;
      final afterImport = IcloudStorage.syncAfterImport();
      release.complete();
      await running;
      await afterImport;
      expect(attempts, 2);
    },
  );
}
