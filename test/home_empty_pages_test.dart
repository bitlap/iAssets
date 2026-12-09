import 'dart:io';

import 'package:assets/services/crypto/crypto_store.dart';
import 'package:assets/widgets/asset/assets_page.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/empty_state_widget.dart';
import 'package:assets/widgets/crypto/crypto_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'crypto/crypto_store_test.dart' as fixtures;
import 'support/core_fixtures.dart';
import 'support/pro_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async {
    storage = await initializeTestStorage();
    await setTestPro();
  });
  tearDownAll(() => storage.deleteSync(recursive: true));

  for (final assets in [false, true]) {
    testWidgets('${assets ? '资产' : '数字币'}实际页面空状态整体居中', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final store = CryptoStore(
        reader: fixtures.FakeReader(fixtures.sample(DateTime.now())),
        persistence: fixtures.MemoryPersistence(),
      );
      addTearDown(store.dispose);
      for (final brightness in Brightness.values) {
        for (final (width, scale) in [
          (390.0, 1.0),
          (320.0, 2.0),
          (768.0, 2.0),
        ]) {
          tester.view.physicalSize = Size(width, 1200);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await tester.pumpWidget(
            MaterialApp(
              key: UniqueKey(),
              theme: AppTheme.data(brightness),
              home: Scaffold(
                body: assets
                    ? const AssetsPage(stockTotalValue: 0, currency: 'USD')
                    : CryptoPage(
                        store: store,
                        currency: 'USD',
                        onCurrencyChanged: (_) {},
                      ),
              ),
            ),
          );
          for (var i = 0; i < 100; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
            if (find.byType(EmptyStateWidget).evaluate().isNotEmpty) break;
          }
          expect(find.byType(EmptyStateWidget), findsOneWidget);
          final row = find.descendant(
            of: find.byType(EmptyStateWidget),
            matching: find.byType(Row),
          );
          expect(tester.getRect(row).center.dx, closeTo(width / 2, .01));
          expect(tester.takeException(), isNull);
        }
      }
    });
  }
}
