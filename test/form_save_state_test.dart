import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/asset_category.dart';
import 'package:assets/widgets/asset/asset_dialogs.dart';
import 'package:assets/widgets/asset/asset_category_sheet.dart';
import 'package:assets/widgets/common/app_action_button.dart';
import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/common/form_change_tracker.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:assets/widgets/stock/trade_entry_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';
import 'time_deposit_rollover_test.dart' show host, deposit;

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  setUp(() => L10n.applyLanguage('zh'));
  bool canSave(WidgetTester tester) =>
      tester.widget<AppActionButton>(find.byType(AppActionButton).last).onTap !=
      null;
  Future<void> open(
    WidgetTester tester,
    Future<Object?> Function(BuildContext) show,
  ) async {
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => show(context),
            child: const Text('open'),
          ),
        ),
        key: UniqueKey(),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  test('草稿比较涵盖业务字段，恢复原值不再视为修改', () {
    final changes = FormChangeTracker([
      '名称',
      12.0,
      'USD',
      DateTime(2026, 1, 1),
      12,
      false,
    ]);
    final original = <Object?>[
      '名称',
      12,
      'USD',
      DateTime(2026, 1, 1),
      12,
      false,
    ];
    expect(changes.hasChanges(original), isFalse);
    for (var i = 0; i < original.length; i++) {
      final changed = List<Object?>.of(original)..[i] = null;
      expect(changes.hasChanges(changed), isTrue);
      expect(changes.hasChanges(original), isFalse);
    }
  });

  for (final kind in [
    'cash',
    'current',
    'provident',
    'deposit',
    'wealth',
    'rollover',
  ]) {
    testWidgets('$kind：初始、改回、空白与数值等价时禁用；有效改动可保存', (tester) async {
      await open(
        tester,
        (context) => switch (kind) {
          'cash' => showCashAssetDialog(
            context,
            cash: CashAccount(id: 'cash', name: '原名称', balance: 100),
            defaultCurrency: 'USD',
            assetCount: 1,
          ),
          'current' => showCurrentAssetDialog(
            context,
            account: CurrentAccount(id: 'current', name: '原名称', balance: 100),
            defaultCurrency: 'USD',
            assetCount: 1,
          ),
          'provident' => showProvidentFundAssetDialog(
            context,
            account: ProvidentFundAccount(id: 'pf', name: '原名称', balance: 100),
            defaultCurrency: 'USD',
            assetCount: 1,
          ),
          'wealth' => showWealthProductDialog(
            context,
            wp: WealthProduct(id: 'wp', name: '原名称', shares: 100, nav: 2),
            defaultCurrency: 'USD',
            assetCount: 1,
          ),
          _ => showTimeDepositDialog(
            context,
            td: deposit(),
            rollover: kind == 'rollover',
            defaultCurrency: 'USD',
            assetCount: 1,
          ),
        },
      );
      await tester.pump();
      expect(canSave(tester), isFalse);
      final fields = find.byType(TextField);
      final initialName = tester
          .widget<TextField>(fields.first)
          .controller!
          .text;
      final initialNumber = tester
          .widget<TextField>(fields.at(1))
          .controller!
          .text;
      await tester.enterText(fields.first, '$initialName 更新');
      await tester.pump();
      expect(canSave(tester), isTrue);
      await tester.enterText(fields.first, '  $initialName  ');
      await tester.pump();
      expect(canSave(tester), isFalse);
      await tester.enterText(
        fields.at(1),
        double.parse(initialNumber).toString(),
      );
      await tester.pump();
      expect(canSave(tester), isFalse);
      await tester.enterText(fields.at(1), '');
      await tester.pump();
      expect(canSave(tester), isFalse);
      await tester.enterText(
        fields.at(1),
        '${double.parse(initialNumber) + 1}',
      );
      await tester.pump();
      expect(canSave(tester), isTrue);
      await tester.enterText(fields.at(1), initialNumber);
      await tester.pump();
      expect(canSave(tester), isFalse);
      if (kind == 'deposit' || kind == 'rollover') {
        final toggle = find.byType(Switch);
        await tester.ensureVisible(toggle);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        await tester.pump();
        await tester.pump();
        expect(canSave(tester), isTrue);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        await tester.pump();
        await tester.pump();
        expect(canSave(tester), isFalse);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('分类重命名需有效新名称，首尾空白和恢复原名禁用', (tester) async {
    await open(
      tester,
      (context) => showRenameAssetCategoryDialog(
        context,
        AssetCategory.custom('原名称', AssetType.cash),
      ),
    );
    await tester.pump();
    expect(canSave(tester), isFalse);
    await tester.enterText(find.byType(TextField), ' 新名称 ');
    await tester.pump();
    expect(canSave(tester), isTrue);
    await tester.enterText(find.byType(TextField), ' 原名称 ');
    await tester.pump();
    expect(canSave(tester), isFalse);
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    expect(canSave(tester), isFalse);
  });

  testWidgets('派息编辑只改税率可保存，恢复税率或数字格式变化后禁用', (tester) async {
    final original = dividend(amount: 1.25, shares: 10, tax: .1);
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
    await tester.pump();
    expect(canSave(tester), isFalse);
    await tester.enterText(find.byType(TextField).first, '1.250000');
    await tester.pump();
    expect(canSave(tester), isFalse);
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('trade-shares-group')),
        matching: find.byType(TextField),
      ),
      '11',
    );
    await tester.pump();
    expect(canSave(tester), isTrue);
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('trade-shares-group')),
        matching: find.byType(TextField),
      ),
      '10',
    );
    await tester.pump();
    expect(canSave(tester), isFalse);
    final menu = find.byType(AppFilterDropdown<double>);
    await tester.ensureVisible(menu);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('15.00%').last);
    await tester.pumpAndSettle();
    await tester.pump();
    expect(canSave(tester), isTrue);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('10.00%').last);
    await tester.pumpAndSettle();
    await tester.pump();
    expect(canSave(tester), isFalse);
  });

  testWidgets('共用表单禁用时点击不能调用保存', (tester) async {
    var saves = 0;
    await tester.pumpWidget(
      host(
        AppSheetForm(
          title: '表单',
          fields: const [Text('内容')],
          confirmText: '保存',
          confirmEnabled: false,
          onConfirm: () => saves++,
        ),
      ),
    );
    await tester.tap(find.text('保存'));
    await tester.pump();
    expect(saves, 0);
  });
}
