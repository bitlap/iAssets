import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/widgets/asset/asset_dialogs.dart';
import 'package:assets/widgets/common/change_preview.dart';
import 'package:assets/widgets/common/sensitive_text.dart';
import 'package:assets/widgets/stock/trade_entry_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';
import 'time_deposit_rollover_test.dart' show host, deposit;

String value(WidgetTester tester, String key) =>
    tester.widget<SensitiveText>(find.byKey(ValueKey(key))).value;

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  setUp(() => L10n.applyLanguage('en'));
  tearDown(() => L10n.applyLanguage('zh'));

  test('negative cost preview puts its sign before the currency symbol', () {
    expect(
      changePreviewNumber(-339.36, currency: 'USD', digits: 2),
      r'-$339.36',
    );
    expect(changePreviewNumber(-339.36, digits: 2), '-339.36');
    expect(changePreviewNumber(null, currency: 'USD'), '—');
  });

  testWidgets('现金编辑对照实时更新、允许零余额且不修改原资产', (tester) async {
    final original = CashAccount(
      id: 'cash',
      name: 'Cash',
      currency: 'USD',
      balance: 100,
    );
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showCashAssetDialog(
              context,
              cash: original,
              defaultCurrency: 'USD',
              assetCount: 1,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('asset-before-balance')), findsNothing);
    expect(find.text(L10n.t('activityBefore')), findsNothing);
    await tester.enterText(find.byType(TextField).at(1), '0');
    await tester.pump();
    expect(value(tester, 'asset-after-balance'), r'$0.00');
    expect(value(tester, 'asset-before-balance'), r'$100.00');
    expect(find.byKey(const ValueKey('asset-before-name')), findsNothing);
    expect(find.byKey(const ValueKey('asset-before-currency')), findsNothing);
    await tester.enterText(find.byType(TextField).at(1), '100.00');
    await tester.pump();
    expect(find.text(L10n.t('activityBefore')), findsNothing);
    await tester.enterText(find.byType(TextField).at(1), '');
    await tester.pump();
    expect(value(tester, 'asset-after-balance'), '—');
    expect(original.balance, 100);
  });

  testWidgets('定存及净值资产对照使用原有总值公式', (tester) async {
    final td = deposit();
    final wp = WealthProduct(id: 'wealth', currency: 'USD', shares: 10, nav: 2);
    for (final wealth in [false, true]) {
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () {
                if (wealth) {
                  showWealthProductDialog(
                    context,
                    wp: wp,
                    defaultCurrency: 'USD',
                    assetCount: 1,
                  );
                } else {
                  showTimeDepositDialog(
                    context,
                    td: td,
                    defaultCurrency: 'USD',
                    assetCount: 1,
                  );
                }
              },
              child: const Text('Open'),
            ),
          ),
          key: ValueKey(wealth),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('asset-before-total')), findsNothing);
      await tester.enterText(
        find.byType(TextField).at(1),
        wealth ? '20' : '2000',
      );
      await tester.enterText(find.byType(TextField).at(2), wealth ? '3' : '12');
      await tester.pump();
      expect(
        value(tester, 'asset-after-total'),
        wealth ? r'$60.00' : r'$2,120.00',
      );
      expect(
        value(tester, 'asset-before-total'),
        wealth ? r'$20.00' : r'$1,030.00',
      );
      expect(td.principal, 1000);
      expect(wp.shares, 10);
    }
  });

  testWidgets('股息编辑对照独立股数及税后金额；新增不显示对照', (tester) async {
    final original = dividend(amount: .25, shares: 100, tax: .1);
    await tester.pumpWidget(
      host(
        TradeEntrySheet(
          stock: stock(),
          mode: TradeEntryMode.dividend,
          dividend: original,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ChangePreview), findsOneWidget);
    expect(find.byKey(const ValueKey('dividend-before-net')), findsNothing);
    await tester.enterText(find.byType(TextField).at(0), '.3');
    await tester.enterText(find.byType(TextField).at(1), '80');
    await tester.pump();
    expect(value(tester, 'dividend-after-net'), r'$21.60');
    expect(value(tester, 'dividend-before-net'), r'$22.50');
    expect(find.byKey(const ValueKey('dividend-before-date')), findsNothing);
    expect(find.byKey(const ValueKey('dividend-before-rate')), findsNothing);
    expect(original.shares, 100);
    await tester.pumpWidget(
      host(
        TradeEntrySheet(
          key: const ValueKey('new'),
          stock: stock(),
          mode: TradeEntryMode.dividend,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ChangePreview), findsNothing);
  });

  testWidgets('已有资产与股息对照在全部语言小屏大字体下可滚动', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showTimeDepositDialog(
                context,
                td: deposit(),
                defaultCurrency: 'USD',
                assetCount: 1,
              ),
              child: const Text('Open'),
            ),
          ),
          key: ValueKey('$language-asset'),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), '2000');
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const ValueKey('asset-after-total')),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: language);
      await tester.pumpWidget(
        host(
          TradeEntrySheet(
            stock: stock(),
            mode: TradeEntryMode.dividend,
            dividend: dividend(),
          ),
          key: ValueKey('$language-dividend'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), '2');
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const ValueKey('dividend-after-net')),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: language);
    }
  });
}
