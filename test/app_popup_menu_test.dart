import 'package:assets/widgets/common/app_menu_layout.dart';
import 'package:assets/widgets/common/app_popup_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final button = find.byType(AppPopupMenuButton<int>);
  final menu = find.byWidgetPredicate(
    (w) => w is Material && w.type == MaterialType.card,
  );
  final options = find.byType(PopupMenuItem<int>);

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
