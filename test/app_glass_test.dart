import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:assets/widgets/common/scroll_edges.dart';

import 'package:flutter/rendering.dart';
import 'package:assets/widgets/common/app_action_button.dart';

import 'package:assets/widgets/common/app_glass.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('小浮窗顶部高光只改变透明度，不混入黑色', (tester) async {
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: const Center(
            child: AppGlass(
              panel: true,
              child: SizedBox(width: 180, height: 120),
            ),
          ),
        ),
      );
      final foreground = tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: find.byType(AppGlass),
              matching: find.byType(DecoratedBox),
            ),
          )
          .singleWhere((box) => box.position == DecorationPosition.foreground);
      final gradient =
          (foreground.decoration as BoxDecoration).gradient! as LinearGradient;
      expect(gradient.colors.first.a, greaterThan(0));
      expect(gradient.colors.last.a, 0);
      for (final color in gradient.colors) {
        expect(color.withValues(alpha: 1), Colors.white);
      }
    }
  });

  testWidgets('读取 iOS 减少透明度并响应运行中的切换', (tester) async {
    const channel = MethodChannel('org.bitlap.assets/material');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'read',
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      channel.setMethodCallHandler(null);
      AppGlass.reduceTransparency.value = false;
    });
    await AppGlass.bindTransparency();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AppGlass(child: TextField())),
      ),
    );
    bool blur() =>
        tester.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled;
    expect(blur(), false);
    await tester.enterText(find.byType(TextField), "23.45");
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('changed', false)),
      null,
    );
    await tester.pump();
    expect(blur(), true);
    expect(find.text("23.45"), findsOneWidget);
  });

  testWidgets('裁切处只渐隐正文，不给浮窗空白区域叠加阴影', (tester) async {
    final controller = ScrollController();
    final key = GlobalKey();
    addTearDown(controller.dispose);
    addTearDown(() => AppGlass.reduceTransparency.value = false);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: ColoredBox(
              color: const Color(0xFF303040),
              child: SizedBox(
                width: 200,
                height: 120,
                child: ScrollEdges(
                  footer: true,
                  child: SingleChildScrollView(
                    controller: controller,
                    child: const Padding(
                      padding: EdgeInsets.only(left: 80),
                      child: ColoredBox(
                        color: Colors.white,
                        child: SizedBox(height: 500, width: 120),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> checkEdges({required bool top, required bool bottom}) async {
      await tester.pumpAndSettle();
      final values = await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        int red(int x, int y) => bytes.getUint8((y * image.width + x) * 4);
        final result = [
          red(20, 2),
          red(20, 117),
          red(120, 2),
          red(120, 117),
          red(120, 60),
        ];
        image.dispose();
        return result;
      });
      expect(values, [
        48,
        48,
        top ? inExclusiveRange(48, 255) : 255,
        bottom ? inExclusiveRange(48, 255) : 255,
        255,
      ]);
    }

    await checkEdges(top: false, bottom: true);
    controller.jumpTo(380);
    await checkEdges(top: true, bottom: false);
    controller.jumpTo(100);
    await checkEdges(top: true, bottom: true);
    AppGlass.reduceTransparency.value = true;
    await checkEdges(top: false, bottom: false);
    expect(controller.position.maxScrollExtent, 380);
    expect(controller.offset, 100);
  });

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
