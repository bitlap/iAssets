import 'package:assets/config/app_config.dart';

import 'support/wallet_test_actions.dart';

import 'dart:convert';
import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/asset_category.dart';
import 'package:assets/services/asset_data_manager.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/widgets/asset/assets_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';
import 'support/pro_fixtures.dart';
import 'time_deposit_rollover_test.dart' show host, settleStorage;

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  setUp(() async {
    L10n.applyLanguage('en');
    for (final file in storage.listSync()) {
      file.deleteSync(recursive: true);
    }
    await SettingsService.reload();
    await setTestPro();
  });
  tearDown(() => L10n.applyLanguage('zh'));

  test(
    'all type pairs enforce the three input templates without data loss',
    () {
      final originals = <AssetBase>[
        CashAccount(id: 'cash', balance: 123.456),
        CurrentAccount(id: 'current', balance: 123.456),
        ProvidentFundAccount(id: 'providentFund', balance: 123.456),
        TimeDeposit(
          id: 'deposit',
          principal: 321,
          annualRate: 4.2,
          durationMonths: 7,
        ),
        WealthProduct(id: 'wealth', shares: 123, nav: 4.56),
      ];
      for (final original in originals) {
        original.createdAt = DateTime(2020);
        original.updatedAt = DateTime(2021);
        original.sortOrder = 7;
        original.currency = 'EUR';
        original.name = 'My asset';
        final snapshot = jsonEncode(original.toJson());
        for (final category in AssetCategory.builtIns) {
          final balanceTypes = {
            AssetType.cash,
            AssetType.current,
            AssetType.providentFund,
          };
          final allowed =
              original.type == category.calculationType ||
              (balanceTypes.contains(original.type) &&
                  balanceTypes.contains(category.calculationType));
          expect(category.accepts(original.type), allowed);
          if (!allowed) {
            expect(() => category.moveAsset(original), throwsArgumentError);
          } else {
            final moved = category.moveAsset(original);
            expect(
              moved.toJson()
                ..remove('type')
                ..remove('categoryId')
                ..remove('updatedAt'),
              original.toJson()
                ..remove('type')
                ..remove('categoryId')
                ..remove('updatedAt'),
            );
            expect(moved.categoryKey, category.id);
            expect(moved.type, category.calculationType);
            expect(moved.updatedAt!.isAfter(original.updatedAt!), isTrue);
          }
          expect(jsonEncode(original.toJson()), snapshot);
        }
      }
    },
  );

  Future<void> load(WidgetTester tester, List<AssetBase> assets) async {
    await tester.runAsync(() async {
      await IcloudStorage.saveAssets(assets);
      await AssetDataManager.saveCategoryState(AssetCategory.builtIns);
    });
    await tester.pumpWidget(host(const AssetsPage(currency: 'USD')));
    await settleStorage(tester);
  }

  for (final width in [390.0, 1194.0]) {
    testWidgets(
      'wallet opens an individual asset and moves it without changing its balance at $width',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 900);
        addTearDown(tester.view.reset);
        await load(tester, [
          CashAccount(id: 'a', name: 'Salary', balance: 100),
          CurrentAccount(id: 'b', name: 'Reserve', balance: 200),
        ]);
        await openWalletAsset(tester, 'a');
        expect(find.text(L10n.t('depositRollover')), findsNothing);
        await tapWalletAction(tester, AssetConfig.categoryMove);
        final label = AssetConfig.labelForCategory(
          AssetCategory.builtIns.firstWhere((c) => c.id == 'current'),
        );
        expect(find.text(label), findsWidgets);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          expect((await IcloudStorage.loadAssets()).first, isA<CashAccount>());
        });
        await openWalletAsset(tester, 'a');
        await tapWalletAction(tester, AssetConfig.categoryMove);
        await tester.tap(find.text(label).last);
        await settleStorage(tester);
        await tester.runAsync(() async {
          final saved = await IcloudStorage.loadAssets();
          expect(saved.map((a) => a.id), ['a', 'b']);
          expect((saved.first as CurrentAccount).balance, 100);
          expect((saved.last as CurrentAccount).balance, 200);
        });
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
