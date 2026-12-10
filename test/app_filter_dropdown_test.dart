import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/common/app_menu_selection.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
                matching: find.byType(ClipRRect),
              )
              .first,
        );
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
      final button = tester.widget<DropdownButton<String>>(
        find.descendant(
          of: field,
          matching: find.byType(DropdownButton<String>),
        ),
      );
      expect(button.dropdownColor, AppColors.surfaceMenu);
      expect(button.style!.fontFamily, 'ReviewFont');
      expect(button.style!.fontFamilyFallback, ['ReviewCJK']);
      FocusNode focus() => tester
          .widget<DropdownButton<String>>(
            find.descendant(
              of: field,
              matching: find.byType(DropdownButton<String>),
            ),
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
