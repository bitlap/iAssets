import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/stock/stock_card.dart';
import 'package:assets/widgets/stock/corporate_action_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'corporate_action_test.dart' as fixture;
import 'support/core_fixtures.dart';

void main() {
  testWidgets(
    'all languages: light/dark, small/large text and full-width tablet sheets',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      for (final language in L10n.languages.keys) {
        L10n.applyLanguage(language);
        for (final brightness in Brightness.values) {
          AppColors.applyBrightness(brightness);
          for (final size in [const Size(320, 700), const Size(1024, 700)]) {
            tester.view.physicalSize = size;
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.data(brightness),
                locale: L10n.currentLocale,
                supportedLocales: L10n.languages.values.map((v) => v.locale),
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                builder: (ctx, child) => MediaQuery(
                  data: MediaQuery.of(ctx)
                      .copyWith(textScaler: TextScaler.linear(1.8)),
                  child: child!,
                ),
                home: Scaffold(
                  body: Align(
                    alignment: Alignment.bottomCenter,
                    child: CorporateActionSheet(
                      sourceConflict: true,
                      stock: stock(),
                      records: [trade()],
                      event: fixture.event(),
                      now: DateTime.utc(2026, 12, 14),
                      onResolve: (_) async {},
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();
            expect(
              tester.takeException(),
              isNull,
              reason: '$language $brightness $size',
            );
          }
        }
      }
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'notice visible when collapsed; handled requires explicit second confirmation; errors retain sheet',
    (tester) async {
      L10n.applyLanguage('zh');
      var calls = 0;
      bool? applied;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: Scaffold(
            body: StockCard(
              stock: stock(),
              isExpanded: false,
              onExpandTap: () {},
              onRecordTap: (_) {},
              onAdd: () {},
              onReduce: () {},
              onDividend: () {},
              onMoreTap: (_) {},
              corporateAction: fixture.event(),
              onCorporateActionTap: () => calls++,
            ),
          ),
        ),
      );
      expect(find.byType(CorporateActionNotice), findsOneWidget);
      await tester.tap(find.byType(CorporateActionNotice));
      expect(calls, 1);
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey("handling"),
          theme: AppTheme.data(Brightness.light),
          home: Scaffold(
            body: CorporateActionSheet(
              stock: stock(),
              records: [trade()],
              event: fixture.event(),
              now: DateTime.utc(2026, 12, 14),
              onResolve: (value) async {
                applied = value;
                throw StateError('failure');
              },
            ),
          ),
        ),
      );
      await tester.ensureVisible(find.text(L10n.t('corporateHandled')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(L10n.t('corporateHandled')));
      await tester.pumpAndSettle();
      expect(applied, isNull);
      expect(find.text(L10n.t('corporateHandledHint')), findsOneWidget);
      await tester.tap(find.text(L10n.t('corporateHandled')));
      await tester.pump();
      expect(applied, isFalse);
      expect(find.byType(CorporateActionSheet), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'source disagreement disables conversion but permits explicit handled acknowledgement',
    (tester) async {
      L10n.applyLanguage('zh');
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: Scaffold(
            body: CorporateActionSheet(
              stock: stock(),
              records: [trade()],
              event: fixture.event(),
              sourceConflict: true,
              onResolve: (applied) async {
                result = applied;
              },
            ),
          ),
        ),
      );
      expect(find.text(L10n.t('corporateSourceConflict')), findsOneWidget);
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, L10n.t('corporateApply')),
      );
      expect(button.onPressed, isNull);
      expect(result, isNull);
      await tester.ensureVisible(find.text(L10n.t('corporateHandled')));
      await tester.tap(find.text(L10n.t('corporateHandled')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, L10n.t('corporateHandled')),
            )
            .onPressed,
        isNotNull,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
}
