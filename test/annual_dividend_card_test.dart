import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/utils/annual_dividend_contribution.dart';
import 'package:assets/utils/annual_income.dart';
import 'package:assets/widgets/analysis/annual_dividend_card.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/core_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  tearDown(() {
    L10n.applyLanguage('zh');
    PrivacyService.instance.hideAmounts.value = false;
  });
  testWidgets('31语言贡献卡片适配窄屏大字，账户汇总可展开且不重复流水', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 2200);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final a = stock(custom: true).openIn('FUTU'),
        b = stock(custom: true).openIn('IBKR');
    final entries = [
      (a, dividend(date: DateTime(2026, 1, 1)).copyWith(receivedAmount: 50)),
      (b, dividend(date: DateTime(2026, 3, 1)).copyWith(receivedAmount: 70)),
      (a, dividend(date: DateTime(2025, 1, 1)).copyWith(receivedAmount: 100)),
    ];
    final c = AnnualDividendContribution.from(
      records: entries,
      stats: AnnualIncome(
        year: 2026,
        today: DateTime(2026, 12, 20),
        currency: 'USD',
      ),
      month: null,
      denominator: (amount: 240, missing: 0, counted: 3),
    ).single;
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      for (final mode in Brightness.values) {
        AppColors.applyBrightness(mode);
        var opened = false;
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpWidget(
          MaterialApp(
            locale: L10n.currentLocale,
            supportedLocales: L10n.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: AppTheme.data(mode),
            home: Scaffold(
              body: SingleChildScrollView(
                child: AnnualDividendCard(
                  contribution: c,
                  currency: 'USD',
                  onViewRecords: () => opened = true,
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text(L10n.t('incomeShare')), findsOneWidget);
        await t.tap(find.byType(InkWell).first);
        await t.pumpAndSettle();
        expect(find.text(L10n.t('priorPeriod')), findsOneWidget);
        expect(find.text(L10n.t('analysisAfterTaxReceived')), findsNothing);
        final link = find.byKey(const ValueKey('annual-view-dividend-records'));
        await t.ensureVisible(link);
        await t.tap(link);
        expect(opened, isTrue);
        PrivacyService.instance.hideAmounts.value = true;
        await t.pumpAndSettle();
        expect(find.textContaining(r'$'), findsNothing);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        PrivacyService.instance.hideAmounts.value = false;
        expect(t.takeException(), isNull, reason: '$lang / $mode');
      }
    }
  });
}
