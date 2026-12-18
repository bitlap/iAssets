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
      expect(find.textContaining(r'3股 × $0.7933'), findsOneWidget);
      expect(find.text(r'$2.38'), findsOneWidget);
      expect(find.text(L10n.t('dividendReceivedAmount')), findsOneWidget);
      if (rate == .07) {
        expect(find.textContaining(r'10股 × $0.93'), findsOneWidget);
      }
    }
  });

  testWidgets('股息明细总额相对日期与每股说明垂直居中，实际到账和隐藏金额也对齐', (t) async {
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
                    received ? payment.copyWith(receivedAmount: 2.37) : payment,
                  ],
                ),
              ],
            ),
            mode,
          ),
        );
        final date = find.text(DateFormat.yMMMd(L10n.intlLocale).format(now));
        final amount = find.text(r'$2.37');
        final bottom = received
            ? find.text(L10n.t('dividendReceivedAmount'))
            : find.textContaining('每股税后股息');
        final mid = (t.getTopLeft(date).dy + t.getBottomLeft(bottom).dy) / 2;
        expect(t.getCenter(amount).dy, closeTo(mid, .1));
        expect(t.getTopLeft(amount).dx, greaterThan(t.getTopRight(date).dx));
        PrivacyService.instance.hideAmounts.value = true;
        await t.pumpAndSettle();
        expect(amount, findsNothing);
        expect(find.textContaining('每股税后股息'), findsNothing);
        expect(t.getCenter(find.text('••••').last).dy, closeTo(mid, .1));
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
      expect(find.byType(DividendAccountRow), findsNWidgets(2), reason: lang);
      final list = find.byType(DividendRecordList);
      expect(
        find.text(DateFormat.yMMMd(L10n.intlLocale).format(now)),
        findsNWidgets(2),
        reason: lang,
      );
      expect(find.text(L10n.t('analysisContribution')), findsOneWidget);
      final a = t.getRect(
        find.descendant(of: list, matching: find.text(r'$2.37')),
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
    testWidgets('股息记录按合计排序，切换证券和账户时同步明细、贡献和持仓跳转 $width', (t) async {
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
      final children = find.byType(DividendAccountRow);
      DividendStockDetails details() =>
          t.widget(find.byType(DividendStockDetails));
      expect(rows, findsNWidgets(2));
      expect(t.widget<DividendStockSection>(rows.first).item.symbol, a.symbol);
      expect(details().item.totalAfterTaxDividends, 50);
      expect(details().contribution, '55.56%');
      expect(children, findsNothing);
      await t.tap(rows.first);
      await t.pumpAndSettle();
      expect(children, findsNWidgets(2));
      details().onHoldings!();
      expect(target, a.securityKey);
      final list = t.widget<DividendRecordList>(
        find.byType(DividendRecordList),
      );
      expect(list.origins![first], ('IBKR', true));
      expect(list.origins![second], ('FUTU', true));
      await t.tap(children.last);
      await t.pumpAndSettle();
      expect(details().item.records.single.id, second.id);
      expect(details().contribution, '22.22%');
      details().onHoldings!();
      expect(target, b.positionKey);
      await t.ensureVisible(rows.first);
      await t.pumpAndSettle();
      await t.tap(rows.first);
      await t.pumpAndSettle();
      expect(children, findsNothing);
      expect(details().item.recordCount, 2);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('日历选择同代码的旧派息，定位已平仓记录，不能跳到新持仓', (t) async {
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
    final details = t.widget<DividendStockDetails>(
      find.byType(DividendStockDetails),
    );
    expect(details.item.records.single.id, archived.id);
    expect(details.contribution, '25.00%');
    expect(details.onHoldings, isNull);
    expect(find.text('1 只股票'), findsOneWidget);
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
