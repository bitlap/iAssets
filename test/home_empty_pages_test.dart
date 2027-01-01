import 'package:assets/widgets/common/data_load_status.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/stock/stock_portfolio_page.dart';
import 'package:assets/widgets/dividend/global_dividend_page.dart';
import 'package:assets/widgets/asset/asset_activity_page.dart';
import 'package:assets/widgets/common/sliver_empty_state.dart';
import 'package:flutter/rendering.dart';

import 'dart:io';

import 'package:assets/services/crypto/crypto_store.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/widgets/asset/assets_page.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/empty_state_widget.dart';
import 'package:assets/widgets/crypto/crypto_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'crypto/crypto_store_test.dart' as fixtures;
import 'support/core_fixtures.dart';
import 'support/pro_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async {
    storage = await initializeTestStorage();
    await SettingsService.setSyncSettings(false);
    await IcloudStorage.loadAssets(renewDeposits: false);
    await setTestPro();
  });
  tearDownAll(() => storage.deleteSync(recursive: true));

  testWidgets('所有语言的首次添加入口在窄屏和双倍字号下完整显示', (tester) async {
    final original = L10n.currentLang;
    addTearDown(() => L10n.applyLanguage(original));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      for (final (title, label) in const [
        ('exploreNoAgents', 'exploreNew'),
        ('cryptoEmpty', 'cryptoConnectExchange'),
        ('homeEmptyTitle', 'addStockMethodTitle'),
        ('emptyTitle', 'titleAddAsset'),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Directionality(
                textDirection: L10n.isRtl
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: SizedBox(
                  width: 320,
                  child: EmptyAddAction(
                    label: L10n.t(label),
                    onAdd: () {},
                    child: EmptyStateWidget(
                      icon: Icons.info_outline,
                      title: L10n.t(title),
                      padding: EdgeInsets.zero,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: '$lang / $label');
        expect(find.text(L10n.t(label)).hitTestable(), findsOneWidget);
      }
    }
  });

  for (final page in ['股票', '股息', '资产', '加密货币', '变更记录']) {
    testWidgets('$page 实际页面空状态在剩余区域上下左右居中', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final store = CryptoStore(
        reader: fixtures.FakeReader(fixtures.sample(DateTime.now())),
        persistence: fixtures.MemoryPersistence(),
      );
      addTearDown(store.dispose);
      if (page == '加密货币') await store.initialize();
      for (final brightness in Brightness.values) {
        for (final (width, scale) in [
          (390.0, 1.0),
          (320.0, 2.0),
          (768.0, 2.0),
        ]) {
          tester.view.physicalSize = Size(width, 1200);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await tester.pumpWidget(
            MaterialApp(
              key: UniqueKey(),
              theme: AppTheme.data(brightness),
              home: Scaffold(
                body: switch (page) {
                  '股票' => const StockPortfolioPage(selectedCurrency: 'USD'),
                  '股息' => const GlobalDividendPage(
                    stocks: [],
                    operationRecords: {},
                    dividendRecords: {},
                    selectedCurrency: 'USD',
                  ),
                  '资产' => const AssetsPage(currency: 'USD'),
                  '加密货币' => CryptoPage(store: store, currency: 'USD'),
                  _ => const AssetActivityPage(),
                },
              ),
            ),
          );
          if (page == '股票' || page == '资产') {
            expect(find.byType(EmptyStateWidget), findsNothing);
            expect(find.byType(DataLoadStatus), findsOneWidget);
          }
          await waitForTestCondition(
            tester,
            () => find.byType(EmptyStateWidget).evaluate().isNotEmpty,
            description: '$page 完成读取后显示空状态',
          );
          // 排空事务后再验证，避免旧测试留下锁等待。
          await drainTestStorage(tester);
          if (page == '资产' || page == '股票') {
            final history = find.byKey(
              ValueKey(
                page == '资产' ? 'wallet-all-activity' : 'closed-positions',
              ),
            );
            expect(history.hitTestable(), findsOneWidget);
            expect(find.byKey(const ValueKey('wallet-view')), findsNothing);
            expect(find.byType(FilterPill), findsNothing);
            expect(find.byType(EmptyAccountHeader), findsOneWidget);
            if (scale == 1) {
              final card = tester.getRect(find.byType(SummaryCardFrame));
              final icon = tester.getRect(
                find.descendant(
                  of: history,
                  matching: find.byIcon(Icons.history),
                ),
              );
              expect(
                icon.top - card.bottom,
                closeTo(AppLayout.portfolioControlGap, .01),
              );
            }
          }
          expect(find.byType(EmptyStateWidget), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(EmptyStateWidget),
              matching: find.byType(Text),
            ),
            findsOneWidget,
          );
          final row = find.descendant(
            of: find.byType(EmptyStateWidget),
            matching: find.byType(Row),
          );
          expect(tester.getRect(row).center.dx, closeTo(width / 2, .01));
          final empty = tester.widget<SliverEmptyState>(
            find.byType(SliverEmptyState),
          );
          final sliver = tester.renderObject<RenderSliver>(
            find.byType(SliverEmptyState),
          );
          final top =
              tester.getTopLeft(find.byType(CustomScrollView).first).dy +
              sliver.constraints.precedingScrollExtent;
          if (page == '加密货币') {
            expect(find.text(L10n.t('cryptoSpot')), findsNothing);
            expect(find.text(L10n.t('cryptoAll')), findsOneWidget);
            expect(find.text(r'$0.00'), findsOneWidget);
          }
          final bottom =
              tester.getBottomLeft(find.byType(CustomScrollView).first).dy -
              empty.bottomInset;
          final group = find.byWidget(empty.child);
          final addLabel = switch (page) {
            '股票' => 'addStockMethodTitle',
            '资产' => 'titleAddAsset',
            '加密货币' => 'cryptoConnectExchange',
            _ => null,
          };
          if (addLabel != null) {
            expect(find.byType(EmptyAddAction), findsOneWidget);
            final button = find.widgetWithText(FilledButton, L10n.t(addLabel));
            expect(tester.getCenter(button).dx, closeTo(width / 2, .1));
            expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
            expect(
              tester.getTopLeft(button).dy,
              greaterThan(tester.getBottomLeft(row).dy),
            );
          } else {
            expect(find.byType(EmptyAddAction), findsNothing);
          }
          expect(
            tester.getRect(group).center.dy,
            closeTo((top + bottom) / 2, .1),
            reason: '$page/$brightness/$width/$scale',
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 3));
          await drainTestStorage(tester);
          await tester.pumpAndSettle();
        }
      }
    });
  }
}
