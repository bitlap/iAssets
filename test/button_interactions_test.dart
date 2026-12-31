import 'dart:async';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/common/app_button_style.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/dialog_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('表单自管加载时禁止重复提交，完成后恢复且不出现第二个转圈', (tester) async {
    final completion = Completer<void>();
    var count = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: confirmButton(
            text: 'Save',
            autoLoading: false,
            onTap: () async {
              count++;
              await completion.future;
            },
          ),
        ),
      ),
    );
    final save = find.byType(FilledButton);
    await tester.tap(save);
    await tester.pump();
    await tester.tap(save);
    expect(count, 1);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    completion.complete();
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(count, 2);
  });

  tearDown(() => L10n.applyLanguage('zh'));
  for (final brightness in Brightness.values) {
    test('处理中保留主色，普通禁用操作使用灰色底 $brightness', () {
      final dark = brightness == Brightness.dark;
      const states = {WidgetState.disabled};
      final busy = AppButtonStyle.filled(dark: dark, busy: true);
      final disabled = AppButtonStyle.filled(dark: dark);
      expect(busy.backgroundColor!.resolve(states), AppColors.primaryButton);
      expect(busy.foregroundColor!.resolve(states), AppColors.onAccent);
      expect(
        disabled.backgroundColor!.resolve(states),
        isNot(AppColors.primaryButton),
      );
    });

    testWidgets('异步主操作防连点、状态不跳动且失败后可重试：$brightness', (tester) async {
      AppColors.applyBrightness(brightness);
      var count = 0;
      var failed = false;
      var completion = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 220,
                child: confirmButton(
                  key: const ValueKey('save'),
                  text: L10n.t('btnSave'),
                  onTap: () async {
                    count++;
                    try {
                      await completion.future;
                    } catch (_) {
                      failed = true;
                    }
                  },
                ),
              ),
            ),
          ),
        ),
      );
      final button = find.byKey(const ValueKey('save'));
      final initial = tester.getSize(button);
      await tester.tap(button);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.getSize(button), initial);
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await tester.tap(button);
      expect(count, 1);
      completion.completeError(StateError('存储失败'));
      await tester.pumpAndSettle();
      expect(failed, isTrue);
      expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
      completion = Completer<void>();
      await tester.tap(button);
      await tester.pump();
      expect(count, 2);
      completion.complete();
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.getSize(button), initial);
    });

    testWidgets('全部语言大字体进度不溢出且尺寸稳定：$brightness', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      AppColors.applyBrightness(brightness);
      for (final language in L10n.languages.keys) {
        L10n.applyLanguage(language);
        var busy = false;
        late StateSetter update;
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: AppTheme.data(brightness),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 568),
                textScaler: TextScaler.linear(2),
              ),
              child: Directionality(
                textDirection: L10n.isRtl
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: Scaffold(
                  body: StatefulBuilder(
                    builder: (context, setState) {
                      update = setState;
                      return Center(
                        child: SizedBox(
                          width: 220,
                          child: confirmButton(
                            key: const ValueKey('localized'),
                            text: L10n.t('btnSave'),
                            loading: busy,
                            onTap: () {},
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        final before = tester.getSize(find.byKey(const ValueKey('localized')));
        update(() => busy = true);
        await tester.pump();
        expect(
          tester.getSize(find.byKey(const ValueKey('localized'))),
          before,
          reason: language,
        );
        expect(tester.takeException(), isNull, reason: language);
        expect(L10n.t('btnSaving'), isNot('btnSaving'));
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });
  }

  testWidgets('并排主次按钮在长进度文案下等高', (tester) async {
    L10n.applyLanguage('de');
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              child: actionButtonRow(
                onCancel: () {},
                onConfirm: () {},
                confirmText: L10n.t('btnDelete'),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(IntrinsicHeight), findsOneWidget);
    expect(
      tester.getSize(find.byType(FilledButton)).height,
      tester.getSize(find.byType(OutlinedButton)).height,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('减少动态效果时按下不缩放、保存不用旋转进度且弹窗无位移', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.dark),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Builder(
            builder: (context) {
              expect(appSheetAnimationStyle(context).duration, Duration.zero);
              expect(AppButtonStyle.duration(context), Duration.zero);
              return Scaffold(
                body: Column(
                  children: [
                    FilledButton(onPressed: () {}, child: const Text('按下')),
                    confirmButton(
                      key: const ValueKey('busy'),
                      onTap: null,
                      text: L10n.t('btnSave'),
                      loading: true,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('按下')),
    );
    await tester.pump();
    final scales = tester.widgetList<AnimatedScale>(find.byType(AnimatedScale));
    expect(scales, isNotEmpty);
    expect(
      scales.every(
        (scale) => scale.scale == 1 && scale.duration == Duration.zero,
      ),
      isTrue,
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byIcon(Icons.hourglass_top_rounded), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  for (final brightness in Brightness.values) {
    testWidgets('市场筛选选中蓝底白字，未选中保留市场颜色：$brightness', (tester) async {
      AppColors.applyBrightness(brightness);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: Scaffold(
            body: Column(
              children: [
                FilterPill(label: '新增', selected: true, onTap: () {}),
                FilterPill(
                  label: '纳斯达克',
                  selected: true,
                  color: Colors.red,
                  onTap: () {},
                ),
                FilterPill(
                  label: '纽交所',
                  selected: false,
                  color: Colors.red,
                  onTap: () {},
                ),
              ],
            ),
          ),
        ),
      );
      final pills = tester
          .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
          .toList();
      expect(
        (pills[0].decoration! as BoxDecoration).color,
        AppColors.primaryButton,
      );
      expect(
        (pills[1].decoration! as BoxDecoration).color,
        AppColors.primaryButton,
      );
      expect(
        (pills[1].decoration! as BoxDecoration).border,
        Border.all(color: AppColors.primaryButton, width: .5),
      );
      expect(tester.widget<Text>(find.text('新增')).style!.color, Colors.white);
      expect(tester.widget<Text>(find.text('纳斯达克')).style!.color, Colors.white);
      expect(tester.widget<Text>(find.text('纽交所')).style!.color, Colors.red);
      expect((pills[2].decoration! as BoxDecoration).color, Colors.transparent);
    });
  }
}
