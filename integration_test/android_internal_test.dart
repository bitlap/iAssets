import 'dart:io';

import 'package:assets/main.dart' as app;
import 'package:assets/services/deposit_reminders.dart';
import 'package:assets/services/pro_service.dart';
import 'package:assets/services/platform/internal_store_backend.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'internal APK grants test Pro without a store and shows its banner',
    (tester) async {
      expect(Platform.isAndroid, isTrue);
      expect(appFlavor, 'internal');
      expect(
        await InternalStoreBackend.channel.invokeMethod<bool>('internalPro'),
        isTrue,
      );
      final pro = ProService.instance;
      await pro.initialize();
      expect(pro.kind, 'internal');
      expect(pro.isPro, isTrue);
      expect(pro.canPurchase, isFalse);
      expect(pro.access.canAddStock(999), isTrue);
      expect(pro.products, isEmpty);
      expect(await pro.purchase(ProService.lifetime), 'unavailable');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(DepositReminders.channel, (call) async {
            if (call.method == 'read') {
              return (ReminderSettings()..enabled = false).encode();
            }
            return false;
          });
      app.main();
      for (
        var i = 0;
        i < 30 && find.byType(app.MyApp).evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.byType(app.MyApp), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(Banner), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
