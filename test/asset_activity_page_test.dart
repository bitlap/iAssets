import 'dart:io';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/asset_activity.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/widgets/asset/asset_activity_page.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/core_fixtures.dart';
import 'time_deposit_rollover_test.dart' show host, settleStorage;

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  tearDown(() => L10n.applyLanguage('zh'));
  for (final brightness in Brightness.values) {
    testWidgets('操作记录手动重试提示实际结果，首次加载保持安静：$brightness', (tester) async {
      L10n.applyLanguage('zh');
      AppColors.applyBrightness(brightness);
      final state = File('${storage.path}/asset_sync_state.json');
      late String valid;
      await tester.runAsync(() async {
        await IcloudStorage.saveAssets([], restoredActivity: []);
        valid = await state.readAsString();
        await state.writeAsString('{invalid');
      });
      addTearDown(() => state.writeAsString(valid));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: const AssetActivityPage(),
        ),
      );
      await settleStorage(tester);
      expect(find.text(L10n.t('activityRetry')), findsOneWidget);
      expect(find.text(L10n.t('operationInvalidData')), findsNothing);
      // Disk I/O runs in real time. Pump without advancing the two-second
      // toast timer while waiting for the actual result of each retry.
      Future<void> retryAndWaitFor(String message) async {
        await tester.runAsync(
          () => tester.tap(find.text(L10n.t('activityRetry'))),
        );
        for (var i = 0; i < 250; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
          if (find.text(L10n.t(message)).evaluate().isNotEmpty) break;
        }
        await tester.pumpAndSettle();
      }

      await retryAndWaitFor('operationInvalidData');
      expect(find.text(L10n.t('operationInvalidData')), findsOneWidget);
      expect(find.text(L10n.t('operationCompleted')), findsNothing);
      await tester.runAsync(() => state.writeAsString(valid));
      await retryAndWaitFor('operationCompleted');
      expect(find.text(L10n.t('operationCompleted')), findsOneWidget);
      expect(find.text(L10n.t('operationInvalidData')), findsNothing);
      expect(find.text(L10n.t('activityRetry')), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text(L10n.t('operationCompleted')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('记录筛选、卡片和详情逐行使用统一间距并适配大字体', (tester) async {
    L10n.applyLanguage('zh');
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final asset = CashAccount(id: 'spacing', name: '新名称', balance: 200);
    final latestEdit = DateTime.now();
    await tester.runAsync(
      () => IcloudStorage.saveAssets(
        [asset],
        restoredActivity: [
          for (var i = 0; i < 2; i++)
            AssetActivity(
              id: 'spacing-$i',
              assetId: asset.id,
              action: 'edit',
              time: latestEdit.subtract(Duration(seconds: i)),
              before: {
                ...asset.toJson(),
                'name': '旧名称',
                '_categoryName': '旧分类',
              },
              after: {...asset.toJson(), '_categoryName': '新分类'},
            ),
        ],
      ),
    );
    for (final brightness in Brightness.values) {
      AppColors.applyBrightness(brightness);
      for (final width in [320.0, 1024.0]) {
        for (final scale in [1.0, 2.0]) {
          tester.view.physicalSize = Size(width, 2400);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.data(brightness),
              home: const AssetActivityPage(),
            ),
          );
          await settleStorage(tester);
          final cards = find.byType(ListTile);
          expect(
            find.descendant(
              of: cards.first,
              matching: find.textContaining(AppDateTime.timestamp(latestEdit)),
            ),
            findsOneWidget,
          );
          final first = tester.getRect(cards.first);
          final second = tester.getRect(cards.last);
          final chips = find.descendant(
            of: find.byKey(const ValueKey('asset-activity-actions')),
            matching: find.byType(FilterPill),
          );
          final chipRect = tester.getRect(chips.first);
          expect(first.top - chipRect.bottom, closeTo(8, .01));
          expect(chipRect.height, greaterThanOrEqualTo(44));
          final assetFilter = tester.getRect(
            find.byType(AppFilterDropdown<String>),
          );
          final timeFilter = tester.getRect(
            find.byType(AppFilterDropdown<int>),
          );
          expect(chipRect.top - timeFilter.bottom, closeTo(8, .01));
          if (width < 380 || scale > 1.3) {
            expect(timeFilter.top - assetFilter.bottom, closeTo(8, .01));
          }

          expect(second.top - first.bottom, closeTo(4, .01));
          final names = find.descendant(
            of: cards.first,
            matching: find.text('新名称'),
          );
          final rename = find.descendant(
            of: cards.first,
            matching: find.textContaining('旧名称 → 新名称'),
          );
          final category = find.descendant(
            of: cards.first,
            matching: find.textContaining('旧分类 → 新分类'),
          );
          expect(tester.getRect(names).top - first.top, closeTo(8, .01));
          expect(
            tester.getRect(rename).top - tester.getRect(names).bottom,
            closeTo(4, .01),
          );
          expect(
            tester.getRect(category).top - tester.getRect(rename).bottom,
            closeTo(4, .01),
          );
          await tester.tap(cards.first);
          await tester.pumpAndSettle();
          expect(
            find.textContaining(
              AppDateTime.timestamp(latestEdit, seconds: true),
            ),
            findsOneWidget,
          );
          final before = find.text(L10n.t('activityBefore'));
          final after = find.text(L10n.t('activityAfter'));
          final panels = find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration! as BoxDecoration).borderRadius ==
                    BorderRadius.circular(16),
          );
          final panel = tester.getRect(panels.first);
          expect(panel.top - tester.getRect(before).bottom, closeTo(8, .01));
          expect(tester.getRect(after).top - panel.bottom, closeTo(8, .01));
          final labels = find.descendant(
            of: panels.first,
            matching: find.byType(Row),
          );
          final snapshotValue = find.descendant(
            of: panels.first,
            matching: find.text('旧名称'),
          );
          expect(
            panel.right - tester.getRect(snapshotValue).right,
            closeTo(14, .01),
          );
          for (var i = 1; i < labels.evaluate().length; i++) {
            expect(
              tester.getRect(labels.at(i)).top -
                  tester.getRect(labels.at(i - 1)).bottom,
              closeTo(4, .01),
            );
          }
          expect(tester.takeException(), isNull);
        }
      }
    }
  });
  for (final brightness in Brightness.values) {
    testWidgets('资产和操作历史均为空时保留筛选：$brightness', (tester) async {
      L10n.applyLanguage('zh');
      AppColors.applyBrightness(brightness);
      await tester.runAsync(
        () => IcloudStorage.saveAssets([], restoredActivity: []),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: const AssetActivityPage(),
        ),
      );
      await settleStorage(tester);
      expect(find.text('操作记录'), findsOneWidget);
      final asset = find.byType(AppFilterDropdown<String>);
      final time = find.byType(AppFilterDropdown<int>);
      expect(
        tester
            .widget<AppFilterDropdown<String>>(asset)
            .items
            .map((i) => i.value),
        [null],
      );
      final range = tester.widget<AppFilterDropdown<int>>(time);
      expect(range.items.map((item) => item.value), [0, 30]);
      expect(range.value, 30);
      await tester.tap(time);
      await tester.pumpAndSettle();
      await tester.tap(find.text(L10n.t('activityAllTime')).last);
      await tester.pumpAndSettle();
      expect(tester.widget<AppFilterDropdown<int>>(time).value, 0);
      await tester.tap(find.widgetWithText(FilterPill, L10n.t('activityEdit')));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('activityEmpty')), findsOneWidget);
      expect(asset, findsOneWidget);
      expect(time, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    testWidgets('无操作记录的现有资产可筛选：$brightness', (tester) async {
      L10n.applyLanguage('zh');
      AppColors.applyBrightness(brightness);
      await tester.runAsync(() async {
        await IcloudStorage.saveAssets([
          CashAccount(id: 'baseline', name: '日常备用金', balance: 200),
          CurrentAccount(id: 'unnamed', balance: 100),
        ], restoredActivity: []);
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: const AssetActivityPage(assetId: 'baseline'),
        ),
      );
      await settleStorage(tester);
      final filter = find.byType(AppFilterDropdown<String>);
      final options = tester.widget<AppFilterDropdown<String>>(filter);
      expect(options.value, 'baseline');
      expect(options.items.map((item) => item.value), [
        null,
        'baseline',
        'unnamed',
      ]);
      await tester.tap(filter);
      await tester.pumpAndSettle();
      await tester.tap(find.text(L10n.t('current')).last);
      await tester.pumpAndSettle();
      expect(tester.widget<AppFilterDropdown<String>>(filter).value, 'unnamed');
      expect(find.text(L10n.t('activityEmpty')), findsOneWidget);
      await tester.runAsync(() async {
        expect(await IcloudStorage.loadAssetActivity(), isEmpty);
        expect(
          (await IcloudStorage.loadAssets(renewDeposits: false)).length,
          2,
        );
      });
      expect(tester.takeException(), isNull);
    });
  }
  for (final brightness in Brightness.values) {
    testWidgets('名称和分类修改直接显示前后变化：$brightness', (tester) async {
      L10n.applyLanguage('zh');
      final asset = CashAccount(id: 'summary', name: '新账户', balance: 200);
      await tester.runAsync(
        () => IcloudStorage.saveAssets(
          [asset],
          restoredActivity: [
            AssetActivity(
              id: 'rename',
              assetId: asset.id,
              action: 'edit',
              time: DateTime.now(),
              before: {
                ...asset.toJson(),
                'name': '旧账户',
                '_categoryName': '原分类',
              },
              after: {...asset.toJson(), '_categoryName': '新分类'},
            ),
          ],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: const AssetActivityPage(),
        ),
      );
      await settleStorage(tester);
      expect(find.textContaining('旧账户 → 新账户'), findsOneWidget);
      expect(find.textContaining('原分类 → 新分类'), findsOneWidget);
      expect(find.textContaining(r'$200.00 → $200.00'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  for (final brightness in Brightness.values) {
    testWidgets('同名资产合并筛选、金额不重复且类型单行滑动：$brightness', (tester) async {
      L10n.applyLanguage('zh');
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final assets = [
        CashAccount(id: 'same-1', name: '旅行基金', balance: 200, currency: 'CNY'),
        CashAccount(id: 'same-2', name: '旅行基金', balance: 300, currency: 'CNY'),
      ];
      await tester.runAsync(
        () => IcloudStorage.saveAssets(
          assets,
          restoredActivity: [
            for (final asset in assets)
              AssetActivity(
                id: 'edit-${asset.id}',
                assetId: asset.id,
                action: 'edit',
                time: DateTime.now(),
                before: {...asset.toJson(), 'balance': 100},
                after: asset.toJson(),
              ),
          ],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: const AssetActivityPage(assetId: 'same-2'),
        ),
      );
      await settleStorage(tester);
      final filter = tester.widget<AppFilterDropdown<String>>(
        find.byType(AppFilterDropdown<String>),
      );
      expect(filter.items.map((item) => item.value), [null, 'same-1']);
      expect(filter.value, 'same-1');
      expect(find.byType(ListTile), findsNWidgets(2));
      expect(find.text('¥100.00 → ¥200.00'), findsOneWidget);
      final row = find.byKey(const ValueKey('asset-activity-actions'));
      final chips = find.descendant(of: row, matching: find.byType(FilterPill));
      final y = tester.getTopLeft(chips.first).dy;
      for (final chip in chips.evaluate()) {
        expect(tester.getTopLeft(find.byWidget(chip.widget)).dy, y);
      }
      await tester.drag(row, const Offset(-900, 0));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('activityDelete')).hitTestable(), findsOneWidget);
      await tester.tap(find.text('¥100.00 → ¥200.00'));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('feeAmountLabel')), findsNWidgets(2));
      expect(find.text('¥100.00'), findsOneWidget);
      expect(find.text('¥200.00'), findsOneWidget);
      expect(find.text('100.00'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('操作详情的本金与净值使用快照币种前缀，利率和份额保留原格式', (tester) async {
    L10n.applyLanguage('zh');
    for (final asset in <AssetBase>[
      TimeDeposit(
        id: 'deposit-unit',
        principal: 1250,
        annualRate: 2.5,
        currency: 'HKD',
      ),
      WealthProduct(id: 'wealth-unit', shares: 10, nav: 2.5, currency: 'EUR'),
    ]) {
      await tester.runAsync(
        () => IcloudStorage.saveAssets(
          [asset],
          restoredActivity: [
            AssetActivity(
              id: asset.id,
              assetId: asset.id,
              action: 'create',
              time: DateTime.now(),
              after: asset.toJson(),
            ),
          ],
        ),
      );
      await tester.pumpWidget(host(const AssetActivityPage()));
      await settleStorage(tester);
      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();
      if (asset is TimeDeposit) {
        expect(find.text(r'HK$1,250.00'), findsWidgets);
        expect(find.text('2.50%'), findsOneWidget);
        expect(find.text(L10n.t('fieldAnnualRate')), findsNothing);
      } else {
        expect(find.text('€25.00'), findsOneWidget);
        expect(find.text('€2.50'), findsOneWidget);
        expect(find.text('10'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
  testWidgets('资产筛选保留历史资产且现有资产使用当前名称，不受记录筛选影响', (tester) async {
    L10n.applyLanguage('zh');
    final current = CashAccount(id: 'current', name: '新名称', balance: 200);
    final deleted = CashAccount(id: 'deleted', name: '已注销账户', balance: 100);
    await tester.runAsync(() async {
      await IcloudStorage.saveAssets(
        [current],
        restoredActivity: [
          AssetActivity(
            id: 'old-edit',
            assetId: 'current',
            action: 'edit',
            time: DateTime.now(),
            after: {...current.toJson(), 'name': '旧名称'},
          ),
          AssetActivity(
            id: 'old-delete',
            assetId: 'deleted',
            action: 'delete',
            time: DateTime(2000),
            before: deleted.toJson(),
          ),
        ],
      );
    });
    await tester.pumpWidget(host(const AssetActivityPage()));
    await settleStorage(tester);
    final filter = find.byType(AppFilterDropdown<String>);
    final options = tester.widget<AppFilterDropdown<String>>(filter);
    expect(options.items.map((item) => item.value), [
      null,
      'current',
      'deleted',
    ]);
    await tester.tap(filter);
    await tester.pumpAndSettle();
    expect(find.text('新名称'), findsWidgets);
    await tester.tap(find.text('已注销账户').last);
    await tester.pumpAndSettle();
    expect(tester.widget<AppFilterDropdown<String>>(filter).value, 'deleted');
    expect(find.text(L10n.t('activityEmpty')), findsOneWidget);
    final days = find.byType(AppFilterDropdown<int>);
    await tester.tap(days);
    await tester.pumpAndSettle();
    await tester.tap(find.text(L10n.t('activityAllTime')).last);
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    await tester.runAsync(() async {
      await IcloudStorage.saveAssets([], restoredActivity: []);
    });
    final refresh = tester
        .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
        .show();
    // 刷新动画完成后才开始读取文件，期间持续给真实 I/O 执行机会。
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      if (tester.widget<AppFilterDropdown<String>>(filter).items.length == 1) {
        break;
      }
    }
    await tester.pumpAndSettle();
    await refresh;
    expect(tester.widget<AppFilterDropdown<String>>(filter).value, isNull);
    expect(tester.takeException(), isNull);
  });
  testWidgets('资产记录筛选和详情支持全部语言的窄屏大字体', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.runAsync(() async {
      await IcloudStorage.saveAssets([], restoredActivity: []);
      await IcloudStorage.saveAssets([
        CashAccount(id: 'cash', name: '日常备用金', balance: 1200, currency: 'USD'),
      ]);
    });
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      await tester.pumpWidget(host(const AssetActivityPage()));
      await settleStorage(tester);
      expect(tester.takeException(), isNull, reason: language);
      expect(find.text(r'— → $1,200.00'), findsOneWidget, reason: language);
      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();
      expect(find.text(r'$1,200.00'), findsOneWidget, reason: language);
      await tester.ensureVisible(find.byType(TextField));
      expect(tester.takeException(), isNull, reason: '$language/详情');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
  for (final brightness in Brightness.values) {
    testWidgets(
      'deleted asset details and editable notes survive navigation in $brightness',
      (tester) async {
        L10n.applyLanguage('zh');
        AppColors.applyBrightness(brightness);
        tester.view.physicalSize = const Size(320, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.runAsync(() async {
          await IcloudStorage.saveAssets([], restoredActivity: []);
          await IcloudStorage.saveAssets([
            CashAccount(id: 'cash', name: '日常备用金', balance: 200),
          ]);
          await IcloudStorage.saveAssets([]);
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: const AssetActivityPage(),
          ),
        );
        await settleStorage(tester);
        await tester.tap(find.byType(ListTile).first);
        await tester.pumpAndSettle();
        expect(find.text('变更前'), findsOneWidget);
        await tester.ensureVisible(find.byType(TextField));
        final labelBounds = tester.getRect(
          find.text(L10n.t('activityNote')).last,
        );
        final inputBounds = tester.getRect(find.byType(TextField));
        expect(inputBounds.top - labelBounds.bottom, closeTo(6, .01));
        expect(
          tester
              .widget<TextField>(find.byType(TextField))
              .decoration!
              .labelText,
          isNull,
        );
        await tester.enterText(find.byType(TextField), '账户已停用');
        await tester.ensureVisible(find.text(L10n.t('btnSave')));
        await tester.pump();
        await tester.tap(find.text(L10n.t('btnSave')));
        for (var i = 0; i < 150 && find.text('操作记录').evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        await settleStorage(tester);
        expect(find.text('操作记录'), findsOneWidget);
        await tester.tap(find.byType(ListTile).first);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byType(TextField));
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          '账户已停用',
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }
}
