import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_number_field.dart';
import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/common/app_choice_chip.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('普通输入、数字、备注、筛选和按钮各状态使用相同细轮廓：$brightness', (tester) async {
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      AppColors.applyBrightness(brightness);
      final controller = TextEditingController();
      addTearDown(() {
        controller.dispose();
        AppColors.applyBrightness(previous);
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const TextField(
                    decoration: InputDecoration(hintText: '普通输入'),
                  ),
                  const TextField(
                    maxLines: 3,
                    decoration: InputDecoration(hintText: '备注'),
                  ),
                  AppNumberField(controller: controller, hintText: '金额'),
                  AppFilterDropdown<String>(
                    value: 'a',
                    items: const [
                      DropdownMenuItem(value: 'a', child: Text('选项')),
                    ],
                    onChanged: (_) {},
                  ),
                  OutlinedButton(onPressed: () {}, child: const Text('次要操作')),
                  appChoiceChip(
                    label: const Text('筛选'),
                    selected: false,
                    onSelected: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      for (final decorator in tester.widgetList<InputDecorator>(
        find.byType(InputDecorator),
      )) {
        final d = decorator.decoration;
        for (final border in [
          d.border,
          d.enabledBorder,
          d.disabledBorder,
          d.focusedBorder,
          d.errorBorder,
          d.focusedErrorBorder,
        ]) {
          expect(border, isNotNull);
          expect(border!.borderSide.width, .5);
        }
        expect(d.enabledBorder!.borderSide.color, AppColors.border);
        expect(d.focusedBorder!.borderSide.color, AppColors.accent);
        expect(d.errorBorder!.borderSide.color, AppColors.danger);
      }
      final context = tester.element(find.byType(OutlinedButton));
      final buttonStyle = Theme.of(context).outlinedButtonTheme.style!;
      for (final states in [
        <WidgetState>{},
        {WidgetState.focused},
        {WidgetState.disabled},
      ]) {
        expect(buttonStyle.side!.resolve(states)!.width, .5);
      }
      expect(
        tester.widget<ChoiceChip>(find.byType(ChoiceChip)).side!.width,
        .5,
      );
      final checkboxSide = Theme.of(context).checkboxTheme.side!;
      for (final states in [
        <WidgetState>{},
        {WidgetState.selected},
        {WidgetState.disabled},
        {WidgetState.error},
      ]) {
        expect(
          WidgetStateProperty.resolveAs<BorderSide?>(
            checkboxSide,
            states,
          )!.width,
          .5,
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
