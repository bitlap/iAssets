import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/utils/monthly_income_review.dart';
import 'package:assets/widgets/analysis/monthly_income_review_card.dart';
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
  testWidgets(
    '31 languages fit narrow large text and mask amounts, ratios and driver',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 2200);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final r = MonthlyIncomeReview(
        year: 2026,
        month: 3,
        today: DateTime(2026, 3, 20),
        currency: 'USD',
      );
      for (final (date, amount) in [
        (DateTime(2026, 3, 1), 123.45),
        (DateTime(2026, 2, 1), 50.0),
        (DateTime(2025, 3, 1), 25.0),
      ]) {
        r.add(date, amount, 'USD', group: 'AAA', name: 'AAA company');
      }
      for (final lang in L10n.languages.keys) {
        L10n.applyLanguage(lang);
        for (final mode in Brightness.values) {
          AppColors.applyBrightness(mode);
          await t.pumpWidget(const SizedBox.shrink());
          await t.pumpWidget(
            MaterialApp(
              locale: L10n.currentLocale,
              supportedLocales: L10n.supportedLocales,
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              theme: AppTheme.data(mode),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: MonthlyIncomeReviewCard(review: r, onClose: () {}),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          expect(t.takeException(), isNull, reason: '$lang $mode');
          expect(find.text(L10n.t('incomeMoM')), findsOneWidget);
          expect(find.text(L10n.t('priorPeriod')), findsOneWidget);
          expect(find.text(L10n.t('incomeYoYChange')), findsWidgets);
          expect(find.textContaining('AAA company'), findsOneWidget);
          PrivacyService.instance.hideAmounts.value = true;
          await t.pumpAndSettle();
          expect(find.textContaining('AAA company'), findsNothing);
          expect(find.textContaining('%'), findsNothing);
          expect(find.textContaining(r'$'), findsNothing);
          PrivacyService.instance.hideAmounts.value = false;
        }
      }
    },
  );
}
