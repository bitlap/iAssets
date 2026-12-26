import 'package:assets/widgets/common/form_sheet.dart';
import 'package:assets/widgets/common/action_sheet.dart';

import 'dart:convert';
import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/asset_category.dart';
import 'package:assets/services/asset_data_manager.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/widgets/asset/asset_activity_page.dart';
import 'package:assets/widgets/asset/asset_card.dart';
import 'package:assets/widgets/asset/asset_category_sheet.dart';
import 'package:assets/widgets/asset/asset_details.dart';
import 'package:assets/widgets/asset/asset_movement_sheet.dart';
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
      await AssetDataManager.saveCategoryState(AssetCategory.builtIns, [
        'cash',
        'current',
        'timeDeposit',
        'wealthProduct',
        'providentFund',
      ]);
    });
    await tester.pumpWidget(
      host(const AssetsPage(stockTotalValue: 0, currency: 'USD')),
    );
    await settleStorage(tester);
    for (final type in ['cash', 'current', 'timeDeposit', 'wealthProduct']) {
      final section = find.byKey(ValueKey('section_$type'));
      if (section.evaluate().isNotEmpty) {
        await tester.ensureVisible(section);
        await tester.tap(section);
        await tester.pumpAndSettle();
      }
    }
  }

  Future<void> reorder(WidgetTester tester, int oldIndex, int newIndex) async {
    await tester.runAsync(() async {
      final callback =
          tester
                  .widget<SliverReorderableList>(
                    find.byType(SliverReorderableList),
                  )
                  .onReorderItem!
              as Future<void> Function(int, int);
      await callback(oldIndex, newIndex);
    });
    await tester.pumpAndSettle();
  }

  for (final width in [390.0, 1024.0]) {
    testWidgets(
      'locates offscreen assets and opens only supported details $width',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 700);
        addTearDown(tester.view.reset);
        final assets = [
          CashAccount(id: 'plain-cash', name: 'Cash', balance: 10),
          for (var i = 0; i < 24; i++)
            TimeDeposit(
              id: 'deposit-$i',
              name: 'Deposit $i',
              principal: 100,
              durationMonths: 12,
              annualRate: 2,
              startDate: DateTime.now(),
            ),
        ];
        await tester.runAsync(() => IcloudStorage.saveAssets(assets));
        final key = GlobalKey<AssetsPageState>();
        await tester.pumpWidget(
          host(AssetsPage(key: key, stockTotalValue: 0, currency: 'USD')),
        );
        await settleStorage(tester);
        final deposit = find.byKey(const ValueKey('asset_deposit-23'));
        expect(deposit, findsNothing);
        final first = key.currentState!.revealAsset('deposit-23');
        await tester.pumpAndSettle();
        await first;
        final detail = tester.widget<AssetDetails>(find.byType(AssetDetails));
        expect(detail.asset.id, 'deposit-23');
        expect(detail.embedded, width >= 840);
        expect(deposit, findsOneWidget);
        detail.onClose();
        await tester.pumpAndSettle();

        final second = key.currentState!.revealAsset('plain-cash');
        await tester.pumpAndSettle();
        await second;
        expect(find.byType(AssetDetails), findsNothing);
        final cash = find.byKey(const ValueKey('asset_plain-cash'));
        expect(cash.hitTestable(), findsOneWidget);
        expect(find.byType(AppFormSheet), findsNothing);
        await settleStorage(tester);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('drag changes persisted type and target category style', (
    tester,
  ) async {
    await load(tester, [
      CashAccount(id: 'a', name: 'Savings', balance: 123.45),
      CurrentAccount(id: 'b'),
    ]);
    final card = find.byKey(const ValueKey('asset_a'));
    expect(find.byTooltip(L10n.t('assetActions')), findsWidgets);
    await reorder(tester, 1, 3);
    final frame = tester.widget<AssetCardFrame>(
      find.descendant(of: card, matching: find.byType(AssetCardFrame)),
    );
    final target = AssetCategory.builtIns.firstWhere((c) => c.id == 'current');
    expect(frame.categoryColor, assetCategoryColor(target));
    await tester.runAsync(() async {
      final saved = (await IcloudStorage.loadAssets()).firstWhere(
        (a) => a.id == 'a',
      );
      expect(saved, isA<CurrentAccount>());
      expect((saved as CurrentAccount).balance, 123.45);
      expect(saved.id, 'a');
      expect(saved.categoryKey, 'current');
    });
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final width in [390.0, 1194.0]) {
    testWidgets('asset actions and read-only details at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.display.size = tester.view.physicalSize;
      addTearDown(tester.view.display.resetSize);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await load(tester, [
        CashAccount(id: 'wallet', name: 'Travel wallet', balance: 120),
        TimeDeposit(
          id: 'deposit',
          name: 'Fixed savings',
          principal: 12800,
          annualRate: 3.15,
        ),
        WealthProduct(id: 'wealth', name: 'Fund', shares: 123, nav: 1.25),
      ]);

      Future<void> showCard(String id, String category) async {
        final card = find.byKey(ValueKey('asset_$id'));
        if (card.evaluate().isEmpty) {
          final heading = find.byKey(ValueKey('section_$category'));
          await tester.ensureVisible(heading);
          await tester.tap(heading);
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(card);
      }

      await showCard('wallet', 'cash');
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('asset_wallet')),
          matching: find.text('Travel wallet'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AssetDetails), findsNothing);
      expect(find.text(L10n.t('titleEditCash')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('asset-actions-wallet')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(L10n.t('assetEdit')));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('titleEditCash')), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      for (final (id, category, name, label) in [
        ('deposit', 'timeDeposit', 'Fixed savings', 'depositMaturityAmount'),
        ('wealth', 'wealthProduct', 'Fund', 'fieldNav'),
      ]) {
        await showCard(id, category);
        await tester.tap(
          find.descendant(
            of: find.byKey(ValueKey('asset_$id')),
            matching: find.text(name),
          ),
        );
        await tester.pumpAndSettle();
        final details = find.byType(AssetDetails);
        expect(tester.widget<AssetDetails>(details).embedded, width >= 840);
        expect(
          find.descendant(of: details, matching: find.text(L10n.t(label))),
          findsOneWidget,
        );
        expect(
          find.descendant(of: details, matching: find.byType(TextField)),
          findsNothing,
        );
        final close = width >= 840
            ? find.byType(BackButton)
            : find.byIcon(Icons.close);
        await tester.tap(find.descendant(of: details, matching: close));
        await tester.pumpAndSettle();
        expect(details, findsNothing);
      }

      await showCard('deposit', 'timeDeposit');
      await tester.tap(find.byKey(const ValueKey('asset-movement-deposit')));
      await tester.pumpAndSettle();
      final movement = find.byType(AssetMovementSheet);
      final close = width >= 840
          ? find.byType(BackButton)
          : find.byIcon(Icons.close);
      await tester.tap(find.descendant(of: movement, matching: close));
      await tester.pumpAndSettle();
      expect(movement, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await drainTestStorage(tester);
    });
    testWidgets(
      'change category filters templates, cancels safely and saves at width $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.display.size = tester.view.physicalSize;
        addTearDown(tester.view.display.resetSize);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await load(tester, [CashAccount(id: 'a', balance: 123.45)]);
        final file = File('${storage.path}/assets.json');
        final original = file.readAsStringSync();
        Future<void> openPicker() async {
          await tester.tap(find.byKey(const ValueKey('asset-actions-a')));
          await tester.pumpAndSettle();
          final panel = find.byType(AppActionSheet);
          expect(tester.getSize(panel).width, closeTo(280, .01));
          final items = tester.widgetList<AppSheetAction>(
            find.descendant(of: panel, matching: find.byType(AppSheetAction)),
          );
          expect(items.map((item) => item.title), [
            L10n.t('assetEdit'),
            L10n.t('assetCategoryMove'),
          ]);
          expect(items.map((item) => item.icon), [
            Icons.edit_outlined,
            Icons.category_outlined,
          ]);
          expect(items.every((item) => item.compact), isTrue);
          await tester.tap(find.text(L10n.t('assetCategoryMove')));
          await tester.pumpAndSettle();
        }

        await openPicker();
        expect(
          find.byKey(const ValueKey('move_category_current')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('move_category_providentFund')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('move_category_cash')), findsNothing);
        expect(
          find.byKey(const ValueKey('move_category_timeDeposit')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('move_category_wealthProduct')),
          findsNothing,
        );
        expect(
          tester
              .getSize(
                width >= 600
                    ? find.byType(AppSheetDialog)
                    : find.byType(BottomSheet),
              )
              .width,
          width >= 600 ? 560 : width,
        );
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
        expect(file.readAsStringSync(), original);
        await openPicker();
        await tester.tap(find.byKey(const ValueKey('move_category_current')));
        await settleStorage(tester);
        await tester.runAsync(() async {
          final moved = (await IcloudStorage.loadAssets()).single;
          expect(moved, isA<CurrentAccount>());
          expect(moved.categoryKey, 'current');
          expect(moved.id, 'a');
          expect((moved as CurrentAccount).balance, 123.45);
        });
        if (width == 1194) {
          expect(
            find.descendant(
              of: find.byType(AssetActivityPage),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is AssetActivityCard &&
                    widget.record.action == 'move',
              ),
            ),
            findsOneWidget,
          );
        }
        await tester.tap(find.byKey(const ValueKey('section_current')));
        await tester.pumpAndSettle();
        final frame = tester.widget<AssetCardFrame>(
          find.descendant(
            of: find.byKey(const ValueKey('asset_a')),
            matching: find.byType(AssetCardFrame),
          ),
        );
        final target = AssetCategory.builtIns.firstWhere(
          (c) => c.id == 'current',
        );
        expect(frame.categoryColor, assetCategoryColor(target));
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'drag moves compatible cards in both directions and inserts at destination position',
    (tester) async {
      await load(tester, [
        CashAccount(id: 'a', balance: 100),
        CurrentAccount(id: 'b', balance: 200),
      ]);
      // [cash header, a, current header, b] -> [cash header, current header, b, a]
      await reorder(tester, 1, 3);
      await tester.runAsync(() async {
        final saved = await IcloudStorage.loadAssets();
        expect(saved.map((a) => a.id), ['b', 'a']);
        expect(saved.every((a) => a is CurrentAccount), isTrue);
      });
      // 反向移入已有资产且填写模板兼容的分类。
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await load(tester, [CashAccount(id: 'a'), CurrentAccount(id: 'b')]);
      await reorder(tester, 3, 1);
      await tester.runAsync(() async {
        final saved = await IcloudStorage.loadAssets();
        expect(saved.map((a) => a.id), ['b', 'a']);
        expect(saved.every((a) => a is CashAccount), isTrue);
      });
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('incompatible drag warns and keeps stored assets unchanged', (
    tester,
  ) async {
    await load(tester, [
      CashAccount(id: 'a', balance: 100),
      TimeDeposit(id: 'b', principal: 200),
    ]);
    final file = File('${storage.path}/assets.json');
    final before = file.readAsStringSync();
    await reorder(tester, 1, 3);
    expect(find.text(L10n.t('toastCrossSection')), findsOneWidget);
    expect(file.readAsStringSync(), before);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('failed move keeps the original card and supports retry', (
    tester,
  ) async {
    await load(tester, [
      CashAccount(id: 'a', balance: 100),
      CurrentAccount(id: 'b', balance: 200),
    ]);
    final file = File('${storage.path}/asset_state.json');
    final backup = '${storage.path}/assets-backup.json';
    final before = file.readAsStringSync();
    file.renameSync(backup);
    final blocker = Directory(file.path)..createSync();
    await reorder(tester, 1, 3);
    expect(find.text(L10n.t('operationStorageError')), findsOneWidget);
    final frame = tester.widget<AssetCardFrame>(
      find.descendant(
        of: find.byKey(const ValueKey('asset_a')),
        matching: find.byType(AssetCardFrame),
      ),
    );
    expect(
      frame.categoryColor,
      assetCategoryColor(AssetCategory.builtIns.first),
    );
    blocker.deleteSync();
    File(backup).renameSync(file.path);
    expect(file.readAsStringSync(), before);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await reorder(tester, 1, 3);
    await tester.runAsync(() async {
      final moved = (await IcloudStorage.loadAssets()).firstWhere(
        (a) => a.id == 'a',
      );
      expect(moved, isA<CurrentAccount>());
      expect((moved as CurrentAccount).balance, 100);
    });
    expect(
      storage.listSync().where((file) => file.path.endsWith('.tmp')),
      isEmpty,
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('only deposits offer reminders or rollover alongside editing', (
    tester,
  ) async {
    await load(tester, [
      WealthProduct(id: 'w'),
      TimeDeposit(id: 'future', startDate: DateTime.now()),
    ]);
    expect(find.byTooltip(L10n.t('assetActions')), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('asset-actions-w')));
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('assetEdit')), findsOneWidget);
    expect(find.text(L10n.t('reminderTitle')), findsNothing);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await load(tester, [TimeDeposit(id: 'matured', startDate: DateTime(2020))]);
    expect(find.byTooltip(L10n.t('assetActions')), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
