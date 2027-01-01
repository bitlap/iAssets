import 'package:assets/widgets/common/data_load_status.dart';
import 'package:assets/widgets/explore/stock_explore_action.dart';

import 'dart:async';
import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/widgets/asset/assets_page.dart';
import 'package:assets/widgets/common/portfolio_panes.dart';
import 'package:assets/widgets/common/portfolio_summary_content.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/core_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));

  testWidgets('总资产卡片首行右侧显示所选币种', (tester) async {
    for (final currency in ['USD', 'HKD']) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: PortfolioSummaryContent(
                titleLabel: '总资产',
                currency: currency,
                amount: '100',
                fitAmount: true,
                usesExchangeRates: false,
              ),
            ),
          ),
        ),
      );
      final code = tester.getRect(find.text(currency));
      expect(code.right, closeTo(300, .1));
      expect(
        code.center.dy,
        closeTo(tester.getCenter(find.text('总资产')).dy, .1),
      );
    }
  });

  testWidgets('双栏从任意一侧下拉均只在页面中心显示一个转圈', (tester) async {
    final gates = [Completer<void>(), Completer<void>()];
    var count = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PortfolioPanes(
            onRefresh: () => gates[count++].future,
            slivers: const [SliverToBoxAdapter(child: Text('primary'))],
            details: const [SliverToBoxAdapter(child: Text('secondary'))],
          ),
        ),
      ),
    );
    final viewport = find.byType(PortfolioPanes);
    for (final i in [0, 1]) {
      final panel = find.byType(CustomScrollView).at(i);
      final label = find.text(i == 0 ? 'primary' : 'secondary');
      final initial = tester.getRect(label);
      await tester.drag(panel, const Offset(0, 500));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      final visible = find.byType(DataLoadStatus);
      expect(visible, findsOneWidget);
      expect(tester.getCenter(visible), tester.getCenter(viewport));
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(tester.getRect(label), initial);
      expect(find.text(L10n.t('dataRefreshing')), findsNothing);
      gates[i].complete();
      await tester.pumpAndSettle();
      expect(visible, findsNothing);
    }
    expect(count, 2);
  });

  testWidgets(
    '股票摘要刷新前后标题与金额位置不变',
    (tester) async {
      const label = '全部账户 · 总资产';
      const amount = r'$125.00';
      for (final (width, scale) in [
        (260.0, 1.0),
        (310.0, 1.0),
        (374.0, 1.0),
        (520.0, 1.5),
        (260.0, 1.5),
      ]) {
        Future<void> show(bool loading) => tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: SizedBox(
                  width: width,
                  child: PageLoadOverlay(
                    phase: loading ? DataLoadPhase.refreshing : null,
                    child: PortfolioSummaryContent(
                      currency: 'USD',
                      titleLabel: label,
                      amount: amount,
                      fitAmount: true,
                      usesExchangeRates: false,
                      metrics: const SizedBox(),
                      onHelp: () {},
                      trailing: const StockExploreAction([]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await show(false);
        final a = tester.getRect(find.text(label));
        final b = tester.getRect(find.text(amount));
        final entry = find.byKey(const ValueKey('stock-explore'));
        final icon = tester.getRect(find.byIcon(Icons.auto_awesome));
        final caption = tester.getRect(find.text(L10n.t('exploreTitle')));
        final center = (a.top + b.bottom) / 2;
        expect((icon.top + caption.bottom) / 2, closeTo(center, 1));
        expect(tester.getCenter(entry).dy, closeTo(center, 1));
        await show(true);
        expect(tester.getCenter(entry).dy, closeTo(center, 1));
        expect(tester.getRect(find.text(label)), a);
        expect(tester.getRect(find.text(amount)), b);
        if (width == 260) {
          expect(find.byType(DataLoadStatus), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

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
            currency: 'USD',
            onRefreshValuation: () => gate.future,
          ),
        ),
      ),
    );
    expect(find.text(L10n.t('dataReading')), findsNothing);
    expect(find.byType(DataLoadStatus), findsOneWidget);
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
    expect(find.text(L10n.t('dataRefreshing')), findsNothing);
    expect(find.byType(DataLoadStatus), findsOneWidget);
    expect(amount, findsOneWidget);
    expect(
      tester.getCenter(find.byType(DataLoadStatus)),
      tester.getCenter(find.byType(PortfolioPanes)),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    gate.complete();
    await drainTestStorage(tester, waitForSpinner: true);
    await refresh;
    expect(find.text(L10n.t('dataRefreshing')), findsNothing);
    expect(amount, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await drainTestStorage(tester);
  });
}
