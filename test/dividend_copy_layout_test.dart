import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/widgets/analysis/analysis_page.dart';
import 'package:assets/widgets/analysis/analysis_tabs.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/dividend/dividend_record_list.dart';
import 'package:assets/widgets/dividend/dividend_record_sheet.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:assets/widgets/dividend/dividend_accounts.dart';
import 'package:assets/widgets/dividend/dividend_stock_section.dart';
import 'package:assets/widgets/dividend/global_dividend_page.dart';
import 'package:assets/widgets/records/record_card_sizing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'closed_position_test.dart' show cycle;
import 'support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storage;
  setUpAll(() async {
    storage = await initializeTestStorage();
  });
  tearDownAll(() => storage.delete(recursive: true));
  tearDown(() {
    L10n.applyLanguage('zh');
    PrivacyService.instance.hideAmounts.value = false;
  });
  final now = DateUtils.dateOnly(DateTime.now());
  final lastYear = DateTime(now.year - 1, 1, 1);
  Widget host(Widget body, Brightness mode) {
    AppColors.applyBrightness(mode);
    return MaterialApp(
      theme: AppTheme.data(mode),
      locale: L10n.currentLocale,
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(body: body),
    );
  }

  void size(WidgetTester t, Size value) {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = value;
    addTearDown(t.view.reset);
  }

  testWidgets('自定义税率保留精确比例，记录按税后每股显示，实收总额不从单价反算', (t) async {
    L10n.applyLanguage('zh');
    for (final (rate, factor) in [
      (0.0, '1.0'),
      (.07, '0.93'),
      (.33, '0.67'),
      (.12345, '0.87655'),
      (1.0, '0.0'),
    ]) {
      final row = dividend(tax: rate);
      expect(
        RecordCardContent.dividend(stock(), row).detail,
        '10 × 1.00 × $factor',
      );
      await t.pumpWidget(
        host(
          CustomScrollView(
            slivers: [
              DividendRecordList(
                records: [
                  row,
                  dividend(shares: 3).copyWith(receivedAmount: 2.38),
                ],
              ),
            ],
          ),
          Brightness.light,
        ),
      );
      expect(find.textContaining('每股税后股息'), findsNWidgets(2));
      expect(find.textContaining(r'3股 × $0.90'), findsOneWidget);
      expect(find.text(r'$2.70'), findsOneWidget);
      expect(find.text(r'$2.38'), findsOneWidget);
      expect(find.text(L10n.t('dividendReceivedAmount')), findsOneWidget);
      if (rate == .07) {
        expect(find.textContaining(r'10股 × $0.93'), findsOneWidget);
      }
    }
  });

  testWidgets('股息明细总额与日期同行右对齐，实际到账单独成行并右对齐', (t) async {
    size(t, const Size(393, 852));
    L10n.applyLanguage('zh');
    final payment = dividend(date: now, shares: 2, amount: 1.184, tax: 0);
    for (final mode in Brightness.values) {
      for (final received in [false, true]) {
        PrivacyService.instance.hideAmounts.value = false;
        await t.pumpWidget(
          host(
            CustomScrollView(
              slivers: [
                DividendRecordList(
                  records: [
                    received ? payment.copyWith(receivedAmount: 2.00) : payment,
                  ],
                ),
              ],
            ),
            mode,
          ),
        );
        final date = find.text(DateFormat.yMMMd(L10n.intlLocale).format(now));
        final amount = find.text(r'$2.37');
        final shares = find.textContaining('每股税后股息');
        expect(amount, findsOneWidget);
        expect(t.getCenter(amount).dy, closeTo(t.getCenter(date).dy, .1));
        expect(t.getTopLeft(amount).dx, greaterThan(t.getTopRight(date).dx));
        expect(t.getTopLeft(shares).dy, greaterThan(t.getBottomLeft(date).dy));
        if (received) {
          final receivedAmount = find.text(r'$2.00');
          final label = find.text(L10n.t('dividendReceivedAmount'));
          expect(receivedAmount, findsOneWidget);
          expect(label, findsOneWidget);
          expect(
            t.getCenter(receivedAmount).dy,
            closeTo(t.getCenter(label).dy, .1),
          );
          expect(
            t.getTopLeft(label).dy,
            greaterThan(t.getBottomLeft(shares).dy),
          );
          expect(
            t.getTopRight(receivedAmount).dx,
            closeTo(t.getTopRight(amount).dx, .1),
          );
          expect(
            t.widget<Text>(receivedAmount).style!.color,
            AppColors.warningText,
          );
        } else {
          expect(find.text(L10n.t('dividendReceivedAmount')), findsNothing);
        }
        PrivacyService.instance.hideAmounts.value = true;
        await t.pumpAndSettle();
        expect(find.text(r'$2.37'), findsNothing);
        expect(find.text(r'$2.00'), findsNothing);
        expect(find.textContaining('每股税后股息'), findsNothing);
        final dots = find.text('••••');
        expect(dots, findsNWidgets(received ? 3 : 2));
        expect(t.getCenter(dots.first).dy, closeTo(t.getCenter(date).dy, .1));
        if (received) {
          expect(
            t.getTopRight(dots.last).dx,
            closeTo(t.getTopRight(dots.first).dx, .1),
          );
        }
      }
    }
  });

  testWidgets('31 种语言小屏大字的多账户、日期、实收额和股息贡献不溢出', (t) async {
    size(t, const Size(320, 1600));
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      final second = stock().openIn('IBKR');
      await t.pumpWidget(
        host(
          GlobalDividendPage(
            key: ValueKey(lang),
            embedded: true,
            stocks: [stock(), second],
            operationRecords: const {},
            dividendRecords: {
              'TEST': [dividend(date: now, amount: 987, tax: 0)],
              second.positionKey: [
                dividend(date: now).copyWith(receivedAmount: 2.37),
              ],
            },
            selectedCurrency: 'USD',
            onHoldings: (_) {},
          ),
          Brightness.light,
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byType(DividendStockSection));
      await t.pumpAndSettle();
      expect(find.byType(DividendAccountRow), findsNothing, reason: lang);
      final list = find.byType(DividendRecordList);
      expect(
        find.text(DateFormat.yMMMd(L10n.intlLocale).format(now)),
        findsNWidgets(2),
        reason: lang,
      );
      expect(find.text(L10n.t('analysisContribution')), findsOneWidget);
      final a = t.getRect(
        find.descendant(of: list, matching: find.text(r'$2.37')).first,
      );
      final b = t.getRect(
        find.descendant(of: list, matching: find.text(r'$9,870.00')),
      );
      expect(
        L10n.isRtl ? a.left : a.right,
        closeTo(L10n.isRtl ? b.left : b.right, .1),
        reason: lang,
      );
      expect(t.takeException(), isNull, reason: lang);
    }
  });

  for (final width in [360.0, 1024.0]) {
    testWidgets('股息记录按合计排序，同股跨账户合并统计并同步明细、贡献和持仓跳转 $width', (t) async {
      L10n.applyLanguage('zh');
      size(t, Size(width, 950));
      final a = stock().openIn('IBKR'),
          b = stock().openIn('FUTU'),
          c = stock(symbol: 'OTHER');
      final first = dividend(date: now, amount: 3, tax: 0);
      final second = dividend(date: now, amount: 2, tax: 0);
      String? target;
      await t.pumpWidget(
        host(
          GlobalDividendPage(
            stocks: [c, a, b],
            operationRecords: const {},
            dividendRecords: {
              a.positionKey: [first],
              b.positionKey: [second],
              c.positionKey: [dividend(date: now, amount: 4, tax: 0)],
            },
            selectedCurrency: 'USD',
            onHoldings: (s) => target = s.positionKey,
            onSecurityHoldings: (key) => target = key,
          ),
          Brightness.light,
        ),
      );
      await t.pumpAndSettle();
      final rows = find.byType(DividendStockSection);
      DividendStockDetails details() =>
          t.widget(find.byType(DividendStockDetails));
      expect(rows, findsNWidgets(2));
      expect(t.widget<DividendStockSection>(rows.first).item.symbol, a.symbol);
      expect(details().item.totalAfterTaxDividends, 50);
      expect(details().item.accountCount, 2);
      expect(details().contribution, '55.56%');
      expect(find.byType(DividendAccountRow), findsNothing);
      await t.tap(rows.first);
      await t.pumpAndSettle();
      expect(find.byType(DividendAccountRow), findsNothing);
      expect(details().item.recordCount, 2);
      details().onHoldings!();
      expect(target, a.securityKey);
      final list = t.widget<DividendRecordList>(
        find.byType(DividendRecordList),
      );
      expect(list.records, hasLength(2));
      expect(list.records.map((r) => r.id), containsAll([first.id, second.id]));
      await t.ensureVisible(rows.last);
      await t.pumpAndSettle();
      await t.tap(rows.last);
      await t.pumpAndSettle();
      expect(details().item.symbol, c.symbol);
      expect(details().item.recordCount, 1);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('日历点击旧派息记录打开派息详情，不切换股息记录页', (t) async {
    L10n.applyLanguage('zh');
    size(t, const Size(393, 852));
    final archived = dividend(date: now, amount: 1, tax: 0);
    final previous = cycle(receipt: archived);
    await t.pumpWidget(
      host(
        AnalysisPage(
          active: false,
          currencyInHeader: true,
          stocks: [previous.stock.copyWith(shares: 10, totalValue: 120)],
          currency: 'USD',
          operations: const {},
          closed: [previous],
          dividends: {
            'TEST': [dividend(date: now, amount: 3, tax: 0)],
          },
          onRegister: (_, _) {},
          onCurrencyChanged: (_) {},
        ),
        Brightness.dark,
      ),
    );
    await t.pumpAndSettle();
    await drainTestStorage(t);
    final entry = find.byKey(ValueKey('calendar-receipt-${archived.id}'));
    await t.ensureVisible(entry);
    await t.pumpAndSettle();
    await t.tap(entry);
    await t.pumpAndSettle();
    final sheet = find.byType(AppFormSheet);
    expect(sheet, findsOneWidget);
    expect(find.byType(DividendRecordSheet), findsOneWidget);
    expect(find.byType(DividendStockDetails), findsNothing);
    Finder inside(Finder match) => find.descendant(of: sheet, matching: match);
    expect(inside(find.text(L10n.t('analysisDetails'))), findsOneWidget);
    expect(inside(find.text('TEST company')), findsOneWidget);
    expect(inside(find.text(r'$1.00')), findsOneWidget);
    expect(inside(find.text(r'$10.00')), findsNWidgets(2));
    expect(inside(find.text(L10n.t('analysisPaymentDate'))), findsOneWidget);
    expect(
      inside(find.text(L10n.t('dividendEditSharesLabel'))),
      findsOneWidget,
    );
    expect(inside(find.text(L10n.t('dividendTaxRateLabel'))), findsOneWidget);
    expect(inside(find.text(L10n.t('entryGrossDividend'))), findsOneWidget);
    expect(
      inside(find.text(L10n.t('analysisAfterTaxReceived'))),
      findsOneWidget,
    );
    await t.tap(find.byIcon(Icons.close).last);
    await t.pumpAndSettle();
    expect(find.byType(AppFormSheet), findsNothing);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await drainTestStorage(t);
  });

  for (final mode in Brightness.values) {
    for (final width in [393.0, 1194.0]) {
      testWidgets('股息记录单栏与双栏、年份和选中股票联动 $mode $width', (t) async {
        L10n.applyLanguage('zh');
        size(t, Size(width, 852));
        await t.pumpWidget(
          host(
            AnalysisPage(
              active: false,
              currencyInHeader: true,
              stocks: [
                stock(symbol: 'AAA', custom: true),
                stock(symbol: 'BBB', custom: true),
              ],
              currency: 'USD',
              operations: const {},
              dividends: {
                'AAA': [
                  dividend(date: now, amount: 1, tax: 0),
                  dividend(date: lastYear, amount: 5, tax: 0),
                ],
                'BBB': [dividend(date: now, amount: 3, tax: 0)],
              },
              onRegister: (_, _) {},
              onCurrencyChanged: (_) {},
            ),
            mode,
          ),
        );
        await t.pumpAndSettle();
        await drainTestStorage(t);
        Future<void> tap(Finder f) async {
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        Finder key(String s) => find.byKey(ValueKey(s));
        await tap(find.widgetWithText(AnalysisTab, '股息记录'));
        expect(find.text('今年股息记录'), findsOneWidget);
        expect(find.text('2 只股票'), findsOneWidget);
        expect(find.byType(FilterPill), findsNothing);
        final rows = find.byType(DividendStockSection);
        final detail = find.byType(DividendStockDetails);
        expect(t.widget<DividendStockSection>(rows.first).item.symbol, 'BBB');
        expect(find.text('75.00%'), findsOneWidget);
        if (width > 840) {
          expect(t.getTopLeft(detail).dx, greaterThan(width / 2));
          expect(t.getTopLeft(rows.first).dx, lessThan(width / 2));
        } else {
          expect(
            t.getTopLeft(detail).dy,
            greaterThan(t.getBottomLeft(rows.last).dy),
          );
        }
        await tap(rows.last);
        expect(find.text('25.00%'), findsOneWidget);
        expect(t.widget<DividendStockDetails>(detail).item.symbol, 'AAA');
        PrivacyService.instance.hideAmounts.value = true;
        await t.pumpAndSettle();
        expect(find.text('25.00%'), findsNothing);
        expect(find.textContaining(r'$'), findsNothing);
        expect(find.textContaining('10股'), findsNothing);
        PrivacyService.instance.hideAmounts.value = false;
        await t.pumpAndSettle();
        await tap(key('dividend-filters'));
        final dropdown = key('dividend-year');
        void year(int? y) =>
            t.widget<AppFilterDropdown<int>>(dropdown).onChanged(y);
        year(lastYear.year);
        await t.pumpAndSettle();
        expect(rows, findsOneWidget);
        expect(find.text('100.00%'), findsOneWidget);
        year(null);
        await t.pumpAndSettle();
        expect(rows, findsNWidgets(2));
        expect(t.widget<DividendStockDetails>(detail).item.recordCount, 2);
        expect(find.text('66.67%'), findsOneWidget);
        await tap(rows.last);
        await tap(key('dividend-holdings'));
        expect(
          t
              .widget<AnalysisTab>(find.widgetWithText(AnalysisTab, '持仓分析'))
              .selected,
          isTrue,
        );
        expect(find.text('BBB company'), findsNWidgets(2));
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
        await drainTestStorage(t);
      });
    }
  }
}
