import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/app_press_motion.dart';
import 'package:assets/widgets/common/app_settings_menu.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final lang in ['zh', 'de', 'ar']) {
    testWidgets('快捷添加按当前操作排序，长按与点击互斥 $lang', (tester) async {
      final original = L10n.currentLang;
      addTearDown(() => L10n.applyLanguage(original));
      L10n.applyLanguage(lang);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = lang == 'zh'
          ? const Size(1024, 1366)
          : const Size(320, 568);
      addTearDown(tester.view.reset);
      int taps = 0;
      final results = <BottomAddAction>[];
      final pro = lang == 'zh';
      final current = pro ? BottomAddAction.dividend : BottomAddAction.asset;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light)
              .copyWith(platform: TargetPlatform.iOS),
          home: Scaffold(
            bottomNavigationBar: Directionality(
              textDirection: L10n.isRtl ? TextDirection.rtl : TextDirection.ltr,
              child: FloatingBottomBar(
                selectedIndex: 1,
                labels: const ['AI', 'A', 'B', 'C', '+'],
                action: current,
                hasHoldings: pro,
                pro: pro,
                onSelected: (_) {},
                onAdd: () => taps++,
                onQuickAdd: results.add,
              ),
            ),
          ),
        ),
      );
      final plus = find.byIcon(Icons.add_rounded);
      await tester.tap(plus);
      await tester.pumpAndSettle();
      expect(taps, 1);
      final items = find.byType(PopupMenuItem<BottomAddAction>);
      expect(items, findsNothing);
      await tester.longPress(plus);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final actions = tester
          .widgetList<PopupMenuItem<BottomAddAction>>(items)
          .map((w) => w.value)
          .toList();
      expect(actions.first, current);
      expect(actions.toSet().length, pro ? 5 : 4);
      expect(actions.contains(BottomAddAction.dividend), pro);
      expect(find.text('Pro'), findsNWidgets(pro ? 0 : 2));
      expect(
        tester.getBottomLeft(items.last).dy,
        lessThan(tester.getTopLeft(plus).dy),
      );
      await tester.tap(items.last);
      await tester.pumpAndSettle();
      expect(results, [actions.last]);
      // 菜单抢占指针，原按钮没有收到抬起事件。
      final held = await tester.startGesture(tester.getCenter(plus));
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();
      expect(items, findsWidgets);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(items, findsNothing);
      expect(results, hasLength(1));
      await tester.tap(plus);
      await tester.pumpAndSettle();
      expect(taps, 2);
      await held.up();
    });
  }

  testWidgets('滚动列表短按即时反馈，移出或取消恢复，禁用和减少动态效果不缩放', (tester) async {
    int taps = 0;
    for (final reduced in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Scaffold(
              body: ListView(
                children: [
                  AppSettingsMenu(entries: [(Icons.add, 'add', () {})]),
                  FilterPill(
                    label: 'filter',
                    selected: false,
                    onTap: () => taps++,
                  ),
                  const AppPressMotion(
                    effect: AppPress.primary,
                    enabled: false,
                    child: Text('disabled'),
                  ),
                  const SizedBox(height: 1250),
                ],
              ),
            ),
          ),
        ),
      );
      for (final (target, scale) in [
        (find.byType(AppSettingsMenu), 1.10),
        (find.byType(FilterPill), 1.04),
        (find.text('disabled'), 1.0),
      ]) {
        final surface = find.ancestor(
          of: target,
          matching: find.byType(AppPressMotion),
        );
        final transforms = find.descendant(
          of: surface.evaluate().isEmpty ? target : surface,
          matching: find.byType(Transform),
        );
        double value() =>
            tester.widget<Transform>(transforms.first).transform.storage.first;
        final g = await tester.startGesture(tester.getCenter(target));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        if (!reduced && scale > 1) {
          expect(value(), greaterThan(1));
        } else {
          expect(value(), 1);
        }
        await g.moveBy(const Offset(40, 0));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 160));
        expect(value(), 1);
        await g.cancel();
        await tester.pumpAndSettle();
      }
    }
    expect(taps, 0);
  });
}
