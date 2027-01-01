import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('操作弹窗仅增强深色标题线，保留列表分隔线颜色和线宽', (tester) async {
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const Scaffold(
            body: AppActionSheet(title: '导入导出', child: AppDivider(height: 1)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final lines = tester.widgetList<Divider>(find.byType(Divider)).toList();
      expect(lines, hasLength(2));
      expect(lines.first.thickness, 0.5);
      expect(lines.last.color, AppDivider.colorFor(brightness));
      if (brightness == Brightness.dark) {
        expect(lines.first.color, const Color(0x33FFFFFF));
        final panel = AppColors.darkMenu;
        final header = Color.alphaBlend(lines.first.color!, panel);
        expect(
          header.computeLuminance(),
          greaterThan(panel.computeLuminance() * 2),
        );
      } else {
        expect(lines.first.color, lines.last.color);
      }
    }
  });

  testWidgets('分隔线不受局部主题覆盖，切换主题时线条与行边界保持一致', (tester) async {
    final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
    addTearDown(() => AppColors.applyBrightness(previous));
    for (final brightness in Brightness.values) {
      AppColors.applyBrightness(brightness);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: brightness,
            dividerTheme: const DividerThemeData(
              color: Colors.red,
              thickness: 5,
              indent: 30,
              endIndent: 30,
            ),
          ),
          home: const Scaffold(
            body: Column(
              children: [AppDivider(height: 1), AppDivider(height: 24)],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final divider in tester.widgetList<Divider>(find.byType(Divider))) {
        expect(divider.color, AppDivider.side.color);
        expect(divider.thickness, AppDivider.side.width);
        expect(divider.thickness, 0.5);
        expect(divider.indent, 0);
        expect(divider.endIndent, 0);
      }
      expect(tester.getSize(find.byType(AppDivider).first).height, 1);
      expect(tester.getSize(find.byType(AppDivider).last).height, 24);
      expect(AppDivider.side.color, isNot(AppColors.surface));
      expect(AppDivider.side.color, isNot(AppColors.surfaceOverlay));
    }
  });
}
