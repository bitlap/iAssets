import 'package:assets/utils/currency_util.dart';
import 'package:assets/widgets/common/record_card_frame.dart';
import 'package:assets/widgets/stock/market_badges.dart';
import 'package:assets/config/institution.dart';
import 'package:assets/widgets/asset/institution_picker.dart';

import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/asset_activity.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/widgets/asset/asset_activity_page.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';
import 'time_deposit_rollover_test.dart' show host, settleStorage;

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  tearDown(() => L10n.applyLanguage('zh'));
  for (final brightness in Brightness.values) {
    testWidgets('变更记录手动重试提示实际结果，首次加载保持安静：$brightness', (tester) async {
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
  testWidgets('转入账户筛选也显示同一条转移，两边快照可查', (tester) async {
    L10n.applyLanguage('zh');
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 900);
    addTearDown(tester.view.reset);
    final source = CurrentAccount(
      id: 'transfer-source',
      name: '备用金',
      balance: 100,
    );
    final target = CashAccount(id: 'transfer-target', name: '生活费', balance: 50);
    await tester.runAsync(
      () => IcloudStorage.saveAssets(
        [source, target],
        restoredActivity: [
          AssetActivity(
            id: 'one-movement',
            assetId: source.id,
            action: 'transfer',
            time: DateTime.now(),
            before: {...source.toJson(), 'balance': 120},
            after: source.toJson(),
            destinationBefore: {...target.toJson(), 'balance': 30},
            destinationAfter: target.toJson(),
            movementAmount: '20',
          ),
        ],
      ),
    );
    await tester.pumpWidget(host(AssetActivityPage(assetId: target.id)));
    await settleStorage(tester);
    final card = find.byType(AssetActivityCard);
    expect(card, findsOneWidget);
    expect(find.text('备用金 → 生活费'), findsOneWidget);
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('movementSource')), findsOneWidget);
    expect(find.text(L10n.t('movementDestination')), findsOneWidget);
    expect(find.textContaining('备用金 · '), findsOneWidget);
    expect(find.textContaining('生活费 · '), findsOneWidget);
  });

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
          final cards = find.byType(AssetActivityCard);
          expect(
            find.descendant(
              of: cards.first,
              matching: find.textContaining(
                AppDateTime.timestamp(latestEdit, seconds: true),
              ),
            ),
            findsNothing,
          );
          final first = tester.getRect(cards.first);
          final second = tester.getRect(cards.last);
          final search = tester.getRect(
            find.byKey(const ValueKey('activity-search')),
          );
          final action = tester.getRect(
            find.byKey(const ValueKey('asset-activity-actions')),
          );
          final assetFilter = tester.getRect(
            find.byType(AppFilterDropdown<String>),
          );
          final timeFilter = tester.getRect(
            find.byType(AppFilterDropdown<int>),
          );
          expect(
            assetFilter.top - search.bottom,
            closeTo(AppLayout.sectionGap, .01),
          );
          expect(
            action.top - assetFilter.bottom,
            closeTo(AppLayout.sectionGap, .01),
          );
          if (width == 320 && scale > 1) {
            expect(
              timeFilter.top - action.bottom,
              closeTo(AppLayout.sectionGap, .01),
            );
          } else {
            expect(action.top, timeFilter.top);
            expect(action.height, timeFilter.height);
            expect(action.width, closeTo(timeFilter.width, .01));
          }
          final month = tester.getRect(
            find.text(DateFormat.yMMMM(L10n.intlLocale).format(latestEdit)),
          );
          expect(first.top - month.bottom, closeTo(AppLayout.sectionGap, .01));
          if (DateUtils.isSameMonth(
            latestEdit,
            latestEdit.subtract(const Duration(seconds: 1)),
          )) {
            expect(
              second.top - first.bottom,
              closeTo(AppLayout.listItemGap, .01),
            );
          }
          expect(
            find.descendant(
              of: cards.first,
              matching: find.byType(RecordCardFrame),
            ),
            findsOneWidget,
          );
          await tester.tap(cards.first);
          await tester.pumpAndSettle();
          expect(
            find.text(AppDateTime.timestamp(latestEdit, seconds: true)),
            findsOneWidget,
          );
          expect(find.text('旧名称 → 新名称'), findsOneWidget);
          expect(find.text('旧分类 → 新分类'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('activity-snapshot')),
            findsOneWidget,
          );
          expect(find.text(L10n.t('activitySaveNote')), findsOneWidget);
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
      expect(find.text('变更记录'), findsOneWidget);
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
      await tester.tap(find.byKey(const ValueKey('asset-activity-actions')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(L10n.t('activityEdit')).last);
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('activityEmpty')), findsOneWidget);
      expect(asset, findsOneWidget);
      expect(time, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    testWidgets('无变更记录的现有资产可筛选：$brightness', (tester) async {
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
      expect(find.text('新账户'), findsWidgets);
      expect(find.text('原分类'), findsWidgets);
      expect(find.text('新分类'), findsWidgets);
      await tester.tap(find.byType(AssetActivityCard));
      await tester.pumpAndSettle();
      expect(find.text('旧账户 → 新账户'), findsOneWidget);
      expect(find.text('原分类 → 新分类'), findsOneWidget);
      expect(find.textContaining(r'$200.00 → $200.00'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  for (final brightness in Brightness.values) {
    testWidgets('同名资产合并筛选、对比金额且可按操作过滤：$brightness', (tester) async {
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
      expect(find.byType(AssetActivityCard), findsNWidgets(2));
      expect(find.text('¥200.00'), findsOneWidget);
      expect(find.text('+¥100.00'), findsOneWidget);
      final row = find.byKey(const ValueKey('asset-activity-actions'));
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('activityDelete')), findsOneWidget);
      await tester.tap(find.text(L10n.t('activityEdit')).last);
      await tester.pumpAndSettle();
      expect(find.byType(AssetActivityCard), findsNWidgets(2));
      await tester.tap(find.text('¥200.00'));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('activityNewBalance')), findsOneWidget);
      expect(find.text(L10n.t('activityOldBalance')), findsOneWidget);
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
      await tester.tap(find.byType(AssetActivityCard).first);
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
    expect(find.byType(AssetActivityCard), findsOneWidget);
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
  testWidgets('变更记录不显示顶部货币和机构行，摘要与图标纵向居中', (tester) async {
    L10n.applyLanguage('zh');
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(440, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final cash = CashAccount(
      id: 'layout',
      name: '工资卡',
      balance: 200,
      currency: 'CNY',
      institutionId: 'CMB',
    );
    await tester.pumpWidget(
      host(
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Align(
              alignment: Alignment.topCenter,
              child: AssetActivityCard(
                record: AssetActivity(
                  id: 'layout',
                  assetId: cash.id,
                  action: 'edit',
                  time: DateTime.now(),
                  before: {...cash.toJson(), 'balance': 100},
                  after: cash.toJson(),
                ),
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(CurrencyBadge), findsNothing);
    expect(find.text(Institution.label('CMB')), findsNothing);
    final icon = tester.getRect(find.byType(InstitutionIcon));
    final amounts = tester.getRect(find.byType(Table));
    expect(amounts.left, greaterThan(icon.right));
    expect(amounts.center.dy, closeTo(icon.center.dy, .01));
    expect(icon.width, RecordCardFrame.logoSize);
    expect(
      tester.getCenter(find.byType(RecordCardFrame)).dy,
      closeTo(tester.getRect(find.byType(AssetActivityCard)).center.dy, .01),
    );
    final title = tester.getRect(find.text('工资卡'));
    final subtitle = tester.getRect(find.text('编辑 · 现金'));
    expect((title.top + subtitle.bottom) / 2, closeTo(icon.center.dy, .01));
    // 与钱包记录一致：名称和副标题都使用 1.2 倍行高，避免两行字整体偏移。
    expect(tester.widget<Text>(find.text('工资卡')).style?.height, 1.2);
    expect(tester.widget<Text>(find.text('编辑 · 现金')).style?.height, 1.2);
    expect(
      title.height,
      closeTo(RecordCardFrame.titleStyle.fontSize! * 1.2, 1),
    );
    expect(subtitle.height, closeTo(11 * 1.2, 1));
    expect(title.top - icon.top, closeTo(icon.bottom - subtitle.bottom, .01));
    expect(tester.takeException(), isNull);
  });
  testWidgets('变更前后内容同字号同字重，标签与内容分别对齐', (tester) async {
    L10n.applyLanguage('zh');
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final width in [320.0, 600.0]) {
      tester.view.physicalSize = Size(width, 1000);
      final asset = CashAccount(id: 'align', name: '新名称', balance: 200);
      await tester.runAsync(
        () => IcloudStorage.saveAssets(
          [asset],
          restoredActivity: [
            AssetActivity(
              id: 'align-record',
              assetId: asset.id,
              action: 'move',
              time: DateTime.now(),
              before: {
                ...asset.toJson(),
                'categoryId': 'old',
                '_categoryName': '原分类名称',
              },
              after: {
                ...asset.toJson(),
                'categoryId': 'new',
                '_categoryName': '目标分类',
              },
            ),
          ],
        ),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(host(const AssetActivityPage()));
      await settleStorage(tester);
      final card = find.byType(AssetActivityCard);
      Finder text(String value) =>
          find.descendant(of: card, matching: find.text(value));
      final oldStyle = tester.widget<Text>(text('原分类名称')).style!;
      final newStyle = tester.widget<Text>(text('目标分类')).style!;
      expect(
        tester.getRect(text('目标分类')).top - tester.getRect(text('原分类名称')).bottom,
        closeTo(AppLayout.listItemGap, .01),
      );
      expect(oldStyle.fontSize, newStyle.fontSize);
      expect(oldStyle.fontWeight, newStyle.fontWeight);
      expect(oldStyle.color, isNot(newStyle.color));
      expect(
        tester.getRect(text('原分类')).left,
        tester.getRect(text('新分类')).left,
      );
      expect(
        tester.getRect(text('原分类名称')).right,
        tester.getRect(text('目标分类')).right,
      );
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('搜索当前与历史名称、原机构别名和备注，跨币种不显示变动', (tester) async {
    L10n.applyLanguage('zh');
    final cash = CashAccount(
      id: 'wallet',
      name: '现名',
      balance: 123,
      currency: 'USD',
    );
    final now = DateTime.now();
    await tester.runAsync(
      () => IcloudStorage.saveAssets(
        [cash],
        restoredActivity: [
          AssetActivity(
            id: 'curr',
            assetId: cash.id,
            action: 'edit',
            time: now,
            note: 'Bonus',
            before: {
              ...cash.toJson(),
              'currency': 'CNY',
              'institutionId': 'CMB',
              'name': '工资卡',
            },
            after: {...cash.toJson(), 'name': '曾用名'},
          ),
          AssetActivity(
            id: 'unrelated',
            assetId: 'other',
            action: 'delete',
            time: now,
            before: CashAccount(id: 'other', name: '日常').toJson(),
          ),
        ],
      ),
    );
    await tester.pumpWidget(host(const AssetActivityPage()));
    await settleStorage(tester);
    expect(find.byType(AssetActivityCard), findsNWidgets(2));
    final search = find.byKey(const ValueKey('activity-search'));
    for (final term in [
      '现名',
      '工资卡',
      '曾用名',
      '招行',
      'China Merchants Bank',
      ' bonus ',
    ]) {
      await tester.enterText(search, term);
      await tester.pumpAndSettle();
      expect(find.byType(AssetActivityCard), findsOneWidget, reason: term);
      expect(find.text('变更前 · CNY'), findsOneWidget, reason: term);
    }
    expect(find.text('¥123.00'), findsOneWidget);
    expect(find.text(r'$123.00'), findsOneWidget);
    expect(find.text('变动'), findsNothing);
    await tester.tap(find.byType(AssetActivityCard));
    await tester.pumpAndSettle();
    expect(find.text('¥123.00 · CNY'), findsOneWidget);
    expect(find.text('余额变动'), findsNothing);
    expect(find.text('工资卡 → 曾用名'), findsOneWidget);
  });
  testWidgets('转存按本金比较，列表和详情都遵循隐藏金额设置', (tester) async {
    L10n.applyLanguage('zh');
    final hidden = PrivacyService.instance.hideAmounts;
    final original = hidden.value;
    addTearDown(() => hidden.value = original);
    hidden.value = false;
    final now = DateTime.now();
    final term = TimeDeposit(
      id: 'savings',
      name: '教育储备',
      currency: 'CNY',
      principal: 50900,
      annualRate: 1.8,
      startDate: now,
    );
    await tester.runAsync(
      () => IcloudStorage.saveAssets(
        [term],
        restoredActivity: [
          AssetActivity(
            id: 'renewal',
            assetId: term.id,
            action: 'renew',
            time: now,
            before: {
              ...term.toJson(),
              'principal': 50000,
              'startDate': DateTime(
                now.year - 1,
                now.month,
                now.day,
              ).toIso8601String(),
            },
            after: term.toJson(),
          ),
        ],
      ),
    );
    await tester.pumpWidget(host(const AssetActivityPage()));
    await settleStorage(tester);
    for (final detail in [false, true]) {
      if (detail) {
        await tester.tap(find.byType(AssetActivityCard));
        await tester.pumpAndSettle();
        expect(find.text('¥50,000.00'), findsOneWidget);
      }
      expect(find.text('¥50,900.00'), findsOneWidget);
      expect(find.text('+¥900.00'), findsOneWidget);
      hidden.value = true;
      await tester.pumpAndSettle();
      expect(find.textContaining('¥'), findsNothing);
      expect(find.text('••••'), findsWidgets);
      hidden.value = false;
      await tester.pumpAndSettle();
    }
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
        CashAccount(
          id: 'cash',
          name: '日常备用金',
          balance: 1200,
          currency: 'USD',
          institutionId: 'CMB',
        ),
      ]);
    });
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      await tester.pumpWidget(host(const AssetActivityPage()));
      await settleStorage(tester);
      expect(tester.takeException(), isNull, reason: language);
      expect(
        find.text(CurrencyUtil.formatMoney(1200, 'USD')),
        findsOneWidget,
        reason: language,
      );
      expect(find.byType(CurrencyBadge), findsNothing, reason: language);
      expect(
        find.text(Institution.label('CMB')),
        findsNothing,
        reason: language,
      );
      final icon = tester.getRect(find.byType(InstitutionIcon));
      final name = tester.getRect(find.text('日常备用金'));
      expect(
        L10n.isRtl ? name.right < icon.left : name.left > icon.right,
        isTrue,
        reason: language,
      );
      await tester.tap(find.byType(AssetActivityCard).first);
      await tester.pumpAndSettle();
      expect(
        find.text(CurrencyUtil.formatMoney(1200, 'USD')),
        findsOneWidget,
        reason: language,
      );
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
        await tester.tap(find.byType(AssetActivityCard).first);
        await tester.pumpAndSettle();
        expect(find.text('删除前'), findsOneWidget);
        await tester.ensureVisible(find.byType(TextField));
        final labelBounds = tester.getRect(
          find.text(L10n.t('activityNote')).last,
        );
        final inputBounds = tester.getRect(find.byType(TextField));
        expect(
          inputBounds.top - labelBounds.bottom,
          closeTo(AppLayout.sectionGap, .01),
        );
        expect(
          tester
              .widget<TextField>(find.byType(TextField))
              .decoration!
              .labelText,
          isNull,
        );
        await tester.enterText(find.byType(TextField), '账户已停用');
        await tester.ensureVisible(find.text(L10n.t('activitySaveNote')));
        await tester.pump();
        await tester.tap(find.text(L10n.t('activitySaveNote')));
        for (var i = 0; i < 150 && find.text('变更记录').evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        await settleStorage(tester);
        expect(find.text('变更记录'), findsOneWidget);
        await tester.tap(find.byType(AssetActivityCard).first);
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
