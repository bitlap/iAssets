import 'package:assets/models/settings/open_source_lib.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';

import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/config/app_config.dart';
import 'package:assets/widgets/common/app_number_field.dart';
import 'package:assets/widgets/settings_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  setUpAll(() async => directory = await initializeTestStorage());
  tearDownAll(() => directory.deleteSync(recursive: true));
  tearDown(() => L10n.applyLanguage(L10n.langZh));

  for (final brightness in Brightness.values) {
    testWidgets('设置说明弹窗关闭按钮统一蓝底白字及高度：$brightness', (tester) async {
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      AppColors.applyBrightness(brightness);
      addTearDown(() => AppColors.applyBrightness(previous));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: SettingsPage(
            currentCurrency: 'USD',
            onCurrencyChanged: (_) {},
            onSortChanged: (_) {},
            onSortDirectionChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in [
        SettingsConfig.feedbackLabel,
        SettingsConfig.openSourceLabel,
      ]) {
        final scroll = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.text(label),
          300,
          scrollable: scroll,
        );
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        if (label == SettingsConfig.openSourceLabel) {
          final libs = tester.getRect(
            find.text(SettingsConfig.licenseSectionLibs),
          );
          final sources = tester.getRect(
            find.text(SettingsConfig.licenseSectionData),
          );
          expect(libs.left, sources.left);
          expect(libs.right, sources.right);
          final names = [
            openSourceLibs.first,
            openSourceLibs.last,
            dataSources.first,
          ];
          for (final item in names) {
            final name = find.descendant(
              of: find.byType(Dialog),
              matching: find.text(item.name),
            );
            expect(tester.getTopLeft(name).dx, closeTo(libs.left + 12.5, 1));
          }
        }
        final text = find.text(AppConfig.btnClose).last;
        final action = find
            .ancestor(of: text, matching: find.byType(FilledButton))
            .first;
        final button = tester.widget<FilledButton>(action);
        expect(
          button.style!.backgroundColor!.resolve({}),
          AppColors.primaryButton,
          reason: label,
        );
        expect(button.style!.foregroundColor!.resolve({}), AppColors.onAccent);
        expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
        await tester.tap(text);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: label);
      }
    });
  }

  testWidgets('横屏大字时许可说明可滚动，关闭按钮不被正文挤出', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 320);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(2)),
          child: child!,
        ),
        home: SettingsPage(
          currentCurrency: 'USD',
          onCurrencyChanged: (_) {},
          onSortChanged: (_) {},
          onSortDirectionChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final entry = find.text(SettingsConfig.openSourceLabel);
    await tester.scrollUntilVisible(
      entry,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();
    final close = find.text(AppConfig.btnClose).last;
    final title = find.text(SettingsConfig.openSourceTitle).last;
    expect(close.hitTestable(), findsOneWidget);
    final y = tester.getTopLeft(close).dy;
    await tester.drag(title, const Offset(0, -140));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(close).dy, y);
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final outcome in ['success', 'false', 'exception']) {
    testWidgets('设置评分直接打开 App Store 评价页：$outcome', (tester) async {
      const launcher = MethodChannel('plugins.flutter.io/url_launcher');
      const review = MethodChannel('org.bitlap.assets/review');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      var automaticRequests = 0;
      messenger.setMockMethodCallHandler(launcher, (call) async {
        calls.add(call);
        if (outcome == 'exception') {
          throw PlatformException(code: 'unavailable');
        }
        return outcome == 'success';
      });
      messenger.setMockMethodCallHandler(review, (call) async {
        automaticRequests++;
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(launcher, null);
        messenger.setMockMethodCallHandler(review, null);
      });
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsPage(
            currentCurrency: 'USD',
            onCurrencyChanged: (_) {},
            onSortChanged: (_) {},
            onSortDirectionChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final entry = find.text(SettingsConfig.rateAppLabel);
      await tester.scrollUntilVisible(
        entry,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(calls.single.method, 'launch');
      expect(
        calls.single.arguments['url'],
        'https://apps.apple.com/app/id6790114856?action=write-review',
      );
      expect(calls.single.arguments['useSafariVC'], isFalse);
      expect(
        find.text(L10n.t('proLinkError')),
        outcome == 'success' ? findsNothing : findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 4));
      expect(automaticRequests, 0);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('settings remain readable at 320px in all languages', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final language in [...L10n.languages.keys, 'zh_HK']) {
      if (language == 'zh_HK') {
        final device = L10n.deviceLocale;
        addTearDown(() => L10n.deviceLocale = device);
        L10n.deviceLocale = const Locale('zh', 'HK');
        L10n.applyLanguage(L10n.langSystem);
        expect(L10n.isHongKong, isTrue);
      } else {
        L10n.applyLanguage(language);
      }
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(language),
          locale: L10n.currentLocale,
          supportedLocales: L10n.supportedLocales,
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: SettingsPage(
            currentCurrency: 'USD',
            onCurrencyChanged: (_) {},
            onSortChanged: (_) {},
            onSortDirectionChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: language);
      for (var scroll = 0; scroll < 4; scroll++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: language);
      }
      expect(
        find.text(L10n.t('rateAppLabel')),
        findsOneWidget,
        reason: language,
      );
      final syncLabel = find.text(SettingsConfig.syncSettingsLabel);
      final syncHint = find.text(SettingsConfig.syncScope);
      expect(syncHint, findsOneWidget, reason: language);
      expect(
        tester.getTopLeft(syncHint).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(syncLabel).dy),
        reason: language,
      );
      expect(find.byIcon(Icons.help_outline), findsNothing);
      for (final key in ['sectionFee', 'sortLabel', 'feedbackLabel']) {
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .jumpTo(0);
        await tester.pumpAndSettle();
        final header = find.text(L10n.t(key));
        await tester.scrollUntilVisible(
          header,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(header);
        await tester.pumpAndSettle();
        if (key == 'sectionFee') {
          final summary = SettingsConfig.feeSummary;
          expect(summary, isNotEmpty, reason: language);
          final hint = find.text(summary);
          expect(hint, findsOneWidget, reason: language);
          expect(
            tester.getTopLeft(hint).dy,
            greaterThanOrEqualTo(tester.getBottomLeft(header).dy),
            reason: language,
          );
          expect(find.byIcon(Icons.help_outline), findsNothing);
        }
        await tester.tap(header);
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: '$language/$key expanded',
        );
        if (key == 'feedbackLabel') {
          expect(find.text(AppConfig.repositoryUrl), findsOneWidget);
          Navigator.of(tester.element(find.text(AppConfig.repositoryUrl)))
              .pop();
        } else {
          if (key == 'sectionFee') {
            expect(find.byType(AppNumberField), findsOneWidget);
          } else {
            expect(find.text(L10n.t('sortByProfit')), findsNothing);
            expect(find.byType(ChoiceChip), findsNWidgets(2));
            final ascending = find.widgetWithText(
              ChoiceChip,
              L10n.t('sortAscending'),
            );
            final descending = find.widgetWithText(
              ChoiceChip,
              L10n.t('sortDescending'),
            );
            final target = tester.widget<ChoiceChip>(ascending).selected
                ? descending
                : ascending;
            await tester.ensureVisible(target);
            await tester.pumpAndSettle();
            await tester.tap(target);
            await tester.pumpAndSettle();
            expect(tester.widget<ChoiceChip>(target).selected, isTrue);
          }
          await tester.ensureVisible(header);
          await tester.pumpAndSettle();
          await tester.tap(header);
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$language/$key');
      }
    }
  });
}
