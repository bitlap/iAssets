import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/common/app_menu_selection.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('长按查看账户全名，松开不会误选或关闭菜单', (tester) async {
    const name = 'Long account name · 123456789012345678901234567890';
    var changes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 230,
            child: AppFilterDropdown<String>(
              accountAccent: AppColors.accent,
              value: null,
              items: const [
                DropdownMenuItem(child: Text('All')),
                DropdownMenuItem(
                  value: 'id',
                  child: AccountFilterLabel(
                    name: name,
                    icon: Icon(Icons.account_balance_outlined),
                  ),
                ),
              ],
              onChanged: (_) => changes++,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(InputDecorator));
    await tester.pumpAndSettle();
    await tester.longPress(find.text(name));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text(name, findRichText: true), findsNWidgets(2));
    expect(changes, 0);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
    expect(changes, 1);
  });
  testWidgets('长菜单定位已选账户，刷新后不回传已删除或禁用的旧选项', (tester) async {
    final values = <int?>[];
    late StateSetter rebuild;
    var removed = false;
    var disabled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return AppFilterDropdown<int>(
                  accountAccent: AppColors.accent,
                  value: 29,
                  items: [
                    for (var i = 0; i < 30; i++)
                      if (i != 28 || !removed)
                        DropdownMenuItem(
                          value: i,
                          enabled: !disabled,
                          child: Text('account $i'),
                        ),
                  ],
                  onChanged: values.add,
                );
              },
            ),
          ),
        ),
      ),
    );
    final field = find.byType(InputDecorator);
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check).hitTestable(), findsOneWidget);
    rebuild(() => removed = true);
    await tester.pump();
    await tester.tap(find.text('account 28'));
    await tester.pumpAndSettle();
    expect(values, isEmpty);
    await tester.tap(field);
    await tester.pumpAndSettle();
    rebuild(() => disabled = true);
    await tester.pump();
    await tester.tap(find.text('account 27'));
    await tester.pumpAndSettle();
    expect(values, isEmpty);
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsNothing);
  });

  for (final direction in TextDirection.values) {
    for (final width in [320.0, 1366.0]) {
      testWidgets('选择菜单与输入框对齐：$direction / $width', (tester) async {
        tester.view.physicalSize = Size(width, 768);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) =>
                Directionality(textDirection: direction, child: child!),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(24),
                child: AppFilterDropdown<String>(
                  value: 'a',
                  items: const [
                    DropdownMenuItem(value: 'a', child: Text('当前选项')),
                    DropdownMenuItem(value: 'b', child: Text('其他选项')),
                  ],
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        );
        final field = find.byType(AppFilterDropdown<String>);
        final fieldRect = tester.getRect(field);
        await tester.tap(field);
        await tester.pumpAndSettle();
        final menuRect = tester.getRect(
          find
              .ancestor(
                of: find.text('其他选项').last,
                matching: find.byType(IntrinsicWidth),
              )
              .first,
        );
        expect(menuRect.top, closeTo(fieldRect.bottom + 4, 0.1));
        expect(menuRect.width, closeTo(fieldRect.width, 1));
        expect(menuRect.left, closeTo(fieldRect.left, 1));
        final check = find.byIcon(Icons.check);
        expect(check, findsOneWidget);
        final selectedRow = find.ancestor(
          of: check,
          matching: find.byType(AppMenuSelection),
        );
        final labelRect = tester.getRect(
          find.descendant(of: selectedRow, matching: find.text('当前选项')),
        );
        final checkRect = tester.getRect(check);
        if (direction == TextDirection.ltr) {
          expect(checkRect.left, greaterThan(labelRect.right));
          expect(
            labelRect.left - menuRect.left,
            closeTo(menuRect.right - checkRect.right, 1),
          );
        } else {
          expect(checkRect.right, lessThan(labelRect.left));
          expect(
            menuRect.right - labelRect.right,
            closeTo(checkRect.left - menuRect.left, 1),
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
  for (final brightness in Brightness.values) {
    testWidgets('reselecting all releases dropdown focus in $brightness', (
      tester,
    ) async {
      AppColors.applyBrightness(brightness);
      String? value;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness).copyWith(
            textTheme: AppTheme.data(brightness).textTheme.apply(
              fontFamily: 'ReviewFont',
              fontFamilyFallback: ['ReviewCJK'],
            ),
          ),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Column(
                children: [
                  AppFilterDropdown<String>(
                    value: value,
                    items: const [
                      DropdownMenuItem(value: null, child: Text('全部')),
                      DropdownMenuItem(value: 'us', child: Text('美股')),
                    ],
                    onChanged: (next) => setState(() => value = next),
                  ),
                  const SizedBox(height: 100),
                  const Text('其他区域'),
                ],
              ),
            ),
          ),
        ),
      );
      final field = find.byType(AppFilterDropdown<String>);
      final style = tester.widget<Text>(find.text('全部')).style!;
      expect(style.fontFamily, 'ReviewFont');
      expect(style.fontFamilyFallback, ['ReviewCJK']);
      FocusNode focus() => tester
          .widget<InkWell>(
            find.descendant(of: field, matching: find.byType(InkWell)),
          )
          .focusNode!;
      for (var i = 0; i < 2; i++) {
        await tester.tap(field);
        await tester.pumpAndSettle();
        await tester.tap(find.text('全部').last);
        await tester.pumpAndSettle();
        expect(value, isNull);
        expect(focus().hasFocus, isFalse);
        expect(
          tester
              .widget<InputDecorator>(
                find.descendant(
                  of: field,
                  matching: find.byType(InputDecorator),
                ),
              )
              .isFocused,
          isFalse,
        );
      }
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text('美股').last);
      await tester.pumpAndSettle();
      expect(value, 'us');
      expect(focus().hasFocus, isFalse);
      // 点击外部区域时，也应取消通过键盘导航获得的焦点。
      focus().requestFocus();
      await tester.pump();
      expect(focus().hasFocus, isTrue);
      await tester.tap(find.text('其他区域'));
      await tester.pumpAndSettle();
      expect(focus().hasFocus, isFalse);
      expect(tester.takeException(), isNull);
    });
  }
}
