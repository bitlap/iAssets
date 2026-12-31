import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/pro_service.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/pro/pro_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting());
  late DateTime now;
  late Map<String, Object?> status;
  late ProService service;
  var disposed = false;
  setUp(() {
    disposed = false;
    now = DateTime.utc(2026, 12, 20);
    L10n.applyLanguage('en');
    service = ProService(
      legacyCutoffDate: '2026-11-09T16:00:00Z',
      clock: () => now,
    );
    status = {
      'kind': 'free',
      'legacyVerified': true,
      'products': [
        {
          'id': ProService.monthly,
          'price': r'US$1.99',
          'trialMonths': 1,
          'trialPrice': r'US$0.00',
        },
        {'id': ProService.yearly, 'price': r'US$19.99'},
        {'id': ProService.lifetime, 'price': r'US$39.99'},
      ],
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          ProService.channel,
          (call) async => call.method == 'status' ? status : 'cancelled',
        );
  });
  tearDown(() {
    if (!disposed) service.dispose();
    L10n.applyLanguage('zh');
    AppColors.applyBrightness(Brightness.light);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ProService.channel, null);
  });
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    service.dispose();
    disposed = true;
  }

  Finder plan(String id) => find.byKey(ValueKey('pro-plan-$id'));
  Future<void> open(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    AppColors.applyBrightness(brightness);
    await tester.pumpWidget(
      MaterialApp(
        key: ValueKey('${L10n.currentLang}/$brightness/$textScale'),
        theme: AppTheme.data(brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        locale: L10n.currentLocale,
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: ProPage(service: service),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'eligible trial CTA includes recurring charge and disappears when eligibility changes',
    (tester) async {
      await open(tester);
      await tester.scrollUntilVisible(plan(ProService.monthly), 220);
      await tester.tap(plan(ProService.monthly));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('proStartTrial')), findsOneWidget);
      expect(
        find.text(L10n.t('proTrialBilling').replaceAll('{price}', r'US$1.99')),
        findsNWidgets(2),
      );
      final monthly = (status['products'] as List).first as Map;
      monthly.remove('trialMonths');
      monthly.remove('trialPrice');
      await service.refresh();
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('proStartTrial')), findsNothing);
      expect(find.text(L10n.t('proSubscribe')), findsOneWidget);
      expect(service.isPro, isFalse);
      await close(tester);
    },
  );

  testWidgets('eligible trial is the initial CTA and purchases monthly', (
    tester,
  ) async {
    final purchased = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ProService.channel, (call) async {
          if (call.method == 'status') return status;
          if (call.method == 'purchase') {
            purchased.add((call.arguments as Map)['id'] as String);
            return 'cancelled';
          }
          return null;
        });
    await open(tester);
    expect(find.text(L10n.t('proStartTrial')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pro-purchase')));
    await tester.pumpAndSettle();
    expect(purchased, [ProService.monthly]);
    await close(tester);
  });

  testWidgets('manual plan selection survives trial eligibility refresh', (
    tester,
  ) async {
    await open(tester);
    await tester.scrollUntilVisible(plan(ProService.yearly), 200);
    await tester.ensureVisible(plan(ProService.yearly));
    await tester.pumpAndSettle();
    await tester.tap(plan(ProService.yearly));
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('proStartTrial')), findsNothing);
    final monthly = (status['products'] as List).first as Map;
    monthly.remove('trialMonths');
    monthly.remove('trialPrice');
    await service.refresh();
    await tester.pumpAndSettle();
    monthly['trialMonths'] = 1;
    monthly['trialPrice'] = r'US$0.00';
    await service.refresh();
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('proStartTrial')), findsNothing);
    final bar = find.ancestor(
      of: find.byKey(const ValueKey('pro-purchase')),
      matching: find.byType(SafeArea),
    );
    expect(
      find.descendant(of: bar, matching: find.textContaining(r'US$19.99')),
      findsOneWidget,
    );
    await close(tester);
  });

  testWidgets('failed restore removes cached trial and disables checkout', (
    tester,
  ) async {
    await open(tester);
    await tester.scrollUntilVisible(plan(ProService.monthly), 220);
    await tester.tap(plan(ProService.monthly));
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('proStartTrial')), findsOneWidget);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ProService.channel, (call) async {
          if (call.method == 'restore') {
            throw PlatformException(code: 'offline');
          }
          return call.method == 'status' ? status : 'cancelled';
        });
    await tester.tap(find.text(L10n.t('proRestoreShort')).first);
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('proStartTrial')), findsNothing);
    expect(find.text(L10n.t('proFreeTrialMonth')), findsNothing);
    final checkout = find.byKey(const ValueKey('pro-purchase'));
    expect(tester.widget<FilledButton>(checkout).onPressed, isNull);
    expect(service.isPro, isFalse);
    await close(tester);
  });

  for (final renews in [true, false]) {
    testWidgets(
      'active membership distinguishes renewal from access expiry: $renews',
      (tester) async {
        final expiry = DateTime.utc(2027, 1, 20);
        status['kind'] = 'subscription';
        status['expiresAt'] = expiry.toIso8601String();
        status['willAutoRenew'] = renews;
        await open(tester);
        expect(
          find.textContaining(
            L10n.t(renews ? 'proRenewsAt' : 'proAccessUntil')
                .replaceAll('{date}', AppDateTime.timestamp(expiry)),
          ),
          findsOneWidget,
        );
        expect(find.text(L10n.t('proStartTrial')), findsNothing);
        await close(tester);
      },
    );
  }

  testWidgets('purchase layout fits all locales, themes and text scales', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final width in [320.0, 1024.0]) {
      tester.view.physicalSize = Size(width, width < 600 ? 900 : 1100);
      for (final brightness in Brightness.values) {
        for (final textScale in [1.0, 1.5]) {
          for (final lang in L10n.languages.keys) {
            final scenario = '$lang/$width/$brightness/$textScale';
            L10n.applyLanguage(lang);
            await open(tester, brightness: brightness, textScale: textScale);
            for (final id in ProService.productIds) {
              await tester.scrollUntilVisible(plan(id), 200);
              await tester.ensureVisible(plan(id));
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull, reason: '$scenario/$id');
              expect(
                find.descendant(
                  of: plan(id),
                  matching: find.text(
                    L10n.t(switch (id) {
                      ProService.monthly => 'proMonthlyName',
                      ProService.yearly => 'proYearlyName',
                      _ => 'proLifetimeName',
                    }),
                  ),
                ),
                findsOneWidget,
              );
              expect(
                find.descendant(
                  of: plan(id),
                  matching: find.textContaining('{'),
                ),
                findsNothing,
              );
            }
            for (final key in [
              'proBenefitUnlimited',
              'proBenefitCategories',
              'proBenefitRecords',
              'proBenefitCrypto',
              'proBenefitBackup',
              'proBenefitCustom',
              'assetForecast',
              'forecastReview',
              'proFreeLimits',
              'proDataStorage',
            ]) {
              final label = find.text(L10n.t(key));
              await tester.scrollUntilVisible(label, 200);
              await tester.ensureVisible(label);
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull, reason: '$scenario/$key');
              expect(label, findsOneWidget);
            }
            await tester.pumpWidget(const SizedBox());
          }
        }
      }
    }
    await close(tester);
  });
}
