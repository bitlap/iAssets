import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/settings_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  late Directory directory;
  setUpAll(() async {
    directory = await initializeTestStorage();
    await SettingsService.reload();
    await SettingsService.setSyncSettings(false);
  });
  tearDownAll(() => directory.delete(recursive: true));
  testWidgets('深浅主题下同步恢复入口随开关显示，重新进入仍隐藏', (tester) async {
    for (final brightness in Brightness.values) {
      L10n.applyLanguage('zh');
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      AppColors.applyBrightness(brightness);
      addTearDown(() => AppColors.applyBrightness(previous));
      Future<void> mount(int revision) async {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(revision),
            theme: AppTheme.data(brightness),
            home: SettingsPage(
              currentCurrency: 'USD',
              onCurrencyChanged: (_) {},
              onSortChanged: (_) {},
              onSortDirectionChanged: (_) {},
            ),
          ),
        );
        await drainTestStorage(tester);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text(L10n.t('syncSettingsLabel')),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
      }

      await mount(0);
      expect(find.text(L10n.t('syncRecovery')), findsNothing);
      final scope = find.text(L10n.t('syncScope'));
      final privacy = find.textContaining(L10n.t('syncPrivacyNote'));
      expect(privacy, findsNothing);
      final hintSize = tester.getSize(scope);
      await tester.ensureVisible(scope);
      await tester.pumpAndSettle();
      await tester.tap(scope);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(await tester.runAsync(SettingsService.getSyncSettings), isFalse);
      final group = find
          .ancestor(
            of: find.text(L10n.t('syncSettingsLabel')),
            matching: find.byType(Container),
          )
          .first;
      final toggle = find.descendant(of: group, matching: find.byType(Switch));
      for (final enabled in [true, false]) {
        await tester.ensureVisible(toggle);
        await tester.pumpAndSettle();
        await tester.tap(toggle);
        await drainTestStorage(tester);
        await tester.pumpAndSettle();
        expect(await tester.runAsync(SettingsService.getSyncSettings), enabled);
        expect(scope, findsOneWidget);
        expect(tester.getSize(scope), hintSize);
        expect(privacy, findsNothing);
        expect(
          find.text(L10n.t('syncRecovery')),
          enabled ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
      await mount(1);
      expect(tester.getSize(scope), hintSize);
      expect(find.text(L10n.t('syncRecovery')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await drainTestStorage(tester);
    }
  });
}
