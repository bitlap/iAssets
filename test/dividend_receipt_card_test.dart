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
