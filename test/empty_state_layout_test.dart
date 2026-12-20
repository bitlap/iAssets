import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/asset/currency_distribution.dart';
import 'package:assets/widgets/common/detail_panel.dart';
import 'package:assets/widgets/common/sliver_empty_state.dart';
import 'package:assets/widgets/records/record_empty_state.dart';
import 'package:assets/widgets/common/empty_state_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('币种分布无明细时移除卡片，保留汇率缺失提示', (tester) async {
    for (final incomplete in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CurrencyDistribution(
              key: ValueKey(incomplete),
              groups: const [],
              total: 0,
              base: 'USD',
              incomplete: incomplete,
              types: const SizedBox(),
              onViewTab: null,
              onViewAsset: null,
              category: (_) => '',
            ),
          ),
        ),
      );
      await tester.tap(find.text(L10n.t('fxCurrency')));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(
          EmptyStateWidget,
          L10n.t(incomplete ? 'exchangeRateCannotValue' : 'profitNoData'),
        ),
        findsOneWidget,
      );
      expect(find.byType(DetailPanel), findsNothing);
    }
  });

  testWidgets('空状态填满剩余区域，内容超出小屏时可以滚动', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final headerHeight in [80.0, 640.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: SizedBox(height: headerHeight)),
                const SliverEmptyState(
                  bottomInset: 80,
                  child: EmptyStateWidget(
                    icon: Icons.history,
                    title: '暂无记录',
                    subtitle: '更改筛选条件后重试',
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final row = find.descendant(
        of: find.byType(EmptyStateWidget),
        matching: find.byType(Row),
      );
      if (headerHeight < 600) {
        expect(tester.getRect(row).center, const Offset(160, 300));
      } else {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(find.text('暂无记录').hitTestable(), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('有固定高度的记录区域上下左右居中，弹窗保持紧凑', (tester) async {
    for (final fixed in [true, false]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: 320,
                height: fixed ? 400 : null,
                child: const RecordEmptyState(
                  icon: Icons.history,
                  title: '暂无记录',
                  subtitle: '添加后显示',
                ),
              ),
            ),
          ),
        ),
      );
      final area = tester.getRect(find.byType(RecordEmptyState));
      final row = tester.getRect(
        find.descendant(
          of: find.byType(EmptyStateWidget),
          matching: find.byType(Row),
        ),
      );
      expect(row.center.dx, area.center.dx);
      expect(row.center.dy, area.center.dy);
      if (!fixed) expect(area.height, lessThan(100));
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('空状态图标与标题首行垂直居中，不随说明文字整体下移', (tester) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final scale in [1.0, 2.0]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: EmptyStateWidget(
                icon: Icons.archive_outlined,
                title: '暂无平仓记录',
                subtitle: '旧版本已删除的记录无法自动恢复。',
              ),
            ),
          ),
        ),
      );
      final icon = tester.getCenter(find.byIcon(Icons.archive_outlined));
      final title = tester.getRect(find.text('暂无平仓记录'));
      final subtitle = tester.getRect(find.text('旧版本已删除的记录无法自动恢复。'));
      final lineHeight = 13 * 1.2 * scale;
      expect(icon.dy, closeTo(title.top + lineHeight / 2, .01));
      expect(icon.dy, lessThan((title.top + subtitle.bottom) / 2));
      expect(icon.dx, lessThan(title.left));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('空状态标题换行时图标仍与第一行垂直居中', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 180,
              child: EmptyStateWidget(
                icon: Icons.history_outlined,
                title: '这个范围内暂无操作记录，可以调整筛选条件后重试',
                subtitle: '重置筛选后可查看全部记录',
              ),
            ),
          ),
        ),
      ),
    );
    final icon = tester.getCenter(find.byIcon(Icons.history_outlined));
    final title = tester.getRect(find.text('这个范围内暂无操作记录，可以调整筛选条件后重试'));
    expect(title.height, greaterThan(13 * 1.2 * 1.5));
    expect(icon.dy, closeTo(title.top + 13 * 1.2 / 2, .01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('空状态图标和文字整体居中，窄屏大字体自然换行', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final width in [320.0, 390.0, 768.0]) {
      tester.view.physicalSize = Size(width, 1024);
      for (final scale in [1.0, 2.0, 3.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        for (final iconSize in [28.0, 64.0]) {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      EmptyStateWidget(
                        icon: Icons.show_chart,
                        iconSize: iconSize,
                        title: '暂无股票持仓',
                        subtitle: '点击右下角 + 添加股票开始投资',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          final row = find.descendant(
            of: find.byType(EmptyStateWidget),
            matching: find.byType(Row),
          );
          expect(tester.getRect(row).center.dx, closeTo(width / 2, .01));
          final empty = find.byType(EmptyStateWidget);
          expect(
            find.descendant(of: empty, matching: find.byType(DecoratedBox)),
            findsNothing,
          );
          expect(
            find.descendant(of: empty, matching: find.byType(ColoredBox)),
            findsNothing,
          );
          for (final label in tester.widgetList<Text>(
            find.descendant(of: empty, matching: find.byType(Text)),
          )) {
            expect(label.textAlign, TextAlign.center);
          }
          if (width >= 390 && scale == 1) {
            expect(tester.getSize(row).width, lessThan(width - 40));
          }
          final text = tester.getRect(find.text('点击右下角 + 添加股票开始投资'));
          expect(text.right, lessThanOrEqualTo(width - 20));
          expect(tester.takeException(), isNull);
        }
      }
    }
  });
}
