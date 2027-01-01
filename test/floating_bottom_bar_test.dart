import 'package:assets/l10n/l10n.dart';

import 'support/material_finders.dart';

import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

void main() {
  testWidgets('iPad 操作随语言切换，跨页宽度稳定，窄窗和横屏手机恢复圆形', (tester) async {
    final original = L10n.currentLang;
    addTearDown(() => L10n.applyLanguage(original));
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    int taps = 0;
    Future<Rect> render(
      BottomAddAction action,
      Size size, {
      bool compact = false,
      double scale = 1,
    }) async {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(scale),
              ),
              child: Directionality(
                textDirection: L10n.isRtl
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: FloatingBottomBar(
                  selectedIndex: 0,
                  labels: const ['AI', '分析', '股票', '钱包', '+'],
                  action: action,
                  onSelected: (_) {},
                  onAdd: () => taps++,
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: L10n.currentLang);
      expect(
        find.text(action.label),
        compact ? findsNothing : findsOneWidget,
        reason: L10n.currentLang,
      );
      final button = findTooltip(compact ? '+' : action.label);
      return tester.getRect(button);
    }

    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      Rect? first;
      for (final action in BottomAddAction.values) {
        final rect = await render(action, const Size(1366, 1024));
        first ??= rect;
        expect(rect, first, reason: language);
        expect(rect.width, greaterThan(rect.height));
        expect(tester.getSize(find.byIcon(Icons.add_rounded)).width, 24);
      }
    }
    L10n.applyLanguage('zh');
    for (final size in const [Size(460, 1024), Size(844, 390)]) {
      final rect = await render(BottomAddAction.stock, size, compact: true);
      expect(rect.width, rect.height);
      await tester.tapAt(rect.center);
    }
    await render(
      BottomAddAction.exchange,
      const Size(620, 1000),
      compact: true,
      scale: 2,
    );
    await render(BottomAddAction.dividend, const Size(1024, 1366), scale: 2);
    await tester.tap(find.text(BottomAddAction.dividend.label));
    expect(taps, 3);
    await tester.pumpAndSettle();
  });

  for (final direction in TextDirection.values) {
    for (final width in [390.0, 1024.0]) {
      testWidgets('实色回退时横栏绘制不能侵入加号区域：$direction/$width', (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              // 实色模式隔离绘制边界；透明玻璃会随邻近背景的模糊采样变化。
              data: const MediaQueryData(highContrast: true),
              child: Directionality(
                textDirection: direction,
                child: RepaintBoundary(
                  key: boundaryKey,
                  child: Scaffold(
                    backgroundColor: const Color(0xFF306060),
                    bottomNavigationBar: FloatingBottomBar(
                      selectedIndex: 0,
                      labels: const ['分析', '股票', '加密货币', '资产', '添加'],
                      onSelected: (_) {},
                      onAdd: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final addBounds = tester.getRect(findTooltip('添加'));
        Future<List<int>> addPixels() async => (await tester.runAsync(() async {
          final boundary =
              boundaryKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await boundary.toImage();
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final pixels = <int>[];
          for (
            var y = addBounds.top.floor() - 24;
            y < addBounds.bottom.ceil() + 24 && y < image.height;
            y++
          ) {
            for (
              var x = addBounds.left.floor();
              x < addBounds.right.ceil();
              x++
            ) {
              pixels.add(bytes.getUint32((y * image.width + x) * 4));
            }
          }
          image.dispose();
          return pixels;
        }))!;
        await tester.pumpAndSettle();
        final original = await addPixels();
        final gesture = await tester.startGesture(
          tester.getCenter(find.widgetWithText(InkWell, '股票')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.getRect(findTooltip('添加')), addBounds);
        expect(
          find.ancestor(
            of: find.byKey(const ValueKey('bottom-tab-background')),
            matching: find.byType(ClipRect),
          ),
          findsNothing,
          reason: '背景边界不能裁切选中胶囊',
        );
        final pressed = await addPixels();
        var changed = 0;
        for (var i = 0; i < original.length; i++) {
          if (original[i] != pressed[i]) changed++;
        }
        expect(changed, 0, reason: '横栏背景不能改变加号默认区域的像素');
        await gesture.cancel();
        await tester.pumpAndSettle();
      });
    }
  }
  for (final brightness in Brightness.values) {
    for (final highContrast in [false, true]) {
      testWidgets('按住胶囊全部填色透明：$brightness/$highContrast', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: MediaQuery(
              data: MediaQueryData(highContrast: highContrast),
              child: Scaffold(
                bottomNavigationBar: FloatingBottomBar(
                  selectedIndex: 1,
                  labels: const ['分析', '股票', '加密货币', '资产', '添加'],
                  onSelected: (_) {},
                  onAdd: () {},
                ),
              ),
            ),
          ),
        );
        for (final label in ['分析', '股票', '资产']) {
          final gesture = await tester.startGesture(
            tester.getCenter(find.widgetWithText(InkWell, label)),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));
          final backgroundClip = find.byType(ClipPath);
          final clipper = tester.widget<ClipPath>(backgroundClip).clipper!;
          final clipSize = tester.getSize(backgroundClip);
          final path = clipper.getClip(clipSize);
          final centerX =
              tester.getCenter(find.widgetWithText(InkWell, label)).dx -
              tester.getTopLeft(backgroundClip).dx;
          expect(
            path.contains(Offset(centerX, -1)),
            isFalse,
            reason: '胶囊覆盖处不能露出放大后的横栏顶部',
          );
          expect(
            path.contains(Offset(centerX, 1)),
            isTrue,
            reason: '胶囊覆盖处仍保留放大前横栏',
          );
          final otherX = centerX < clipSize.width / 2
              ? clipSize.width * .8
              : clipSize.width * .2;
          expect(
            path.contains(Offset(otherX, -1)),
            isTrue,
            reason: '胶囊以外的横栏仍能放大',
          );
          final outline =
              tester
                      .widget<DecoratedBox>(
                        find.byKey(const ValueKey('bottom-tab-background')),
                      )
                      .decoration
                  as BoxDecoration;
          expect(outline.color, isNull, reason: '外圈不能再叠加整体填色');
          expect(outline.boxShadow, isNull, reason: '外圈不能被实心阴影再次染灰');
          final fill = find.descendant(
            of: find.byKey(const ValueKey('bottom-tab-background')),
            matching: find.byType(CustomPaint),
          );
          final painter = tester.widget<CustomPaint>(fill).painter!;
          final size = tester.getSize(fill);
          await tester.runAsync(() async {
            final recorder = ui.PictureRecorder();
            painter.paint(Canvas(recorder), size);
            final picture = recorder.endRecording();
            final image = await picture.toImage(
              size.width.ceil(),
              size.height.ceil(),
            );
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            int alpha(int x, int y) =>
                bytes.getUint8((y * image.width + x) * 4 + 3);
            final x = image.width ~/ 2;
            expect(alpha(x, 1), 0, reason: '横栏上方不能留下按钮填色');
            expect(alpha(x, 3), 0, reason: '填色边界必须是未放大的横栏，不能随底板扩张');
            expect(alpha(x, image.height - 2), 0, reason: '横栏下方不能留下按钮填色');
            expect(
              alpha(x, image.height ~/ 2),
              0,
              reason: '按住时整个胶囊填色必须透明，不能只清空横栏外部',
            );
            image.dispose();
            picture.dispose();
          });
          await gesture.cancel();
          await tester.pumpAndSettle();
        }
      });
    }
  }
  for (final direction in TextDirection.values) {
    testWidgets('按住滑选跟手，松手只切换一次，取消不切换：$direction', (tester) async {
      var selected = 0;
      final selections = <int>[];
      const labels = ['分析', '股票', '加密货币', '资产', '添加'];
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: direction,
            child: StatefulBuilder(
              builder: (context, setState) => Scaffold(
                bottomNavigationBar: FloatingBottomBar(
                  selectedIndex: selected,
                  labels: labels,
                  onSelected: (index) => setState(() {
                    selected = index;
                    selections.add(index);
                  }),
                  onAdd: () => fail('导航滑动不能触发添加'),
                ),
              ),
            ),
          ),
        ),
      );
      Finder tab(int i) => find.widgetWithText(InkWell, labels[i]);
      final start = tester.getCenter(tab(0));
      final end = tester.getCenter(tab(3));
      final gesture = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 120));
      await gesture.moveTo(Offset.lerp(start, end, .4)!);
      await tester.pump();
      await gesture.moveTo(Offset.lerp(start, end, .5)!);
      await tester.pump();
      final align = tester.widget<AnimatedAlign>(find.byType(AnimatedAlign));
      expect(align.alignment.resolve(direction).x, closeTo(0, .02));
      expect(selections, isEmpty);
      await gesture.moveTo(end);
      await tester.pump();
      expect(selections, isEmpty);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(selections, [3]);
      final cancel = await tester.startGesture(end);
      await cancel.moveTo(start);
      await tester.pump();
      await cancel.cancel();
      await tester.pumpAndSettle();
      expect(selections, [3]);
      final outside = await tester.startGesture(end);
      await outside.moveTo(start);
      await tester.pump();
      await outside.moveTo(start - const Offset(0, 120));
      await tester.pump();
      await outside.up();
      await tester.pumpAndSettle();
      expect(selections, [3]);
      expect(tester.takeException(), isNull);
    });
  }
  for (final labels in [
    const ['股票', '加密货币', '资产', '添加'],
    const ['分析', '股票', '加密货币', '资产', '添加'],
  ]) {
    for (final brightness in Brightness.values) {
      for (final reduceMotion in [false, true]) {
        testWidgets(
          '导航背景与内容同步放大，松开或取消复原：${labels.length}/$brightness/$reduceMotion',
          (tester) async {
            var taps = 0;
            var selected = 0;
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.data(brightness),
                home: MediaQuery(
                  data: MediaQueryData(disableAnimations: reduceMotion),
                  child: StatefulBuilder(
                    builder: (context, setState) => Scaffold(
                      bottomNavigationBar: FloatingBottomBar(
                        selectedIndex: selected,
                        labels: labels,
                        onSelected: (index) => setState(() {
                          selected = index;
                          taps++;
                        }),
                        onAdd: () {},
                      ),
                    ),
                  ),
                ),
              ),
            );
            for (final (index, label)
                in labels.take(labels.length - 1).indexed) {
              final tab = find.widgetWithText(InkWell, label);
              final animation = find.descendant(
                of: tab,
                matching: find.byType(AnimatedScale),
              );
              final transition = find.descendant(
                of: tab,
                matching: find.byType(ScaleTransition),
              );
              final bounds = tester.getRect(tab);
              final background = find.byKey(
                const ValueKey('bottom-tab-background'),
              );
              final backgroundBounds = tester.getRect(background);
              final glass = find.byType(ClipRRect).first;
              final glassBounds = tester.getRect(glass);
              final gesture = await tester.startGesture(bounds.center);
              await tester.pump(const Duration(milliseconds: 16));
              // 短触也应立即响应，不能等到 InkWell 的点击手势判定窗口结束。
              expect(
                tester.widget<AnimatedScale>(animation).scale,
                reduceMotion ? 1 : 1.4,
              );
              await tester.pump(const Duration(milliseconds: 150));
              await tester.pump(const Duration(milliseconds: 100));
              expect(
                tester.widget<AnimatedScale>(animation).scale,
                reduceMotion ? 1 : 1.4,
              );
              expect(
                tester.widget<ScaleTransition>(transition).scale.value,
                reduceMotion ? 1 : greaterThan(1),
              );
              expect(tester.getRect(tab), bounds);
              final barFactor = reduceMotion
                  ? 1.0
                  : (1 + 16 / glassBounds.width).clamp(1.0, 1.08);
              expect(
                tester.getRect(glass).width,
                closeTo(glassBounds.width * barFactor, .1),
              );
              expect(
                tester.getRect(glass).height,
                closeTo(glassBounds.height * barFactor, .1),
              );
              final factor = reduceMotion ? 1.0 : 1.4;
              expect(
                tester.getRect(background).width,
                closeTo(backgroundBounds.width * factor, .1),
              );
              expect(
                tester.getRect(background).height,
                closeTo(backgroundBounds.height * factor, .1),
              );
              // 浮层真实越过胶囊边缘，不能只在裁切区域内放大内容。
              final capsule = tester.getRect(find.byType(ClipRRect).first);
              expect(
                find.ancestor(of: background, matching: find.byType(ClipRRect)),
                findsNothing,
              );
              if (!reduceMotion) {
                expect(tester.getRect(background).top, lessThan(capsule.top));
                expect(
                  tester.getRect(background).bottom,
                  greaterThan(capsule.bottom),
                );
              }
              expect(taps, index);
              await gesture.up();
              await tester.pumpAndSettle();
              expect(tester.widget<ScaleTransition>(transition).scale.value, 1);
              expect(
                tester.getRect(background).width,
                closeTo(backgroundBounds.width, .1),
              );
              expect(
                tester.getRect(background).height,
                closeTo(backgroundBounds.height, .1),
              );
              expect(selected, index);
              expect(taps, index + 1);
              final cancelled = await tester.startGesture(bounds.center);
              await tester.pump(const Duration(milliseconds: 150));
              await cancelled.cancel();
              await tester.pumpAndSettle();
              expect(tester.widget<ScaleTransition>(transition).scale.value, 1);
              expect(taps, index + 1);
            }
            final add = findTooltip('添加');
            final glass = find.descendant(
              of: add,
              matching: find.byType(ClipRRect),
            );
            final original = tester.getRect(glass);
            final gesture = await tester.startGesture(tester.getCenter(add));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 900));
            expect(find.text(labels.last).hitTestable(), findsNothing);
            expect(
              tester.getRect(glass).width,
              closeTo(original.width * (reduceMotion ? 1 : 1.4), .1),
            );
            await gesture.up();
            await tester.pumpAndSettle();
            expect(tester.getRect(glass), original);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }
  for (final width in [393.0, 768.0]) {
    testWidgets('大字体中文导航与添加按钮等高：$width', (tester) async {
      tester.view.physicalSize = Size(width, 1024);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.8)),
            child: Scaffold(
              bottomNavigationBar: FloatingBottomBar(
                selectedIndex: 0,
                labels: const ['股票', '加密货币', '资产', '添加'],
                onSelected: (_) {},
                onAdd: () {},
              ),
            ),
          ),
        ),
      );
      final capsule = tester.getRect(find.byType(ClipRRect).first);
      final add = tester.getRect(findTooltip('添加'));
      expect(add.height, closeTo(capsule.height, 0.1));
      expect(add.top, closeTo(capsule.top, 0.1));
      expect(add.width, add.height);
      expect(tester.takeException(), isNull);
    });
  }
  for (final brightness in Brightness.values) {
    for (final scale in [1.0, 1.8, 2.0, 3.0]) {
      testWidgets(
        'floating tabs work on a narrow phone: $brightness / $scale',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          var selected = 0;
          var additions = 0;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.data(brightness),
              home: MediaQuery(
                data: MediaQueryData(
                  size: const Size(320, 640),
                  textScaler: TextScaler.linear(scale),
                ),
                child: Scaffold(
                  body: StatefulBuilder(
                    builder: (context, setState) => Align(
                      alignment: Alignment.bottomCenter,
                      child: FloatingBottomBar(
                        selectedIndex: selected,
                        labels: const ['Stocks', 'Crypto', 'Assets', 'Add'],
                        onSelected: (index) => setState(() => selected = index),
                        onAdd: () => additions++,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          if (scale == 1) {
            // 与参考设计一致：胶囊栏高度为 56 点，另加底部间距。
            expect(tester.getSize(find.byType(FloatingBottomBar)).height, 64);
            expect(tester.getSize(find.byType(ClipRRect).first).width, 216);
          }
          await tester.tap(find.text('Crypto'));
          await tester.pumpAndSettle();
          expect(selected, 1);
          final cryptoColor = tester
              .widget<Icon>(find.byIcon(Icons.currency_bitcoin_rounded))
              .color;
          expect(
            cryptoColor,
            brightness == Brightness.dark
                ? const Color(0xFF5B9CF6)
                : const Color(0xFF008AFF),
          );
          expect(
            tester.widget<Icon>(find.byIcon(Icons.show_chart_rounded)).color,
            brightness == Brightness.dark
                ? const Color(0xFFF5F5F7)
                : const Color(0xFF19181E),
            reason: '深色主题恢复浅色文字，浅色主题保留截图深色',
          );
          await tester.tap(findTooltip('Add'));
          await tester.pumpAndSettle();
          expect(additions, 1);
          expect(selected, 1);
          expect(find.byIcon(Icons.search), findsNothing);
          final addSize = tester.getSize(findTooltip('Add'));
          expect(addSize.width, addSize.height);
          expect(addSize.height, scale == 1 ? 56 : 44 + (12 * scale).ceil());
          expect(
            tester.getSize(find.byIcon(Icons.add_rounded)).height,
            addSize.height / 2,
          );
          expect(
            tester.getRect(find.byType(ClipRRect).first).right,
            lessThan(tester.getRect(findTooltip('Add')).left),
          );
          expect(
            tester.getCenter(findTooltip('Add')).dx,
            greaterThan(tester.getCenter(find.text('Assets')).dx),
          );
          for (final label in ['Stocks', 'Crypto', 'Assets']) {
            expect(
              tester.getSize(find.widgetWithText(InkWell, label)).height,
              greaterThanOrEqualTo(44),
            );
          }
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
