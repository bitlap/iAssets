import 'package:assets/widgets/common/app_glass.dart';

import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:material_ui/material_ui.dart';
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
        final glass = find
            .ancestor(of: find.text('面板'), matching: find.byType(AppGlass))
            .last;
        final surface = tester.widget<AppGlass>(glass);
        expect(surface.panel, isTrue);
        expect(surface.borderRadius.topLeft.x, 28);
        final backdrop = find
            .descendant(of: glass, matching: find.byType(BackdropFilter))
            .first;
        expect(tester.widget<BackdropFilter>(backdrop).enabled, isTrue);
        final decoration =
            tester
                    .widget<DecoratedBox>(
                      find
                          .descendant(
                            of: backdrop,
                            matching: find.byType(DecoratedBox),
                          )
                          .first,
                    )
                    .decoration
                as BoxDecoration;
        final colors = (decoration.gradient! as LinearGradient).colors;
        expect(colors.every((color) => color.a >= .9 && color.a < 1), isTrue);
        expect(decoration.border!.top.color.a, greaterThan(0));
        final material = tester.widget<Material>(
          find
              .ancestor(of: find.text('面板'), matching: find.byType(Material))
              .first,
        );
        expect(material.type, MaterialType.transparency);
        if (!action) {
          final input = tester.widget<TextField>(find.byType(TextField));
          expect(input.decoration!.fillColor!.a, 1);
        }
        expect(tester.takeException(), isNull);
      }
    });
  }
}
