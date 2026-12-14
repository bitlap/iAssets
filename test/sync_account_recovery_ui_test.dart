import 'dart:io';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/sync_recovery_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/core_fixtures.dart';

void main() {
  testWidgets(
    'account switch action requires confirmation in light and dark themes',
    (tester) async {
      late Directory local, cloud;
      await tester.runAsync(() async {
        local = await initializeTestStorage();
        cloud = await Directory.systemTemp.createTemp('account-ui-');
        final old = await Directory('${cloud.path}/old').create();
        final next = await Directory('${cloud.path}/next').create();
        var current = old.path;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('org.bitlap.assets/icloud'),
              (call) async => switch (call.method) {
                'getContainerUrl' => current,
                'prepareSync' => {'pending': false},
                _ => null,
              },
            );
        await SettingsService.reload();
        await SettingsService.setSyncSettings(true);
        await IcloudStorage.retrySync();
        current = next.path;
        try {
          await IcloudStorage.retrySync();
        } on PlatformException catch (_) {}
      });
      addTearDown(() async {
        await local.delete(recursive: true);
        await cloud.delete(recursive: true);
        L10n.applyLanguage('zh');
      });
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      L10n.applyLanguage('en');
      for (final brightness in Brightness.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: const SyncRecoveryPage(),
          ),
        );
        await drainTestStorage(tester, waitForSpinner: true);
        expect(find.text(L10n.t('syncAccountChanged')), findsOneWidget);
        final action = find.text(L10n.t('syncUseAccount'));
        await tester.ensureVisible(action);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(find.text(L10n.t('syncAccountMergeWarning')), findsOneWidget);
        expect(IcloudStorage.accountChangePending, isTrue);
        await tester.tap(find.text(L10n.t('btnCancel')));
        await tester.pumpAndSettle();
        expect(IcloudStorage.accountChangePending, isTrue);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
      await drainTestStorage(tester);
    },
  );
}
