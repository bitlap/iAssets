import 'dart:async';

import 'package:assets/widgets/common/portfolio_panes.dart';
import 'package:assets/widgets/common/portfolio_summary_content.dart';
import 'package:assets/widgets/common/data_load_status.dart';

import 'support/material_finders.dart';

import 'package:assets/widgets/asset/asset_activity_page.dart';
import 'package:assets/widgets/asset/asset_card.dart';
import 'package:assets/l10n/l10n.dart';

import 'dart:io';

import 'package:assets/models/asset_account.dart';
import 'package:assets/models/asset_category.dart';
import 'package:assets/services/asset_data_manager.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/widgets/asset/assets_page.dart';
import 'package:assets/widgets/common/app_tap_surface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));

  testWidgets('资产首次读取和后台刷新使用统一状态并保留已有金额', (tester) async {
    await tester.runAsync(() async {
      await IcloudStorage.saveAssets([
        CashAccount(id: 'refresh-balance', currency: 'USD', balance: 125),
      ]);
    });
    final gate = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AssetsPage(
            stockTotalValue: 0,
            currency: 'USD',
            onRefreshCrypto: () => gate.future,
          ),
        ),
      ),
    );
    expect(find.text(L10n.t('dataReading')), findsOneWidget);
    await drainTestStorage(tester, waitForSpinner: true);
    final amount = find.descendant(
      of: find.byType(PortfolioSummaryContent),
      matching: find.text(r'$125.00'),
    );
    expect(amount, findsOneWidget);
    final refresh = tester
        .widget<PortfolioPanes>(find.byType(PortfolioPanes))
        .onRefresh();
    await tester.pump();
    expect(find.text(L10n.t('dataRefreshing')), findsOneWidget);
    expect(amount, findsOneWidget);
    gate.complete();
    await drainTestStorage(tester, waitForSpinner: true);
    await refresh;
    expect(find.text(L10n.t('dataRefreshing')), findsNothing);
    expect(amount, findsOneWidget);
  });

  testWidgets('主要分类间隔 8 点、内部卡片 4 点，窄屏大字自然撑高', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 2000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      await IcloudStorage.saveAssets([
        CashAccount(id: 'cash'),
        CurrentAccount(id: 'current'),
        TimeDeposit(id: 'deposit'),
      ]);
      await AssetDataManager.saveCategoryState(AssetCategory.builtIns, [
        'cash',
        'current',
        'timeDeposit',
        'wealthProduct',
        'providentFund',
      ]);
    });
    for (final sample in [
      for (final width in [320.0, 1024.0])
        for (final scale in [1.0, 2.0, 3.0]) (width, scale),
    ]) {
      tester.view.physicalSize = Size(sample.$1, 2000);
      final scale = sample.$2;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: const Scaffold(
              body: AssetsPage(stockTotalValue: 0, currency: 'USD'),
            ),
          ),
        ),
      );
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
        if (find.byType(DataLoadStatus).evaluate().isEmpty) break;
      }
      Finder surface(String id) => find.descendant(
        of: find.byKey(ValueKey('section_$id')),
        matching: find.byType(AppTapSurface),
      );
      expect(
        tester.state<AssetsPageState>(find.byType(AssetsPage)).headerSubtitle,
        endsWith('-'),
        reason: '只读取本地资产，不应更新外部估值请求时间',
      );
      final heading = tester.getRect(
        find.byKey(const ValueKey('asset-list-heading')),
      );
      final headingText = tester.getRect(
        find.text('${L10n.t('assetListTitle')}(3)'),
      );
      expect(heading.left, 16);
      if (scale == 1 && sample.$1 == 1024) {
        expect(heading.height, closeTo(headingText.height, .01));
        expect(headingText.center.dy, closeTo(heading.center.dy, .01));
      }
      final cash = tester.getRect(surface('cash'));
      final current = tester.getRect(surface('current'));
      expect(cash.left, heading.left);
      expect(cash.right, heading.right);
      expect(cash.top - heading.bottom, closeTo(8, .01));
      expect(current.top - cash.bottom, closeTo(8, .01));
      expect(cash.height, greaterThanOrEqualTo(44));
      if (scale == 1 && sample.$1 == 1024) {
        Rect categoryText(String id) => tester.getRect(
          find.descendant(of: surface(id), matching: find.byType(Text)).first,
        );
        final firstText = categoryText('cash');
        final secondText = categoryText('current');
        expect(firstText.center.dy, closeTo(cash.center.dy, .01));
        expect(secondText.center.dy, closeTo(current.center.dy, .01));
      }
      await tester.tap(surface('cash'));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(surface('cash')).top - heading.bottom,
        closeTo(8, .01),
      );
      expect(find.byKey(const ValueKey('asset_cash')), findsOneWidget);
      final card = find.descendant(
        of: find.byKey(const ValueKey('asset_cash')),
        matching: find.byType(AssetCardFrame),
      );
      final activity = find.byType(AssetActivityPage);
      final entry = find.byKey(const ValueKey('asset-activity'));
      if (scale == 1 && sample.$1 == 1024) {
        expect(entry, findsNothing);
        final right = tester.getRect(activity);
        expect(right.left, greaterThan(cash.right));
        expect(tester.getRect(card).right, lessThan(right.left));
        expect(
          find.descendant(
            of: activity,
            matching: find.byType(AssetActivityCard),
          ),
          findsNWidgets(3),
        );
        final search = find.byKey(const ValueKey('activity-search'));
        expect(tester.getRect(search).left, greaterThan(right.left));
        expect(
          tester.getRect(find.byType(AssetActivityCard).first).right,
          lessThan(right.right),
        );
        await tester.enterText(search, 'unmatched');
        await tester.pumpAndSettle();
        expect(find.byType(AssetActivityCard), findsNothing);
        expect(find.byKey(const ValueKey('asset_cash')), findsOneWidget);
        await tester.enterText(search, '');
        await tester.pumpAndSettle();
        expect(find.byType(AssetActivityCard), findsNWidgets(3));
        await tester.tap(surface('current'));
        await tester.pumpAndSettle();
        expect(tester.getRect(activity), right);
        expect(find.byKey(const ValueKey('asset_cash')), findsOneWidget);
      } else {
        expect(activity, findsNothing);
        expect(entry, findsOneWidget);
        final label = L10n.t('activityTitle');
        final icon = find.descendant(
          of: entry,
          matching: find.byIcon(Icons.history),
        );
        expect(icon, findsOneWidget);
        if (sample.$1 == 320 && scale == 1) {
          expect(tester.widget<Text>(find.text(label)).maxLines, 1);
        } else if (sample.$1 == 320 && scale == 3) {
          expect(find.text(label), findsNothing);
          expect(tester.widget<Icon>(icon).semanticLabel, label);
          expect(findTooltip(label), findsOneWidget);
        }
      }
      expect(
        tester.getRect(card).top - tester.getRect(surface('cash')).bottom,
        closeTo(4, .01),
      );
      expect(
        tester.getRect(surface('current')).top - tester.getRect(card).bottom,
        closeTo(8, .01),
      );
      if (sample.$1 == 320 && scale == 3) {
        await tester.ensureVisible(entry);
        await tester.pumpAndSettle();
        await tester.tap(entry);
        await drainTestStorage(tester);
        await tester.pumpAndSettle();
        expect(activity, findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'category reordering uses adjusted destination in both directions',
    (tester) async {
      await tester.runAsync(() async {
        await IcloudStorage.saveAssets([
          CashAccount(id: 'cash'),
          CurrentAccount(id: 'current'),
          TimeDeposit(id: 'deposit'),
        ]);
        await AssetDataManager.saveCategoryState(AssetCategory.builtIns, [
          'cash',
          'current',
          'timeDeposit',
          'wealthProduct',
          'providentFund',
        ]);
      });
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: AssetsPage(stockTotalValue: 0, currency: 'USD')),
        ),
      );
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
        if (find.byType(DataLoadStatus).evaluate().isEmpty) break;
      }
      expect(find.byType(DataLoadStatus), findsNothing);

      List<String> visibleOrder() => tester
          .widgetList<ReorderableDelayedDragStartListener>(
            find.byType(ReorderableDelayedDragStartListener),
          )
          .map((w) => (w.key! as ValueKey<String>).value)
          .toList();
      expect(visibleOrder(), [
        'section_cash',
        'section_current',
        'section_timeDeposit',
      ]);
      for (final move in [(0, 2), (2, 0)]) {
        await tester.runAsync(() async {
          final reorder =
              tester
                      .widget<SliverReorderableList>(
                        find.byType(SliverReorderableList),
                      )
                      .onReorderItem!
                  as Future<void> Function(int, int);
          await reorder(move.$1, move.$2);
          final (_, _, order) = await AssetDataManager.loadCategoryState();
          expect(
            order.take(3),
            move.$1 == 0
                ? ['current', 'timeDeposit', 'cash']
                : ['cash', 'current', 'timeDeposit'],
          );
          expect((await IcloudStorage.loadAssets()).map((a) => a.id), [
            'cash',
            'current',
            'deposit',
          ]);
        });
        await tester.pumpAndSettle();
        expect(
          visibleOrder(),
          move.$1 == 0
              ? ['section_current', 'section_timeDeposit', 'section_cash']
              : ['section_cash', 'section_current', 'section_timeDeposit'],
        );
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
