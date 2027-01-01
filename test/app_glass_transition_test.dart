import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/common/app_glass_transition.dart';
import 'package:assets/widgets/common/app_popup_menu.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final tablet in [false, true]) {
    testWidgets('共用面板按设备选择动效，并在收起时保留结果 tablet=$tablet', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(tablet ? 1024 : 390, 844);
      tester.view.display.size = tester.view.physicalSize;
      addTearDown(tester.view.reset);
      addTearDown(tester.view.display.resetSize);
      int? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showAppBottomSheet<int>(
                    context: context,
                    builder: (ctx) => AppActionSheet(
                      title: 'Sheet',
                      child: TextButton(
                        onPressed: () => Navigator.pop(ctx, 42),
                        child: const Text('Done'),
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      final transition = find.byType(AppGlassTransition);
      final motion = tester.widget<AppGlassTransition>(transition);
      expect(
        motion.presentation,
        tablet ? GlassPresentation.dialog : GlassPresentation.sheet,
      );
      expect(motion.progress.value, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(motion.progress.value, 1);
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      expect(result, 42);
      expect(motion.progress.value, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(transition, findsNothing);
    });
  }
  testWidgets('菜单以触发按钮为轴，反向收起不重建菜单项', (tester) async {
    int builds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomRight,
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAnchoredPanel<void>(
                  context: context,
                  preferAbove: true,
                  constraints: const BoxConstraints.tightFor(
                    width: 190,
                    height: 160,
                  ),
                  child: Builder(
                    builder: (_) {
                      builds++;
                      return const Text('Menu');
                    },
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final motion = tester.widget<AppGlassTransition>(
      find.byType(AppGlassTransition),
    );
    expect(motion.origin.x, greaterThan(.6));
    expect(motion.origin.y, greaterThan(.6));
    expect(motion.progress.value, inExclusiveRange(0, 1));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(builds, 1);
    expect(find.text('Menu'), findsNothing);
  });
  testWidgets('菜单在展开初段和收回末段仍能看清缩放', (tester) async {
    final progress = AnimationController(vsync: tester);
    addTearDown(progress.dispose);
    await tester.pumpWidget(
      AppGlassTransition(
        progress: progress,
        presentation: GlassPresentation.menu,
        child: const SizedBox.expand(),
      ),
    );
    final scale = find.descendant(
      of: find.byType(AppGlassTransition),
      matching: find.byType(Transform),
    );
    for (final value in [.25, 1.0, .25]) {
      progress.value = value;
      await tester.pump();
      final transform = tester.widget<Transform>(scale).transform;
      expect(transform.entry(1, 1), value == 1 ? equals(1.0) : lessThan(.7));
      expect(
        tester.widget<Opacity>(find.byType(Opacity)).opacity,
        greaterThan(.7),
      );
    }
  });
  testWidgets('减少动态效果时弹窗直接显示，开关无延时', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAppDialog<void>(
                context: context,
                builder: (_) => const Dialog(child: Text('Ready')),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    final route = ModalRoute.of(tester.element(find.text('Ready')))!;
    expect(route.transitionDuration, Duration.zero);
    expect(route.reverseTransitionDuration, Duration.zero);
    expect(route.animation!.value, 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Ready'), findsNothing);
  });
}
