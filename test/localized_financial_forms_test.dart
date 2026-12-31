import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;

import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/utils/currency_util.dart';
import 'package:assets/models/dividend_announcement.dart';
import 'package:assets/widgets/dividend/dividend_estimate_sheet.dart';
import 'package:assets/widgets/asset/asset_dialogs.dart';
import 'package:assets/widgets/records/records_op_tab.dart';
import 'package:assets/widgets/records/records_div_tab.dart';
import 'package:assets/widgets/stock/edit_delete_dialogs.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

Widget host(Widget child, {Key? key}) => MaterialApp(
  key: key,
  locale: L10n.currentLocale,
  supportedLocales: L10n.supportedLocales,
  localizationsDelegates: const [
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  home: Scaffold(body: child),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  tearDown(() => L10n.applyLanguage('zh'));

  for (final feeType in [
    SettingsService.feeTypeFixed,
    SettingsService.feeTypePercentage,
  ]) {
    testWidgets(
      'default price and $feeType fees save correctly in all languages',
      (tester) async {
        for (final language in L10n.languages.keys) {
          L10n.applyLanguage(language);
          await tester.runAsync(() async {
            await SettingsService.setDefaultFeeType(feeType);
            await SettingsService.setDefaultFeeValue(1.23123);
          });
          OperationRecord? saved;
          await tester.pumpWidget(
            host(
              Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => EditStockDialog(
                      stock: stock().copyWith(secid: ''),
                      isAdd: true,
                      onSave: (_, record, _) => saved = record,
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
              key: ValueKey(language),
            ),
          );
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<TextField>(find.byType(TextField).at(0))
                .controller!
                .text,
            '12',
            reason: language,
          );
          await tester.enterText(find.byType(TextField).at(1), '2');
          await tester.pumpAndSettle();
          final expected = feeType == SettingsService.feeTypeFixed
              ? 1.23123
              : .2954952;
          expect(
            tester
                .widget<TextField>(find.byType(TextField).at(2))
                .controller!
                .text,
            expected.toString(),
            reason: language,
          );
          expect(
            find.text(
              CurrencyUtil.moneyFromNumericText(
                feeType == SettingsService.feeTypeFixed ? '+1.2312' : '+0.2955',
                'USD',
              ),
            ),
            findsOneWidget,
            reason: language,
          );
          await tester.ensureVisible(
            find.byKey(const ValueKey('trade-submit')),
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('trade-submit')));
          await tester.pumpAndSettle();
          expect(saved, isNotNull, reason: language);
          expect(saved!.amount, 12, reason: language);
          expect(saved!.shares, 2, reason: language);
          expect(saved!.fee, expected, reason: language);
          expect(saved!.action, TradeAction.open);
          expect(tester.takeException(), isNull, reason: language);
        }
      },
    );
  }

  testWidgets('a nonempty invalid fee blocks saving instead of becoming zero', (
    tester,
  ) async {
    L10n.applyLanguage('en');
    OperationRecord? saved;
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => EditStockDialog(
                stock: stock().copyWith(secid: ''),
                isAdd: true,
                onSave: (_, record, _) => saved = record,
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), '2');
    tester.widget<TextField>(find.byType(TextField).at(2)).controller!.text =
        '1,23';
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('trade-submit')));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    expect(find.text(L10n.t('entryInvalidFee')), findsNothing);
    // 无效手续费使保存按钮禁用，不触发提交。
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(2), '1.23');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('trade-submit')));
    await tester.pumpAndSettle();
    expect(saved!.fee, 1.23);
  });

  for (final language in ['de', 'fr', 'ar', 'bn']) {
    testWidgets(
      'editing cash without changing its balance preserves the amount in $language',
      (tester) async {
        L10n.applyLanguage(language);
        CashAccount? saved;
        await tester.pumpWidget(
          host(
            Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  saved = await showCashAssetDialog(
                    context,
                    cash: CashAccount(
                      id: 'cash',
                      name: 'Savings',
                      balance: 1234.560012345,
                    ),
                    defaultCurrency: 'USD',
                    assetCount: 1,
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(find.byType(TextField).at(1))
              .controller!
              .text,
          '1234.560012345',
        );
        await tester.enterText(find.byType(TextField).first, 'Renamed savings');
        await tester.ensureVisible(find.text(AssetConfig.categorySave));
        await tester.pump();
        await tester.tap(find.text(AssetConfig.categorySave));
        await tester.pumpAndSettle();
        expect(saved, isNotNull);
        expect(saved!.balance, 1234.560012345);
        expect(saved!.name, 'Renamed savings');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('交易记录只读，派息修改保留未变化数值：$language', (tester) async {
      L10n.applyLanguage(language);
      final original = OperationRecord(
        date: DateTime(2026, 11, 8),
        type: StockConfig.opBuyType,
        description: 'Open TEST',
        action: TradeAction.open,
        amount: 12.34,
        shares: 2,
        fee: 1.23,
      );
      await tester.pumpWidget(
        host(OperationRecordsTab(stock: stock(), operationRecords: [original])),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('${StockConfig.opOpenPosition} TEST'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text(AppConfig.btnSave), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
      DividendRecord? savedDividend;
      final originalDividend = dividend(
        amount: 1.230000000127,
        shares: 2,
        tax: .15,
      );
      await tester.pumpWidget(
        host(
          DividendRecordsTab(
            stock: stock(),
            dividendRecords: [originalDividend],
            onEditRecord: (_, _, record) => savedDividend = record,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(InkWell).first);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNWidgets(3));
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        '1.230000000127',
      );
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('trade-shares-group')),
          matching: find.byType(TextField),
        ),
        '3',
      );
      await tester.ensureVisible(find.byKey(const ValueKey('trade-submit')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('trade-submit')));
      await tester.pumpAndSettle();
      expect(savedDividend, isNotNull);
      expect(savedDividend!.amount, 1.230000000127);
      expect(savedDividend!.shares, 3);
      expect(savedDividend!.taxRate, .15);
      expect(savedDividend!.receivedAmount, isNull);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('调整预计股数不会改变原有税率，百分比回填没有浮点尾数', (tester) async {
    DividendEstimateOverride? saved;
    await tester.pumpWidget(
      host(
        DividendEstimateSheet(
          row: DividendAnnouncement(
            symbol: 'PEP',
            source: 'Nasdaq',
            sourceUrl: 'https://www.nasdaq.com/',
            fetchedAt: DateTime(2026, 12, 18),
            amount: 0.325641,
            currency: 'USD',
          ),
          stockCurrency: 'USD',
          referenceShares: 10,
          initial: const DividendEstimateOverride(
            shares: 10.123456789,
            taxRate: .07,
          ),
          onSave: (value) async {
            saved = value;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    expect(
      tester.widget<TextField>(fields.at(1)).controller!.text,
      '10.123456789',
    );
    expect(tester.widget<TextField>(fields.last).controller!.text, '7');
    await tester.enterText(fields.at(1), '11.123456789');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(AppConfig.btnSave));
    await tester.tap(find.text(AppConfig.btnSave));
    await tester.pumpAndSettle();
    expect(saved!.taxRate, .07);
    expect(saved!.shares, 11.123456789);
  });

  test('原值回填并写入本地后，交易、股息和理财数据保持精度', () async {
    double refill(double v) =>
        CurrencyUtil.parseInput(CurrencyUtil.formatInput(v))!;
    const price = 12.345678912345;
    const shares = 20.12000073;
    const fee = .00254321;
    const perShare = .0100000001;
    const received = .17654321;
    final purchase = trade(
      price: refill(price),
      shares: refill(shares),
      fee: refill(fee),
    );
    final payout = dividend(
      amount: refill(perShare),
      shares: refill(shares),
    ).copyWith(receivedAmount: refill(received));
    await IcloudStorage.saveStocks(
      [stock(shares: shares)],
      {
        'TEST': [purchase],
      },
      {
        'TEST': [payout],
      },
    );
    final (_, operations, dividends) = await IcloudStorage.loadStocks();
    final tradeRow = operations['TEST']!.single;
    final receipt = dividends['TEST']!.single;
    expect(tradeRow.amount, price);
    expect(tradeRow.shares, shares);
    expect(tradeRow.fee, fee);
    expect(receipt.amount, perShare);
    expect(receipt.afterTaxAmount, received);
    await IcloudStorage.saveAssets([
      WealthProduct(
        id: 'precision',
        nav: refill(price),
        shares: refill(shares),
      ),
    ], requireSuccess: true);
    final product = (await IcloudStorage.loadAssets()).single as WealthProduct;
    expect(product.nav, price);
    expect(product.shares, shares);
    expect(product.totalValue, price * shares);
  });
}
