import 'dart:io';

import 'package:assets/main.dart';
import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));

  for (final (theme, width, scale, reduceMotion) in [
    ('light', 390.0, 1.0, false),
    ('dark', 390.0, 1.0, false),
    ('light', 1024.0, 2.0, false),
    ('dark', 1024.0, 2.0, false),
    ('light', 390.0, 1.0, true),
    ('dark', 390.0, 1.0, true),
  ]) {
    testWidgets('跨页切换不回跳，连点与手势同步：$theme/$width/$scale/$reduceMotion', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1200);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: reduceMotion);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      });
      AppTheme.apply(theme);
      L10n.applyLanguage('zh');
      await tester.pumpWidget(const MyApp());
      // 等待真实首页的本地数据读取，避免卸载后仍有异步页面更新。
      for (var i = 0; i < 25; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      FloatingBottomBar bar() => tester.widget(find.byType(FloatingBottomBar));
      Future<void> select(int index) async {
        final label = bar().labels[index];
        await tester.tap(
          find.descendant(
            of: find.byType(FloatingBottomBar),
            matching: find.text(label),
          ),
        );
        await tester.pump();
      }

      Future<void> staysSelected(int index) async {
        for (var frame = 0; frame < 25; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(bar().selectedIndex, index, reason: 'frame $frame');
        }
      }

      await select(2);
      await staysSelected(2);
      await select(0);
      await staysSelected(0);
      // 动画中途开始拖动后，按钮应回到手势最终停留的页面。
      await select(2);
      await tester.pump(const Duration(milliseconds: 80));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PageView)),
      );
      await gesture.moveBy(Offset(width * .4, 0));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.up();
      await tester.pump(const Duration(seconds: 1));
      expect(
        bar().selectedIndex,
        tester
            .widget<PageView>(find.byType(PageView))
            .controller!
            .page!
            .round(),
      );

      // 重复点击正在切入的目标不应让选中项回跳。
      await select(0);
      await staysSelected(0);
      await select(2);
      await tester.pump(const Duration(milliseconds: 40));
      await select(2);
      await staysSelected(2);
      for (var i = 0; i < 15; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.tap(find.byTooltip(AppConfig.btnAdd));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(AssetConfig.titleAddAsset), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      await select(0);
      await staysSelected(0);
      await select(2);
      await tester.pump(const Duration(milliseconds: 80));
      await select(0);
      await tester.pump(const Duration(milliseconds: 40));
      await select(1);
      await staysSelected(1);

      await tester.drag(find.byType(PageView), Offset(-width * .8, 0));
      await tester.pump(const Duration(seconds: 1));
      expect(bar().selectedIndex, 2);
      await tester.drag(find.byType(PageView), Offset(width * .8, 0));
      await tester.pump(const Duration(seconds: 1));
      expect(bar().selectedIndex, 1);
      expect(tester.takeException(), isNull);
      // 页面在动画中销毁时，旧的异步回调不能再次更新状态。
      await select(2);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
    });
  }
}
