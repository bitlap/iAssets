import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
