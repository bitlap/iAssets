import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/pro_service.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/widgets/common/app_theme.dart';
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
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ProService.channel, null);
  });
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    service.dispose();
    disposed = true;
  }

  Finder plan(String id) => find.byKey(ValueKey('pro-plan-$id'));
  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        key: ValueKey(L10n.currentLang),
        theme: AppTheme.data(Brightness.light),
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

  testWidgets('trial disclosures fit all languages on phone and iPad', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final width in [320.0, 1024.0]) {
      tester.view.physicalSize = Size(width, 1100);
      for (final lang in L10n.languages.keys) {
        L10n.applyLanguage(lang);
        await open(tester);
        for (final id in ProService.productIds) {
          await tester.scrollUntilVisible(plan(id), 200);
          await tester.ensureVisible(plan(id));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$lang/$width/$id');
          expect(
            find.descendant(of: plan(id), matching: find.textContaining('{')),
            findsNothing,
          );
        }
        await tester.pumpWidget(const SizedBox());
      }
    }
    await close(tester);
  });
}
