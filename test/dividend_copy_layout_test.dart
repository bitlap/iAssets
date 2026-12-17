import 'package:assets/l10n/l10n.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/widgets/dividend/global_dividend_page.dart';
import 'package:assets/widgets/dividend/dividend_filter_row.dart';
import 'support/core_fixtures.dart';
import 'package:assets/models/calculator_models.dart';
import 'package:assets/widgets/dividend/dividend_header.dart';
import 'package:assets/widgets/dividend/dividend_record_list.dart';
import 'package:assets/widgets/records/record_card_sizing.dart';
import 'package:assets/widgets/dividend/dividend_stock_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('股票和分析的自定义派息税率显示一致，保留准确的税后比例', (tester) async {
    for (final (rate, factor) in [
      (0.0, '1.0'),
      (.07, '0.93'),
      (.33, '0.67'),
      (.12345, '0.87655'),
      (1.0, '0.0'),
    ]) {
      final row = dividend(tax: rate);
      final expected = '10.0000 × 1.0000 × $factor';
      expect(RecordCardContent.dividend(stock(), row).detail, expected);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DividendRecordList(records: [row])),
        ),
      );
      expect(find.text(expected), findsOneWidget);
    }
  });

  testWidgets('展开的派息金额靠尾端对齐，并与日期及说明整体垂直居中', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => L10n.applyLanguage(L10n.langZh));
    final received = dividend().copyWith(receivedAmount: 2.37);
    final calculated = dividend(
      date: DateTime(2026, 9, 30),
      currency: 'HKD',
      amount: 987,
      shares: 10,
      tax: 0,
    );
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      await tester.pumpWidget(
        MaterialApp(
          locale: L10n.currentLocale,
          supportedLocales: L10n.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: DividendRecordList(records: [received, calculated]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final usd = tester.getRect(find.text(r'$2.37'));
      final hkd = tester.getRect(find.text(r'HK$9,870.00'));
      for (final (record, detail, amount) in [
        (received, find.text(L10n.t('dividendReceivedAmount')), usd),
        (calculated, find.textContaining('987.0000'), hkd),
      ]) {
        final top = tester
            .getTopLeft(find.text(AppDateTime.date(record.date)))
            .dy;
        final bottom = tester.getBottomLeft(detail).dy;
        expect(
          amount.center.dy,
          closeTo((top + bottom) / 2, .1),
          reason: language,
        );
      }
      final rtl =
          Directionality.of(tester.element(find.byType(DividendRecordList))) ==
          TextDirection.rtl;
      expect(
        rtl ? usd.left : usd.right,
        closeTo(rtl ? hkd.left : hkd.right, .1),
        reason: language,
      );
      expect(tester.takeException(), isNull, reason: language);
    }
  });

  for (final language in [L10n.langZh, L10n.langZhHant, L10n.langEn]) {
    for (final brightness in Brightness.values) {
      testWidgets('dividend copy fits narrow $language / $brightness', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(320, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        L10n.applyLanguage(language);
        GlobalDividendStockItem item(int recordCount) =>
            GlobalDividendStockItem(
              symbol: 'ABC',
              companyName: 'Example Company',
              marketType: 'US',
              currency: 'USD',
              currentShares: 10,
              currentCost: 100,
              currentMarketValue: 120,
              totalAfterTaxDividends: 9,
              trailingAfterTaxDividends: 9,
              costDividendYield: 9,
              marketDividendYield: 7.5,
              latestDividendDate: DateTime(2026, 10, 1),
              recordCount: recordCount,
              records: const [],
            );
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      DividendHeader(
                        overview: const GlobalDividendOverview(
                          totalAfterTaxDividends: 9,
                          trailingAfterTaxDividends: 9,
                          totalCurrentCost: 100,
                          totalCurrentMarketValue: 120,
                          costDividendYield: 9,
                          marketDividendYield: 7.5,
                        ),
                        currency: 'USD',
                      ),
                      DividendStockSection(
                        item: item(1),
                        isExpanded: false,
                        onTap: () {},
                      ),
                      DividendStockSection(
                        item: item(2),
                        isExpanded: false,
                        onTap: () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        final sections = find.byType(DividendStockSection);
        Rect cardRect(int index) => tester.getRect(
          find
              .descendant(
                of: sections.at(index),
                matching: find.byType(GestureDetector),
              )
              .first,
        );
        expect(cardRect(1).top - cardRect(0).bottom, closeTo(4, .01));
        expect(tester.takeException(), isNull);
        if (language == L10n.langEn) {
          expect(find.text('ABC · 1 dividend record'), findsOneWidget);
          expect(find.text('ABC · 2 dividend records'), findsOneWidget);
          expect(find.text('Yield on Cost'), findsNWidgets(3));
          expect(find.text('Trailing Dividend Yield'), findsNWidgets(3));
        }
        // 筛选框在汇总上方，排序栏紧邻列表，各区块间距一致。
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
              child: GlobalDividendPage(
                stocks: [
                  stock(symbol: 'AAA'),
                  stock(symbol: 'BBB'),
                ],
                operationRecords: {
                  'AAA': [trade()],
                  'BBB': [trade()],
                },
                dividendRecords: {
                  'AAA': [dividend()],
                  'BBB': [dividend()],
                },
                selectedCurrency: 'USD',
              ),
            ),
          ),
        );
        final actualSections = find.byType(DividendStockSection);
        Rect actualCard(int index) => tester.getRect(
          find
              .descendant(
                of: actualSections.at(index),
                matching: find.byType(GestureDetector),
              )
              .first,
        );
        final filters = tester.getRect(find.byType(DividendFilterRow));
        final header = tester.getRect(find.byType(DividendHeader));
        final sort = tester.getRect(find.byType(DividendSortRow));
        expect(header.top - filters.bottom, closeTo(8, .01));
        expect(sort.top - header.bottom, closeTo(8, .01));
        expect(actualCard(0).top - sort.bottom, closeTo(8, .01));
        expect(tester.takeException(), isNull);
      });
    }
  }
}
