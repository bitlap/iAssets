import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('浮层与页面分层，表单和操作菜单共用边界：$brightness', (tester) async {
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      AppColors.applyBrightness(brightness);
      addTearDown(() => AppColors.applyBrightness(previous));
      for (final action in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: Scaffold(
              body: action
                  ? const AppActionSheet(title: '面板', child: Text('内容'))
                  : AppFormSheet(
                      title: '面板',
                      onClose: () {},
                      child: TextField(decoration: appInputDecoration()),
                    ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final material = tester.widget<Material>(
          find
              .ancestor(of: find.text('面板'), matching: find.byType(Material))
              .first,
        );
        expect(material.color, AppColors.surfaceOverlay);
        final shape = material.shape! as RoundedRectangleBorder;
        if (brightness == Brightness.dark) {
          final page = tester.widget<Scaffold>(find.byType(Scaffold));
          expect(
            page.backgroundColor ??
                Theme.of(
                  tester.element(find.byType(Scaffold)),
                ).scaffoldBackgroundColor,
            Colors.black,
          );
          expect(material.color, isNot(AppColors.surface));
          expect(shape.side.color, AppColors.overlayBorder);
          expect(shape.side.color.a, 1);
          expect(
            AppColors.surfaceMenu.computeLuminance(),
            greaterThan(material.color!.computeLuminance()),
          );
        } else {
          expect(material.color, Colors.white);
          expect(shape.side.color, Colors.transparent);
        }
        expect(tester.takeException(), isNull);
      }
    });
  }
}
