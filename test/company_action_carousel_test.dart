import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/dividend_announcement.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/utils/dividend_analysis.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/company_action_form.dart';
import 'package:assets/widgets/dividend/dividend_announcement_sheet.dart';
import 'package:assets/widgets/stock/company_action_carousel.dart';
import 'package:assets/widgets/stock/corporate_action_sheet.dart';
import 'package:assets/widgets/stock/stock_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'corporate_action_test.dart' as fixture;
import 'support/core_fixtures.dart';

DividendAnnouncement announcement({
  DateTime? ex,
  DateTime? pay,
  String symbol = 'TEST',
  bool confirmed = true,
}) => DividendAnnouncement(
  symbol: symbol,
  source: 'Nasdaq',
  sourceUrl: 'https://www.nasdaq.com/',
  fetchedAt: DateTime(2026, 12, 14),
  declaredDate: confirmed ? DateTime(2026, 12, 10) : null,
  exDate: ex ?? DateTime(2026, 12, 18),
  paymentDate: pay ?? DateTime(2026, 12, 24),
  amount: .25,
  currency: 'USD',
);
void main() {
  final scheduled = DividendAnnouncement(
    symbol: 'VUG',
    source: 'Yahoo Chart',
    sourceUrl: 'https://finance.yahoo.com/',
    fetchedAt: DateTime(2026, 12, 18),
    exDate: DateTime(2026, 12, 17),
    estimatedAmount: 0.13,
    currency: 'USD',
  );
  testWidgets('ETF 估算显示近似金额，确认登记时不预填暂估股息', (tester) async {
    L10n.applyLanguage('zh');
    double? registered;
    final sheet = DividendAnnouncementSheet(
      stock: stock(symbol: 'VUG'),
      row: scheduled,
      records: [trade()],
      estimate: const DividendEstimateOverride(shares: 10, taxRate: 0.1),
      currency: 'USD',
      recorded: false,
      onAdjust: () {},
      onRegister: (record) => registered = record.amount,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.dark),
        home: Scaffold(body: sheet),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(r'≈ $0.13'), findsOneWidget);
    expect(find.text(L10n.t('analysisUnverified')), findsOneWidget);
    await tester
        .widget<CompanyActionForm>(find.byType(CompanyActionForm))
        .onConfirm();
    expect(registered, 0);
  });
  test(
    'only upcoming, unrecorded and potentially entitled dividends become slides',
    () {
      final row = announcement();
      final old = announcement(pay: DateTime(2026, 12, 13));
      expect(
        upcomingDividendActions(
          stock(),
          [trade()],
          [],
          [row, row, old],
          now: DateTime(2026, 12, 14),
        ),
        [row],
      );
      expect(
        upcomingDividendActions(
          stock(),
          [trade()],
          [],
          [announcement(symbol: 'OTHER')],
          now: DateTime(2026, 12, 14),
        ),
        isEmpty,
      );
      final recorded = DividendRecord(
        date: row.paymentDate!,
        amount: .25,
        shares: 10,
        taxRate: 0,
        currency: 'USD',
        announcementId: row.id,
      );
      expect(
        upcomingDividendActions(stock(), [trade()], [recorded], [
          row,
        ], now: DateTime(2026, 12, 14)),
        isEmpty,
      );
      final afterEx = trade().copyWith(date: DateTime(2026, 12, 20));
      expect(
        upcomingDividendActions(
          stock(),
          [afterEx],
          [],
          [row],
          now: DateTime(2026, 12, 21),
        ),
        isEmpty,
      );
      expect(
        upcomingDividendActions(stock(), [], [], [
          row,
        ], now: DateTime(2026, 12, 14)),
        [row],
      );
    },
  );
  testWidgets(
    'single slot swipes without expanding stock; retains page and hides dots for one/zero events',
    (tester) async {
      L10n.applyLanguage('zh');
      AppColors.applyBrightness(Brightness.light);
      var tapped = '';
      var expands = 0;
      final a = CompanyActionItem.forSplit(
        fixture.event(),
        () => tapped = 'split',
      );
      final b = CompanyActionItem.forDividend(
        announcement(),
        () => tapped = 'dividend',
      );
      expect(b.title, endsWith(r'$0.25'));
      Future<void> show(List<CompanyActionItem> items) => tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: Scaffold(
            body: StockCard(
              stock: stock(),
              isExpanded: false,
              onExpandTap: () => expands++,
              onRecordTap: () {},
              onMoreTap: () {},
              companyActions: items,
            ),
          ),
        ),
      );
      await show([a, b]);
      final height = tester.getSize(find.byType(StockCard)).height;
      expect(find.byType(PageView), findsOneWidget);
      await tester.drag(find.byType(PageView), const Offset(-600, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text(b.title));
      expect(tapped, 'dividend');
      expect(expands, 0);
      expect(tester.getSize(find.byType(StockCard)).height, height);
      await show([b, a]);
      await tester.pumpAndSettle();
      expect(
        tester.widget<PageView>(find.byType(PageView)).controller!.page,
        0,
      );
      await tester.tap(find.text(b.title));
      expect(tapped, 'dividend');
      await show([b]);
      await tester.pumpAndSettle();
      expect(find.byType(AnimatedContainer), findsOneWidget);
      await show([]);
      await tester.pumpAndSettle();
      expect(find.byType(PageView), findsNothing);
    },
  );
  testWidgets(
    'All languages and themes: all slides keep one height at small large-text and tablet widths',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final lang in L10n.languages.keys) {
        L10n.applyLanguage(lang);
        for (final brightness in Brightness.values) {
          AppColors.applyBrightness(brightness);
          for (final width in [320.0, 1024.0]) {
            tester.view.physicalSize = Size(width, 900);
            final items = [
              CompanyActionItem.forSplit(fixture.event(), () {}),
              CompanyActionItem.forDividend(announcement(), () {}),
              CompanyActionItem.forDividend(scheduled, () {}),
              CompanyActionItem.forDividend(
                announcement(confirmed: false, ex: DateTime(2027, 1, 4)),
                () {},
              ),
            ];
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.data(brightness),
                locale: L10n.currentLocale,
                supportedLocales: L10n.supportedLocales,
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(1.8)),
                  child: child!,
                ),
                home: Scaffold(
                  body: Padding(
                    padding: const EdgeInsets.all(16),
                    child: CompanyActionCarousel(items: items),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final size = tester.getSize(find.byType(CompanyActionCarousel));
            await tester.drag(
              find.byType(PageView),
              Offset(L10n.isRtl ? width * .8 : -width * .8, 0),
            );
            await tester.pumpAndSettle();
            expect(tester.getSize(find.byType(CompanyActionCarousel)), size);
            await tester.drag(
              find.byType(PageView),
              Offset(L10n.isRtl ? width * .8 : -width * .8, 0),
            );
            await tester.pumpAndSettle();
            expect(tester.getSize(find.byType(CompanyActionCarousel)), size);
            expect(
              tester.takeException(),
              isNull,
              reason: '$lang $brightness $width',
            );
          }
        }
      }
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'split and dividend details use the same header, rows, panel and action form',
    (tester) async {
      L10n.applyLanguage('zh');
      AppColors.applyBrightness(Brightness.dark);
      for (final sheet in [
        CorporateActionSheet(
          stock: stock(),
          records: [trade()],
          event: fixture.event(),
          onResolve: (_) async {},
        ),
        DividendAnnouncementSheet(
          stock: stock(),
          row: announcement(),
          records: [trade()],
          estimate: const DividendEstimateOverride(shares: 10, taxRate: .1),
          currency: 'USD',
          recorded: false,
          onAdjust: () {},
          onRegister: (_) {},
        ),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(Brightness.dark),
            home: Scaffold(body: sheet),
          ),
        );
        await tester.pumpAndSettle();
        if (sheet is DividendAnnouncementSheet) {
          expect(find.text(r'$0.25'), findsOneWidget);
        }
        expect(find.byType(CompanyActionForm), findsOneWidget);
        expect(find.byType(CompanyActionPanel), findsWidgets);
        expect(find.byType(CompanyActionRow), findsWidgets);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
