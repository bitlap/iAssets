import 'package:assets/widgets/stock/closed_positions_page.dart';
import 'package:assets/config/stock_config.dart';
import 'package:assets/widgets/common/portfolio_section_heading.dart';

import 'dart:io';

import 'package:assets/services/icloud_storage.dart';
import 'package:assets/widgets/stock/stock_card.dart';
import 'package:assets/widgets/stock/stock_header_card.dart';
import 'package:assets/widgets/stock/stock_columns.dart';
import 'package:assets/widgets/stock/stock_list_header.dart';
import 'package:assets/widgets/stock/stock_portfolio_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));

  testWidgets('股票排序触控区紧邻筛选与首卡、卡片之间 4 点，随屏宽和字号保持一致', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(
      () => IcloudStorage.saveStocks(
        [
          stock(symbol: 'AAA', custom: true),
          stock(symbol: 'BBB', custom: true),
        ],
        {
          'AAA': [trade()],
          'BBB': [trade()],
        },
        {},
      ),
    );
    for (final width in [320.0, 1024.0]) {
      for (final scale in [1.0, 2.0]) {
        tester.view.physicalSize = Size(width, 2200);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: const Scaffold(
                body: StockPortfolioPage(selectedCurrency: 'USD'),
              ),
            ),
          ),
        );
        // 事务门增加异步文件步骤；等待内容而非依赖固定的少量 pump 次数。
        for (var i = 0; i < 1000; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 1)),
          );
          await tester.pump();
          if (find.byType(StockCard).evaluate().length == 2) break;
        }
        expect(find.byType(StockCard), findsNWidgets(2));
        final summary = tester.getRect(find.byType(StockHeaderCard));
        expect(
          tester
              .state<StockPortfolioPageState>(find.byType(StockPortfolioPage))
              .lastRefreshedAt,
          isNull,
          reason: '只加载本地自定义股票，不应伪造行情请求时间',
        );
        final header = tester.getRect(find.byType(StockListHeader));
        final cards = find.byType(StockCard);
        Rect surface(int index) => tester.getRect(
          find
              .descendant(
                of: cards.at(index),
                matching: find.byType(DecoratedBox),
              )
              .first,
        );
        final title = tester.getRect(find.text(StockConfig.stockMarketTitle));
        final filters = tester.getRect(
          find.descendant(
            of: find.byType(StockListHeader),
            matching: find.byType(SingleChildScrollView),
          ),
        );
        final columns = tester.getRect(
          find.descendant(
            of: find.byType(StockListHeader),
            matching: find.byType(StockColumns),
          ),
        );
        // 大字号下记录入口可以换行，组间距从整行边缘量起。
        final heading = tester.getRect(find.byType(PortfolioSectionHeading));
        expect(heading.top - summary.bottom, closeTo(10, .01));
        expect(filters.top - heading.bottom, closeTo(10, .01));
        expect(title.center.dy, closeTo(heading.center.dy, .01));
        expect(columns.height, greaterThanOrEqualTo(44));
        expect(columns.top - filters.bottom, closeTo(0, .01));
        expect(surface(0).top - columns.bottom, closeTo(0, .01));
        expect(tester.widget<StockCard>(cards.first).isExpanded, isFalse);
        expect(surface(0).top - header.bottom, closeTo(0, .01));
        expect(surface(1).top - surface(0).bottom, closeTo(4, .01));
        final details = find.byType(StockDetails);
        final history = find.byType(ClosedPositionsPage);
        final entry = find.byKey(const ValueKey('closed-positions'));
        final action = entry.evaluate().isEmpty ? null : tester.getRect(entry);
        if (action != null) {
          expect(action.center.dy, closeTo(heading.center.dy, .01));
        }
        expect(
          heading.height,
          closeTo(
            action != null && action.height > title.height
                ? action.height
                : title.height,
            .01,
          ),
        );
        expect(details, findsNothing);
        expect(
          tester.widgetList<StockCard>(cards).every((c) => !c.isExpanded),
          isTrue,
        );
        if (width == 1024 && scale == 1) {
          expect(entry, findsNothing);
          final right = tester.getRect(history);
          expect(right.left, greaterThan(surface(0).right));
          final search = find.descendant(
            of: history,
            matching: find.byType(TextField),
          );
          await tester.enterText(search, 'AAA');
          await tester.pumpAndSettle();
          await tester.tap(cards.last);
          await tester.pumpAndSettle();
          expect(tester.getRect(details).right, lessThan(right.left));
          expect(tester.getRect(history), right);
          expect(tester.widget<StockCard>(cards.last).isExpanded, isTrue);
          expect(
            find.descendant(of: history, matching: find.text('AAA')),
            findsOneWidget,
          );
          await tester.tap(cards.last);
          await tester.pumpAndSettle();
          expect(details, findsNothing);
          expect(tester.getRect(history), right);
        } else {
          expect(history, findsNothing);
          expect(entry, findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
    await drainTestStorage(tester);
    await tester.pumpAndSettle();
  });
}
