import 'package:assets/widgets/stock/edit_delete_dialogs.dart';

import 'support/core_fixtures.dart';

import 'package:assets/widgets/common/app_menu_layout.dart';
import 'package:assets/widgets/common/app_popup_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('菜单在同一帧重复触发只打开一次，取消后可以重开', (tester) async {
    var opens = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppPopupMenuButton<int>(
            constraints: const BoxConstraints(maxWidth: 160),
            icon: const Icon(Icons.more_horiz),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 1, child: Text('Item')),
            ],
            onOpened: () => opens++,
            onSelected: (_) {},
          ),
        ),
      ),
    );
    final open = tester.widget<IconButton>(find.byType(IconButton)).onPressed!;
    open();
    open();
    await tester.pumpAndSettle();
    expect(opens, 1);
    await tester.tapAt(const Offset(500, 400));
    await tester.pumpAndSettle();
    expect(find.text('Item'), findsNothing);
    open();
    await tester.pumpAndSettle();
    expect(opens, 2);
  });

  final button = find.byType(AppPopupMenuButton<int>);
  final menu = find.byWidgetPredicate(
    (w) => w is Material && w.type == MaterialType.card,
  );
  final options = find.byType(PopupMenuItem<int>);

  testWidgets('股票和普通操作菜单在平板左右布局下均不越过分栏', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 768);
    addTearDown(tester.view.reset);
    for (final direction in TextDirection.values) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: direction,
              child: Row(
                children: [
                  Expanded(
                    child: ListView(
                      children: [
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: AppPopupMenuButton<int>(
                            constraints: const BoxConstraints.tightFor(
                              width: 220,
                            ),
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: 1,
                                child: Text('修改分类'),
                              ),
                            ],
                            onSelected: (_) {},
                            child: const Text('资产操作'),
                          ),
                        ),
                        const SizedBox(height: 440),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: Builder(
                            builder: (anchor) => TextButton(
                              onPressed: () => showAnchoredPanel<void>(
                                context: anchor,
                                withinPane: true,
                                constraints: const BoxConstraints.tightFor(
                                  width: 280,
                                ),
                                child: MoreOptionsDialog(
                                  anchored: true,
                                  stock: stock(),
                                  onAdjust: () {},
                                  onDelete: () {},
                                  onChangeAccount: () {},
                                ),
                              ),
                              child: const Text('更多'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Expanded(child: SizedBox()),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('资产操作'));
      await tester.pumpAndSettle();
      final panel = tester.getRect(find.byType(ListView));
      expect(tester.getRect(menu).left, greaterThanOrEqualTo(panel.left));
      expect(tester.getRect(menu).right, lessThanOrEqualTo(panel.right));
      await tester.tap(find.text('修改分类'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('更多'));
      await tester.pumpAndSettle();
      final rect = tester.getRect(menu);
      final pane = tester.getRect(find.byType(ListView));
      expect(rect.left, greaterThanOrEqualTo(pane.left));
      expect(rect.right, lessThanOrEqualTo(pane.right));
      expect(rect.width, 280);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
  });

  Future<void> open(
    WidgetTester tester, {
    required double top,
    required List<String> labels,
    bool rtl = false,
    double scale = 1,
    ValueChanged<int>? selected,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    const style = TextStyle(fontSize: 14);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              padding: const EdgeInsets.only(top: 44, bottom: 34),
            ),
            child: child!,
          ),
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => Stack(
              children: [
                PositionedDirectional(
                  top: top,
                  end: 16,
                  child: AppPopupMenuButton<int>(
                    constraints: appTextMenuConstraints(context, labels, style),
                    menuPadding: const EdgeInsets.symmetric(vertical: 4),
                    onSelected: selected ?? (_) {},
                    itemBuilder: (_) => [
                      for (var i = 0; i < labels.length; i++)
                        PopupMenuItem<int>(
                          value: i,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Text(labels[i], style: style),
                        ),
                    ],
                    child: const SizedBox.square(
                      dimension: 44,
                      child: Icon(Icons.more_horiz),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(menu, findsOneWidget);
    expect(tester.getRect(menu).overlaps(tester.getRect(button)), isFalse);
  }

  testWidgets('同一位置按实际内容高度向下或向上展开，取消和点选互不影响', (tester) async {
    final selected = <int>[];
    await open(tester, top: 380, labels: ['移除连接'], selected: selected.add);
    expect(tester.getRect(menu).top, tester.getRect(button).bottom + 4);
    expect(tester.getRect(menu).right, tester.getRect(button).right);
    await tester.tapAt(const Offset(30, 60));
    await tester.pumpAndSettle();
    expect(menu, findsNothing);
    expect(selected, isEmpty);
    await open(
      tester,
      top: 380,
      labels: ['转存', '到期提醒', '修改分类'],
      selected: selected.add,
    );
    expect(tester.getRect(menu).bottom, tester.getRect(button).top - 4);
    await tester.tap(find.text('到期提醒'));
    await tester.pumpAndSettle();
    expect(selected, [1]);
    expect(menu, findsNothing);
  });

  testWidgets('大字号长文案换行后按实际高度上翻，RTL 左边对齐，返回关闭', (tester) async {
    await open(
      tester,
      top: 392,
      labels: ['Remove exchange connection'],
      scale: 2,
      rtl: true,
    );
    final rect = tester.getRect(menu);
    expect(rect.height, greaterThan(86));
    expect(rect.left, tester.getRect(button).left);
    expect(rect.bottom, tester.getRect(button).top - 4);
    expect(rect.top, greaterThanOrEqualTo(52));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(menu, findsNothing);
  });

  testWidgets('两侧空间不足时选择较大一侧，键盘出现后重新定位并允许滚动', (tester) async {
    final selected = <int>[];
    await open(
      tester,
      top: 210,
      labels: List.generate(10, (i) => '操作 $i'),
      selected: selected.add,
    );
    expect(tester.getRect(menu).top, tester.getRect(button).bottom + 4);
    expect(tester.getRect(menu).bottom, 526);
    tester.view.viewInsets = const FakeViewPadding(bottom: 210);
    await tester.pumpAndSettle();
    expect(tester.getRect(menu).top, 52);
    expect(tester.getRect(menu).bottom, tester.getRect(button).top - 4);
    await tester.ensureVisible(options.last);
    await tester.pumpAndSettle();
    await tester.tap(options.last);
    await tester.pumpAndSettle();
    expect(selected, [9]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('优先上弹的长菜单在上方滚动，触发按钮贴近屏幕顶部时向下展开', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    for (final top in [200.0, 16.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: EdgeInsets.only(top: top),
              child: const SizedBox.square(
                dimension: 48,
                child: Icon(Icons.link),
              ),
            ),
          ),
        ),
      );
      final anchor = find.byIcon(Icons.link);
      final result = showAppMenu<int>(
        context: tester.element(anchor),
        preferAbove: true,
        constraints: const BoxConstraints.tightFor(width: 140),
        items: [
          for (var i = 0; i < 6; i++)
            PopupMenuItem(value: i, child: Text('来源 $i')),
        ],
      );
      await tester.pumpAndSettle();
      final bounds = tester.getRect(menu);
      if (top == 200) {
        expect(bounds.top, 8);
        expect(bounds.bottom, top - 4);
      } else {
        expect(bounds.top, tester.getRect(anchor).bottom + 4);
      }
      await tester.ensureVisible(options.last);
      await tester.pumpAndSettle();
      await tester.tap(options.last);
      await tester.pumpAndSettle();
      expect(await result, 5);
    }
  });

  testWidgets('键盘完全盖住触发按钮时，菜单仍留在可见区域', (tester) async {
    await open(tester, top: 400, labels: List.generate(10, (i) => '操作 $i'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(tester.getRect(menu).top, greaterThanOrEqualTo(52));
    expect(tester.getRect(menu).bottom, lessThanOrEqualTo(568 - 300 - 8));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(menu, findsNothing);
  });
}
