import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final direction in TextDirection.values) {
    testWidgets('按住滑选跟手，松手只切换一次，取消不切换：$direction', (tester) async {
      var selected = 0;
      final selections = <int>[];
      const labels = ['分析', '股票', '数字币', '资产', '添加'];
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
    const ['股票', '数字币', '资产', '添加'],
    const ['分析', '股票', '数字币', '资产', '添加'],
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
              expect(
                tester.getRect(glass).width,
                closeTo(glassBounds.width * (reduceMotion ? 1 : 1.08), .1),
              );
              expect(
                tester.getRect(glass).height,
                closeTo(glassBounds.height * (reduceMotion ? 1 : 1.08), .1),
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
            final add = find.byTooltip('添加');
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
                labels: const ['股票', '数字币', '资产', '添加'],
                onSelected: (_) {},
                onAdd: () {},
              ),
            ),
          ),
        ),
      );
      final capsule = tester.getRect(find.byType(ClipRRect).first);
      final add = tester.getRect(find.byTooltip('添加'));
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
                : const Color(0xFF007AFF),
          );
          await tester.tap(find.byTooltip('Add'));
          await tester.pumpAndSettle();
          expect(additions, 1);
          expect(selected, 1);
          expect(find.byIcon(Icons.search), findsNothing);
          final addSize = tester.getSize(find.byTooltip('Add'));
          expect(addSize.width, addSize.height);
          expect(addSize.height, scale == 1 ? 56 : 44 + (12 * scale).ceil());
          expect(
            tester.getSize(find.byIcon(Icons.add_rounded)).height,
            addSize.height / 2,
          );
          expect(
            tester.getRect(find.byType(ClipRRect).first).right,
            lessThan(tester.getRect(find.byTooltip('Add')).left),
          );
          expect(
            tester.getCenter(find.byTooltip('Add')).dx,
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
