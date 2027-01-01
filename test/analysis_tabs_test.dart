import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/analysis/analysis_tabs.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('六个分析页按文字宽度滚动，滑块匹配所选项，平板旋转后恢复等宽', (t) async {
    addTearDown(() => L10n.applyLanguage('zh'));
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 850);
    addTearDown(t.view.reset);
    final pages = PageController(keepPage: false);
    addTearDown(pages.dispose);
    L10n.applyLanguage('en');
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalysisPager(
            controller: pages,
            overview: true,
            itemBuilder: (_, _) => const SizedBox.expand(),
          ),
        ),
      ),
    );
    final tabs = find.byType(AnalysisTab);
    expect(t.getSize(tabs.first).width, lessThan(t.getSize(tabs.at(2)).width));
    for (var i = 0; i < 6; i++) {
      pages.jumpToPage(i);
      await t.pumpAndSettle();
      final label = t.getRect(tabs.at(i));
      final slider = t.getRect(
        find.byKey(const ValueKey('analysis-selection')),
      );
      expect(slider.center.dx, closeTo(label.center.dx, .01));
      expect(slider.width, closeTo(label.width, .01));
      expect(label.left, greaterThanOrEqualTo(15.9));
      expect(label.right, lessThanOrEqualTo(374.1));
    }
    t.view.physicalSize = const Size(1600, 850);
    await t.pumpAndSettle();
    expect(t.getSize(tabs.first), t.getSize(tabs.last));
  });
  testWidgets('31 种语言的选中标签完整可见，小屏大字下也能滑到最后一项', (tester) async {
    addTearDown(() => L10n.applyLanguage('zh'));
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final code in L10n.languages.keys) {
      L10n.applyLanguage(code);
      final rtl = code == 'ar' || code == 'he';
      final pages = PageController(keepPage: false);
      addTearDown(pages.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: Scaffold(
              body: AnalysisPager(
                key: ValueKey(code),
                controller: pages,
                itemBuilder: (_, _) => const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        pages.jumpToPage(i);
        await tester.pumpAndSettle();
        final tab = find.byType(AnalysisTab).at(i);
        expect(tester.widget<AnalysisTab>(tab).selected, isTrue, reason: code);
        final rect = tester.getRect(tab);
        expect(rect.left, greaterThanOrEqualTo(15.5), reason: code);
        expect(rect.right, lessThanOrEqualTo(304.5), reason: code);
        expect(tester.takeException(), isNull, reason: code);
      }
    }
  });

  for (final direction in TextDirection.values) {
    testWidgets('蓝底白字，超宽标签栏与正文同步翻页且刷新不回跳 $direction', (tester) async {
      final rtl = direction == TextDirection.rtl;
      L10n.applyLanguage(rtl ? 'ar' : 'de');
      addTearDown(() => L10n.applyLanguage('zh'));
      final inner = PageController();
      final outer = PageController();
      addTearDown(inner.dispose);
      addTearDown(outer.dispose);
      Widget app() => MaterialApp(
        home: Directionality(
          textDirection: direction,
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: 280,
                child: PageView(
                  controller: outer,
                  children: [
                    AnalysisPager(
                      controller: inner,
                      itemBuilder: (_, _) => const SizedBox.expand(),
                    ),
                    const Placeholder(),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      final strip = find.byKey(const ValueKey('analysis-strip'));
      final scroll = tester.widget<SingleChildScrollView>(strip).controller!;
      final forward = Offset(rtl ? 200 : -200, 0);
      final thumb = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('analysis-selection')),
      );
      expect(
        (thumb.decoration as BoxDecoration).color,
        AppColors.primaryButton,
      );
      final first = find.byType(AnalysisTab).first;
      expect(
        tester
            .widget<Text>(
              find.descendant(of: first, matching: find.byType(Text)),
            )
            .style!
            .color,
        AppColors.onAccent,
      );
      expect(scroll.position.maxScrollExtent, greaterThan(0));
      await tester.drag(strip, forward);
      await tester.pumpAndSettle();
      expect(inner.page, 1);
      final moved = scroll.offset;
      expect(moved, greaterThan(0));
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(scroll.offset, moved);
      await tester.drag(strip, -forward);
      await tester.pumpAndSettle();
      expect(scroll.offset, 0);
      expect(inner.page, 0);
      expect(outer.page, 0);
      for (var page = 1; page <= 3; page++) {
        await tester.drag(strip, forward);
        await tester.pumpAndSettle();
        expect(inner.page, page);
      }
      expect(scroll.offset, scroll.position.maxScrollExtent);
      expect(inner.page, 3);
      expect(outer.page, 0);
    });
    testWidgets('分析标签跟手、回弹、垂直滚动和首尾页交接 $direction', (tester) async {
      final rtl = direction == TextDirection.rtl;
      L10n.applyLanguage(rtl ? 'ar' : 'zh');
      addTearDown(() => L10n.applyLanguage('zh'));
      final outer = PageController(initialPage: 1);
      final inner = PageController();
      final list = ScrollController();
      addTearDown(outer.dispose);
      addTearDown(inner.dispose);
      addTearDown(list.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: direction,
            child: Scaffold(
              body: PageView(
                controller: outer,
                children: [
                  const Placeholder(),
                  AnalysisPager(
                    controller: inner,
                    itemBuilder: (context, i) => i == 0
                        ? ListView(
                            controller: list,
                            children: const [SizedBox(height: 2000)],
                          )
                        : const ColoredBox(color: Colors.white),
                  ),
                  const Placeholder(),
                ],
              ),
            ),
          ),
        ),
      );
      final body = find.byKey(const ValueKey('analysis-pages'));
      final thumb = find.byKey(const ValueKey('analysis-selection'));
      final width = tester.getSize(body).width;
      final forward = Offset(rtl ? width : -width, 0);
      await tester.drag(body, const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(list.offset, greaterThan(0));
      expect(inner.page, 0);
      await tester.drag(body, -forward * .72);
      await tester.pumpAndSettle();
      expect(outer.page, 0);
      outer.jumpToPage(1);
      await tester.pumpAndSettle();
      expect(inner.page, 0);
      final initial = tester.getCenter(thumb);
      final gesture = await tester.startGesture(tester.getCenter(body));
      await gesture.moveBy(forward * .26);
      await tester.pump(const Duration(milliseconds: 100));
      expect(inner.page, inExclusiveRange(.1, .4));
      final shift = tester.getCenter(thumb).dx - initial.dx;
      expect(
        shift,
        closeTo((rtl ? -1 : 1) * tester.getSize(thumb).width * inner.page!, .1),
      );
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(inner.page, 0);
      await tester.tap(find.byKey(const ValueKey('analysisAnnual')));
      await tester.pumpAndSettle();
      expect(inner.page, 2);
      await tester.drag(body, -forward * .72);
      await tester.pumpAndSettle();
      expect(inner.page, 1);
      await tester.drag(body, forward * .72);
      await tester.pumpAndSettle();
      expect(inner.page, 2);
      await tester.fling(body, forward * 1.4, 2500);
      await tester.pumpAndSettle();
      expect(inner.page, 3);
      expect(outer.page, 1);
      await tester.drag(
        find.byKey(const ValueKey('dividendOverviewTitle')),
        forward * .72,
      );
      await tester.pumpAndSettle();
      expect(outer.page, 2);
    });
  }
}
