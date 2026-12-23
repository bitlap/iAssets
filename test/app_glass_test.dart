import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:assets/widgets/common/app_action_button.dart';

import 'package:assets/widgets/common/app_glass.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('玻璃在辅助功能下回退实色，财务输入保持不透明：$brightness', (tester) async {
      AppColors.applyBrightness(brightness);
      addTearDown(() => AppColors.applyBrightness(Brightness.dark));
      for (final data in [
        const MediaQueryData(),
        const MediaQueryData(highContrast: true),
        const MediaQueryData(accessibleNavigation: true),
        const MediaQueryData(invertColors: true),
        const MediaQueryData(disableAnimations: true),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: MediaQuery(
              data: data,
              child: Scaffold(
                body: Center(
                  child: AppGlass(
                    child: SizedBox(
                      width: 240,
                      child: TextField(
                        decoration: appInputDecoration(labelText: '金额'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final solid =
            data.highContrast || data.accessibleNavigation || data.invertColors;
        expect(
          tester.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled,
          !solid,
        );
        final decoration = tester
            .widget<TextField>(find.byType(TextField))
            .decoration!;
        expect(decoration.fillColor!.a, 1);
        await tester.enterText(find.byType(TextField), '123.45');
        expect(find.text('123.45'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  }
  testWidgets('切换主题后玻璃表单的主按钮仍绘出白色操作文案', (tester) async {
    final mode = ValueNotifier(ThemeMode.light);
    final boundaryKey = GlobalKey();
    addTearDown(mode.dispose);
    await tester.pumpWidget(
      ValueListenableBuilder<ThemeMode>(
        valueListenable: mode,
        builder: (context, value, child) => MaterialApp(
          theme: AppTheme.data(Brightness.light),
          darkTheme: AppTheme.data(Brightness.dark),
          themeMode: value,
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: boundaryKey,
                child: AppGlass(
                  panel: true,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: SizedBox(
                      width: 240,
                      child: AppActionButton(text: 'Save', onTap: () {}),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    for (final value in [ThemeMode.light, ThemeMode.dark, ThemeMode.light]) {
      mode.value = value;
      await tester.pumpAndSettle();
      final origin = tester.getTopLeft(find.byKey(boundaryKey));
      final rect = tester
          .getRect(find.byType(FilledButton))
          .shift(-origin)
          .deflate(12);
      final whitePixels = await tester.runAsync(() async {
        final boundary =
            boundaryKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        var count = 0;
        for (var y = rect.top.ceil(); y < rect.bottom.floor(); y++) {
          for (var x = rect.left.ceil(); x < rect.right.floor(); x++) {
            final offset = (y * image.width + x) * 4;
            if (bytes.getUint8(offset) > 230 &&
                bytes.getUint8(offset + 1) > 230 &&
                bytes.getUint8(offset + 2) > 230) {
              count++;
            }
          }
        }
        image.dispose();
        return count;
      });
      expect(whitePixels, greaterThan(20), reason: '$value 的操作文字应实际绘出');
      expect(tester.takeException(), isNull);
    }
  });
}
