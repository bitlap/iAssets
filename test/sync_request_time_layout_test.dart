import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/sync_recovery_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  late Directory directory, cloud;
  setUpAll(() async {
    directory = await initializeTestStorage();
    cloud = await Directory.systemTemp.createTemp('sync-time-layout-cloud-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('org.bitlap.assets/icloud'),
          (call) async => switch (call.method) {
            'getContainerUrl' => cloud.path,
            'prepareSync' => {'pending': false},
            _ => null,
          },
        );
    await SettingsService.reload();
    await SettingsService.setSyncSettings(true);
    await IcloudStorage.saveStocks([stock()], {}, {});
    await IcloudStorage.saveAssets([]);
    await IcloudStorage.retrySync();
  });
  tearDownAll(() async {
    await directory.delete(recursive: true);
    await cloud.delete(recursive: true);
  });
  testWidgets(
    'sync times use localized dates and fit small, large-text and tablet layouts',
    (tester) async {
      final history = await tester.runAsync(IcloudStorage.syncRequestHistory);
      final original = AppColors.isDark ? Brightness.dark : Brightness.light;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        AppColors.applyBrightness(original);
        L10n.applyLanguage('zh');
      });
      for (final brightness in Brightness.values) {
        AppColors.applyBrightness(brightness);
        for (final language in ['zh', 'zh_Hant', 'en', 'ar']) {
          L10n.applyLanguage(language);
          for (final large in [false, true]) {
            tester.view.physicalSize = large
                ? const Size(1024, 768)
                : const Size(320, 900);
            tester.view.devicePixelRatio = 1;
            tester.platformDispatcher.textScaleFactorTestValue = large ? 1 : 2;
            await tester.pumpWidget(
              MaterialApp(
                key: ValueKey('$brightness/$language/$large'),
                theme: AppTheme.data(brightness),
                home: Directionality(
                  textDirection: L10n.isRtl
                      ? TextDirection.rtl
                      : TextDirection.ltr,
                  child: const SyncRecoveryPage(),
                ),
              ),
            );
            await drainTestStorage(tester, waitForSpinner: true);
            await tester.pump(const Duration(seconds: 1));
            expect(find.text(L10n.t('syncLastSuccess')), findsOneWidget);
            expect(find.text(L10n.t('syncLastAttempt')), findsOneWidget);
            expect(
              find.text(
                AppDateTime.timestamp(history!.completedAt!, seconds: true),
              ),
              findsWidgets,
            );
            final value = find
                .text(
                  AppDateTime.timestamp(history.completedAt!, seconds: true),
                )
                .first;
            final row = find
                .ancestor(of: value, matching: find.byType(Row))
                .first;
            expect(
              L10n.isRtl
                  ? tester.getRect(value).left
                  : tester.getRect(value).right,
              closeTo(
                L10n.isRtl
                    ? tester.getRect(row).left
                    : tester.getRect(row).right,
                .01,
              ),
            );
            expect(
              tester.takeException(),
              isNull,
              reason: '$brightness/$language/$large',
            );
          }
        }
      }
      expect(
        (await tester.runAsync(IcloudStorage.syncRequestHistory))!.completedAt,
        history!.completedAt,
      );
      await tester.runAsync(
        () =>
            File('${directory.path}/iAssetsSync/sync_request_history.json')
                .writeAsString('{damaged'),
      );
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('damaged-history'),
          theme: AppTheme.data(Brightness.light),
          home: const SyncRecoveryPage(),
        ),
      );
      await drainTestStorage(tester, waitForSpinner: true);
      expect(find.text(L10n.t('syncTimeUnavailable')), findsOneWidget);
      expect(find.text('—'), findsNWidgets(2));
      expect(
        (await tester.runAsync(IcloudStorage.loadStockSnapshot))!.stocks,
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await drainTestStorage(tester);
    },
  );
}
