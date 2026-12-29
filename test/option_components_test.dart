import 'package:assets/widgets/common/app_choice_chip.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_filter_tabs.dart';
import 'package:assets/widgets/common/app_glass.dart';
import 'package:assets/widgets/common/app_option_tile.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/dialog_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final direction in TextDirection.values) {
    testWidgets('筛选按钮在 $direction 切换可见选项时不移动，跳转时露出末项', (tester) async {
      var value = 0;
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: direction,
              child: SizedBox(
                width: 220,
                child: StatefulBuilder(
                  builder: (_, setState) {
                    update = setState;
                    return AppFilterTabs<int>(
                      prefix: 'selection',
                      options: List.generate(12, (i) => i),
                      value: value,
                      label: (i) => 'A$i',
                      onChanged: (i) => update(() => value = i),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      final second = find.byKey(const ValueKey('selection-2'));
      final before = tester.getRect(second);
      await tester.tap(second);
      await tester.pumpAndSettle();
      expect(value, 2);
      expect(tester.getRect(second), before);
      update(() => value = 11);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('selection-11')).hitTestable(),
        findsOneWidget,
      );
    });
  }

  testWidgets('选项按钮切换时不增加勾号、不挤动相邻文字', (tester) async {
    for (final embedded in [false, true]) {
      var selected = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => Wrap(
                children: [
                  appChoiceChip(
                    embedded: embedded,
                    label: const Text('公司分析'),
                    selected: selected,
                    onSelected: (value) => update(() => selected = value),
                  ),
                  const Text('AI 半导体'),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final chip = find.byType(ChoiceChip);
      final title = find.text('公司分析');
      final neighbor = find.text('AI 半导体');
      final before = [
        tester.getRect(chip),
        tester.getRect(title),
        tester.getRect(neighbor),
      ];
      for (final active in [true, false]) {
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(chip).selected, active);
        expect(tester.widget<ChoiceChip>(chip).showCheckmark, isFalse);
        expect(tester.widget<ChoiceChip>(chip).pressElevation, 0);
        expect([
          tester.getRect(chip),
          tester.getRect(title),
          tester.getRect(neighbor),
        ], before);
      }
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('卡片内选项在 $brightness 使用主题底色，选中后使用主按钮颜色', (tester) async {
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      AppColors.applyBrightness(brightness);
      addTearDown(() => AppColors.applyBrightness(previous));
      var selected = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, update) => appChoiceChip(
                embedded: true,
                label: const Text('每天'),
                selected: selected,
                onSelected: (value) => update(() => selected = value),
              ),
            ),
          ),
        ),
      );
      final chip = find.byType(ChoiceChip);
      for (final active in [false, true, false]) {
        if (active != selected) await tester.tap(chip);
        await tester.pumpAndSettle();
        final ink = tester.widget<Ink>(
          find.descendant(of: chip, matching: find.byType(Ink)),
        );
        expect(
          (ink.decoration! as ShapeDecoration).color,
          active ? AppColors.primaryButton : AppColors.surfaceMuted,
        );
        expect(
          DefaultTextStyle.of(tester.element(find.text('每天'))).style.color,
          active ? AppColors.onAccent : AppColors.textPrimary,
        );
        expect(tester.widget<ChoiceChip>(chip).side, BorderSide.none);
      }
    });

    testWidgets('选项、主次按钮与标签在 $brightness 使用统一尺寸和配色', (tester) async {
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      AppColors.applyBrightness(brightness);
      addTearDown(() => AppColors.applyBrightness(previous));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: Scaffold(
            body: Column(
              children: [
                appOptionTile(
                  key: const ValueKey('one'),
                  title: const Text('现金'),
                  leading: const Icon(Icons.payments),
                ),
                appOptionTile(
                  key: const ValueKey('two'),
                  title: const Text('现金'),
                  subtitle: const Text('当前余额'),
                  leading: const Icon(Icons.payments),
                ),
                appChoiceChip(
                  key: const ValueKey('selected'),
                  label: const Text('降序'),
                  selected: true,
                  avatar: const Icon(Icons.arrow_downward),
                  onSelected: (_) {},
                ),
                confirmButton(
                  key: const ValueKey('primary'),
                  onTap: () {},
                  text: '确定',
                  bgColor: AppColors.primaryButton,
                ),
                cancelButton(
                  key: const ValueKey('secondary'),
                  onTap: () {},
                  text: '取消',
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const ValueKey('one'))).height,
        AppOptionSpacing.height,
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('two'))).height,
        AppOptionSpacing.height,
      );
      final selected = tester.widget<ChoiceChip>(
        find.byKey(const ValueKey('selected')),
      );
      expect(
        find.ancestor(
          of: find.byType(ChoiceChip),
          matching: find.byType(AppGlass),
        ),
        findsNothing,
      );
      expect(selected.materialTapTargetSize, MaterialTapTargetSize.padded);
      expect(selected.side!.color, selected.selectedColor);
      expect(selected.showCheckmark, isFalse);
      expect(selected.selectedColor, AppColors.primaryButton);
      expect(selected.labelStyle!.color, AppColors.onAccent);
      expect(
        IconTheme.of(tester.element(find.byIcon(Icons.arrow_downward))).color,
        AppColors.onAccent,
      );
      final primary = tester
          .getSize(find.byKey(const ValueKey('primary')))
          .height;
      final secondary = tester
          .getSize(find.byKey(const ValueKey('secondary')))
          .height;
      expect(primary, greaterThanOrEqualTo(48));
      expect(secondary, closeTo(primary, .01));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('选项的长文字在窄屏和大字体下自然增高', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: appOptionTile(
              key: const ValueKey('long'),
              title: const Text('这是一个较长的自定义资产分类名称，应该保持完整换行'),
              subtitle: const Text('按当前余额记录该资产，说明文字随屏幕宽度和系统字体自然展开'),
              leading: const Icon(Icons.account_balance),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('long'))).height,
      greaterThan(AppOptionSpacing.height),
    );
    expect(tester.takeException(), isNull);
  });
}
