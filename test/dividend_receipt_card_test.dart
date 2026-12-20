import 'dart:io';

import 'package:intl/intl.dart' show DateFormat;

import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/dividend/dividend_receipt_card.dart';
import 'package:assets/widgets/dividend/dividend_accounts.dart';
import 'package:assets/widgets/dividend/dividend_record_sheet.dart';
import 'package:assets/widgets/dividend/global_dividend_page.dart';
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
  for (final (width, scale, split) in [
    (1024.0, 1.0, true),
    (700.0, 1.0, false),
    (1024.0, 2.0, false),
  ]) {
    testWidgets('股息点选在宽屏右栏显示，窄窗口和大字号原地展开 $width/$scale', (t) async {
      L10n.applyLanguage('zh');
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 1400);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final a = stock(custom: true).openIn('IBKR');
      final b = stock(symbol: 'OTHER', custom: true).openIn('FUTU');
      final first = dividend().copyWith(receivedAmount: 2.37);
      final second = dividend().copyWith(receivedAmount: 1.20);
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: Scaffold(
            body: GlobalDividendPage(
              embedded: true,
              stocks: [a, b],
              operationRecords: const {},
              dividendRecords: {
                a.positionKey: [first],
                b.positionKey: [second],
              },
              selectedCurrency: 'USD',
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final panes = find.byKey(const ValueKey('portfolio-split'));
      expect(panes, findsNothing);
      Finder toggle(String key) =>
          find.byKey(ValueKey('dividend-receipt-toggle-$key')).first;
      await t.tap(toggle(a.securityKey));
      await t.pumpAndSettle();
      expect(panes, split ? findsOneWidget : findsNothing);
      final entry = find.byKey(ValueKey('dividend-receipt-${first.id}'));
      expect(entry, findsOneWidget);
      if (split) {
        expect(t.getTopLeft(entry).dx, greaterThan(width / 2));
        expect(t.getTopLeft(toggle(a.securityKey)).dx, lessThan(width / 2));
        // 右栏只切换所选股票，不能遗留前一只股票的账户或记录。
        await t.tap(toggle(b.securityKey));
        await t.pumpAndSettle();
        expect(entry, findsNothing);
        final next = find.byKey(ValueKey('dividend-receipt-${second.id}'));
        expect(next, findsOneWidget);
        expect(t.getTopLeft(next).dx, greaterThan(width / 2));
        await t.tap(next);
        await t.pumpAndSettle();
        final sheet = t.widget<DividendRecordSheet>(
          find.byType(DividendRecordSheet),
        );
        expect(sheet.stock.positionKey, b.positionKey);
        expect(sheet.record.id, second.id);
        await t.tap(find.byIcon(Icons.close).last);
        await t.pumpAndSettle();
        await t.tap(toggle(b.securityKey));
        await t.pumpAndSettle();
        expect(panes, findsNothing);
        expect(find.byType(DividendAccountRow), findsNothing);
      }
      expect(t.takeException(), isNull);
    });
  }
  for (final mode in Brightness.values) {
    testWidgets('同代码多账户默认折叠，汇总笔数与实际税后到账，展开保留账户与零值 $mode', (t) async {
      L10n.applyLanguage('zh');
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 1400);
      addTearDown(t.view.reset);
      final a = stock(custom: true, shares: 0).openIn('IBKR');
      final b = stock(custom: true).openIn('FUTU');
      final first = dividend().copyWith(receivedAmount: 2.37);
      final second = dividend().copyWith(receivedAmount: 0);
      final third = dividend().copyWith(receivedAmount: 1.20);
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(mode),
          home: Scaffold(
            body: GlobalDividendPage(
              embedded: true,
              stocks: [a, b],
              operationRecords: const {},
              dividendRecords: {
                a.positionKey: [first, second],
                b.positionKey: [third],
              },
              selectedCurrency: 'USD',
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final card = find.byType(DividendReceiptCard);
      expect(card, findsOneWidget);
      expect(t.widget<DividendReceiptCard>(card).recordCount, 3);
      expect(t.widget<DividendReceiptCard>(card).total, r'$3.57');
      expect(find.byType(DividendAccountRow), findsNothing);
      await t.tap(
        find.byKey(ValueKey('dividend-receipt-toggle-${a.securityKey}')),
      );
      await t.pumpAndSettle();
      expect(find.byType(DividendAccountRow), findsNWidgets(2));
      for (final (row, value) in [
        (first, r'$2.37'),
        (second, r'$0.00'),
        (third, r'$1.20'),
      ]) {
        final detail = find.byKey(ValueKey('dividend-receipt-${row.id}'));
        expect(detail, findsOneWidget);
        expect(
          find.descendant(of: detail, matching: find.text(value)),
          findsOneWidget,
        );
        final status = find.descendant(
          of: detail,
          matching: find.text(L10n.t('closedScope')),
        );
        if (row.id == third.id) {
          expect(status, findsNothing);
        } else {
          final date = find.descendant(
            of: detail,
            matching: find.text(
              DateFormat.yMMMd(L10n.intlLocale).format(row.date),
            ),
          );
          expect(date, findsOneWidget);
          expect(status, findsOneWidget);
          expect(
            t.getTopLeft(status).dy,
            greaterThanOrEqualTo(t.getBottomLeft(date).dy),
          );
        }
      }
      for (final label in [
        'dividendEditSharesLabel',
        'dividendAmountLabel',
        'dividendTaxRateLabel',
      ]) {
        expect(
          find.descendant(of: card, matching: find.text(L10n.t(label))),
          findsNothing,
        );
      }
      await t.tap(find.byKey(ValueKey('dividend-receipt-${first.id}')));
      await t.pumpAndSettle();
      final sheet = t.widget<DividendRecordSheet>(
        find.byType(DividendRecordSheet),
      );
      expect(sheet.stock.positionKey, a.positionKey);
      expect(sheet.record.id, first.id);
      expect(sheet.record.receivedAmount, 2.37);
      expect(find.text(L10n.t('dividendTaxRateLabel')), findsOneWidget);
      await t.tap(find.byIcon(Icons.close).last);
      await t.pumpAndSettle();
      expect(find.byType(DividendAccountRow), findsNWidgets(2));
      PrivacyService.instance.hideAmounts.value = true;
      await t.pumpAndSettle();
      expect(find.textContaining(r'$'), findsNothing);
      PrivacyService.instance.hideAmounts.value = false;
      await t.pumpAndSettle();
      await t.tap(
        find.byKey(ValueKey('dividend-receipt-toggle-${a.securityKey}')),
      );
      await t.pumpAndSettle();
      expect(find.byType(DividendAccountRow), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
