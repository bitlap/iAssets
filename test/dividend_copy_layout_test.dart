import 'package:assets/utils/currency_util.dart';
import 'package:assets/widgets/dividend/dividend_receipt_card.dart';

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
import 'package:material_ui/material_ui.dart';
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
      await t.tap(find.byType(DividendReceiptCard));
      await t.pumpAndSettle();
      expect(find.byType(DividendAccountRow), findsNWidgets(2), reason: lang);
      final list = find.byType(DividendReceiptCard);
      expect(
        find.descendant(
          of: list,
          matching: find.text(DateFormat.yMMMd(L10n.intlLocale).format(now)),
        ),
        findsNWidgets(2),
        reason: lang,
      );
      expect(t.widget<DividendReceiptCard>(list).recordCount, 2);
      final a = t.getRect(
        find
            .descendant(
              of: list,
              matching: find.text(CurrencyUtil.formatMoney(2.37, 'USD')),
            )
            .last,
      );
      final b = t.getRect(
        find
            .descendant(
              of: list,
              matching: find.text(CurrencyUtil.formatMoney(9870.00, 'USD')),
            )
            .last,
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
    testWidgets('股息记录按合计排序，同股跨账户展开明细与持仓跳转且不重复统计 $width', (t) async {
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
      final rows = find.byType(DividendReceiptCard);
      DividendReceiptCard card(int index) => t.widget(rows.at(index));
      expect(rows, findsNWidgets(2));
      expect(card(0).stock.symbol, a.symbol);
      expect(card(0).total, r'$50.00');
      expect(card(0).accounts, hasLength(2));
      expect(find.byType(DividendAccountRow), findsNothing);
      await t.tap(rows.first);
      await t.pumpAndSettle();
      expect(find.byType(DividendAccountRow), findsNWidgets(2));
      expect(card(0).recordCount, 2);
      expect(find.byType(DividendStockDetails), findsNothing);
      expect(find.byType(DividendRecordList), findsNothing);
      card(0).onHoldings!();
      expect(target, a.securityKey);
      final records = card(0).accounts
          .expand((account) => account.entries)
          .map((entry) => entry.$2);
      expect(records, hasLength(2));
      expect(records.map((r) => r.id), containsAll([first.id, second.id]));
      await t.ensureVisible(rows.last);
      await t.pumpAndSettle();
      await t.tap(rows.last);
      await t.pumpAndSettle();
      expect(card(1).stock.symbol, c.symbol);
      expect(card(1).recordCount, 1);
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
      testWidgets('股息分组卡片在手机和平板支持年份、隐私和持仓跳转 $mode $width', (t) async {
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
        expect(
          find.descendant(
            of: key('dividend-filters'),
            matching: find.text(L10n.t('dividendThisYear')),
          ),
          findsOneWidget,
        );
        expect(find.text('2 只股票'), findsOneWidget);
        expect(find.byType(FilterPill), findsNothing);
        final rows = find.byType(DividendReceiptCard);
        expect(t.widget<DividendReceiptCard>(rows.first).stock.symbol, 'BBB');
        expect(t.widget<DividendReceiptCard>(rows.first).total, r'$30.00');
        expect(find.byType(DividendAccountRow), findsNothing);
        await tap(rows.last);
        expect(find.byType(DividendAccountRow), findsOneWidget);
        PrivacyService.instance.hideAmounts.value = true;
        await t.pumpAndSettle();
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
        expect(t.widget<DividendReceiptCard>(rows.first).total, r'$50.00');
        expect(find.byType(DividendAccountRow), findsNothing);
        year(null);
        await t.pumpAndSettle();
        expect(
          find.descendant(
            of: key('dividend-filters'),
            matching: find.text(L10n.t('activityAllTime')),
          ),
          findsOneWidget,
        );
        expect(rows, findsNWidgets(2));
        expect(t.widget<DividendReceiptCard>(rows.first).recordCount, 2);
        expect(t.widget<DividendReceiptCard>(rows.first).total, r'$60.00');
        await tap(rows.first);
        await tap(key('dividend-holdings'));
        expect(
          t
              .widget<AnalysisTab>(find.widgetWithText(AnalysisTab, '持仓分析'))
              .selected,
          isTrue,
        );
        expect(find.text('BBB company'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
        await drainTestStorage(t);
      });
    }
  }
}
