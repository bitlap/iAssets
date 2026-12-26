import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_glass.dart';
import 'package:assets/widgets/common/app_number_field.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/currency_selector.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:assets/widgets/common/section_title.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// 这些是 Flutter 平台行为与窗口布局检查，不代表 Android 原生工程或真机验收。
const windows = [
  (
    'android-buttons',
    TargetPlatform.android,
    Size(320, 568),
    EdgeInsets.only(top: 24, bottom: 48),
  ),
  (
    'android-gesture',
    TargetPlatform.android,
    Size(412, 915),
    EdgeInsets.only(top: 32, bottom: 24),
  ),
  (
    'android-landscape',
    TargetPlatform.android,
    Size(915, 412),
    EdgeInsets.only(left: 36, right: 36, bottom: 24),
  ),
  (
    'android-tablet',
    TargetPlatform.android,
    Size(800, 1280),
    EdgeInsets.only(top: 24, bottom: 24),
  ),
  (
    'android-tablet-landscape',
    TargetPlatform.android,
    Size(1280, 800),
    EdgeInsets.only(top: 24, bottom: 24),
  ),
  (
    'iphone-small',
    TargetPlatform.iOS,
    Size(320, 568),
    EdgeInsets.only(top: 20),
  ),
  ('iphone-home', TargetPlatform.iOS, Size(375, 667), EdgeInsets.only(top: 20)),
  (
    'iphone-notch',
    TargetPlatform.iOS,
    Size(393, 852),
    EdgeInsets.only(top: 59, bottom: 34),
  ),
  (
    'iphone-landscape',
    TargetPlatform.iOS,
    Size(852, 393),
    EdgeInsets.only(left: 59, right: 59, bottom: 21),
  ),
  (
    'ipad-mini',
    TargetPlatform.iOS,
    Size(744, 1133),
    EdgeInsets.only(top: 24, bottom: 20),
  ),
  (
    'ipad-portrait',
    TargetPlatform.iOS,
    Size(1024, 1366),
    EdgeInsets.only(top: 24, bottom: 20),
  ),
  (
    'ipad-landscape',
    TargetPlatform.iOS,
    Size(1366, 1024),
    EdgeInsets.only(top: 24, bottom: 20),
  ),
  (
    'ipad-half',
    TargetPlatform.iOS,
    Size(600, 900),
    EdgeInsets.only(top: 24, bottom: 20),
  ),
  (
    'ipad-narrow',
    TargetPlatform.iOS,
    Size(320, 900),
    EdgeInsets.only(top: 24, bottom: 20),
  ),
];

void main() {
  for (final keyboard in [211.0, 270.0]) {
    testWidgets('Android 横屏键盘 $keyboard 下完整显示金额输入行和保存按钮', (tester) async {
      final amount = TextEditingController(text: '123.45');
      addTearDown(amount.dispose);
      tester.view.physicalSize = const Size(915, 412);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(915, 412),
              padding: const EdgeInsets.only(top: 24),
              viewInsets: EdgeInsets.only(bottom: keyboard),
            ),
            child: Scaffold(
              resizeToAvoidBottomInset: false,
              body: Align(
                alignment: Alignment.bottomCenter,
                child: AppSheetForm(
                  title: '添加现金',
                  confirmText: 'Save',
                  onConfirm: () {},
                  fields: [
                    const SizedBox(height: 240),
                    AppNumberField(controller: amount, hintText: '0.00'),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      final viewport = find
          .ancestor(of: field, matching: find.byType(SingleChildScrollView))
          .first;
      final bounds = tester.getRect(field);
      final visible = tester.getRect(viewport);
      expect(bounds.top, greaterThanOrEqualTo(visible.top - .1));
      expect(bounds.bottom, lessThanOrEqualTo(visible.bottom + .1));
      final save = find.widgetWithText(FilledButton, 'Save');
      final button = tester.getRect(save);
      expect(button.bottom, lessThanOrEqualTo(412 - keyboard));
      expect(button.overlaps(bounds), isFalse);
      expect(save.hitTestable(), findsOneWidget);
      expect(field.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  for (final (name, platform, size, insets) in windows) {
    for (final brightness in Brightness.values) {
      for (final (language, scale, contrast, motion) in [
        ('zh', 1.0, false, false),
        ('ar', 2.0, true, true),
      ]) {
        testWidgets('$name / $brightness / $language / $scale', (tester) async {
          debugDefaultTargetPlatformOverride = platform;
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          AppColors.applyBrightness(brightness);
          L10n.applyLanguage(language);
          final media = ValueNotifier(
            MediaQueryData(
              size: size,
              padding: insets,
              viewPadding: insets,
              textScaler: TextScaler.linear(scale),
              highContrast: contrast,
              disableAnimations: motion,
            ),
          );
          addTearDown(() {
            debugDefaultTargetPlatformOverride = null;
            tester.view.reset();
            media.dispose();
            AppColors.applyBrightness(Brightness.dark);
            L10n.applyLanguage('zh');
          });
          var selected = 0;
          var currency = 'USD';
          var saved = 0;
          final labels = ['分析', '股票', '加密货币', '资产', '添加'];
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.data(brightness).copyWith(platform: platform),
              builder: (context, child) =>
                  ValueListenableBuilder<MediaQueryData>(
                    valueListenable: media,
                    builder: (_, value, _) => MediaQuery(
                      data: value,
                      child: Directionality(
                        textDirection: language == 'ar'
                            ? TextDirection.rtl
                            : TextDirection.ltr,
                        child: child!,
                      ),
                    ),
                  ),
              home: StatefulBuilder(
                builder: (context, setState) => Scaffold(
                  resizeToAvoidBottomInset: false,
                  body: SafeArea(
                    bottom: false,
                    child: Column(
                      children: [
                        AnimatedHomeHeader(
                          page: 0,
                          analysisTitle: '分析',
                          stockTitle: '股票',
                          cryptoTitle: '加密货币',
                          assetTitle: '资产',
                          currency: currency,
                          onSelectCurrency: (anchor) => CurrencySelector.show(
                            context: anchor,
                            selectedCurrency: currency,
                            onCurrencyChanged: (value) =>
                                setState(() => currency = value),
                          ),
                          onBackup: () {},
                          onSettings: () {},
                          onPrivacy: () {},
                        ),
                        Expanded(
                          child: Stack(
                            children: [
                              ListView(
                                padding: EdgeInsets.only(
                                  bottom: FloatingBottomBar.contentInset(
                                    context,
                                  ),
                                ),
                                children: [
                                  const SummaryCardFrame(
                                    child: StatMetricCard(
                                      label: '持仓市值',
                                      value: '123,456.78',
                                      valueColor: Colors.blue,
                                    ),
                                  ),
                                  FilterPill(
                                    label: '全部交易账户',
                                    selected: true,
                                    onTap: () {},
                                  ),
                                  TextButton(
                                    key: const ValueKey('open-form'),
                                    onPressed: () => showAppBottomSheet<void>(
                                      context: context,
                                      builder: (sheetContext) => AppSheetForm(
                                        title: language == 'ar'
                                            ? 'تعديل سجل توزيعات الأرباح'
                                            : '编辑派息记录',
                                        confirmText: 'Save',
                                        fields: [
                                          for (
                                            var index = 0;
                                            index < 4;
                                            index++
                                          )
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 16,
                                              ),
                                              child: TextField(
                                                key: ValueKey('field-$index'),
                                                decoration: appInputDecoration(
                                                  labelText: 'Amount $index',
                                                ),
                                              ),
                                            ),
                                        ],
                                        onConfirm: () {
                                          saved++;
                                          Navigator.pop(sheetContext);
                                        },
                                      ),
                                    ),
                                    child: const Text('Open form'),
                                  ),
                                ],
                              ),
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                child: FloatingBottomBar(
                                  selectedIndex: selected,
                                  labels: labels,
                                  onSelected: (value) =>
                                      setState(() => selected = value),
                                  onAdd: () {},
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final add = tester.getRect(find.byIcon(Icons.add_rounded));
          if (platform == TargetPlatform.android) {
            final bar = tester.getRect(find.byType(FloatingBottomBar));
            final glass = find
                .descendant(
                  of: find.byType(FloatingBottomBar),
                  matching: find.byType(ClipRRect),
                )
                .first;
            expect(
              tester.getRect(glass).bottom,
              lessThanOrEqualTo(bar.bottom - insets.bottom),
              reason: '导航不能进入 Android 系统导航区',
            );
          }
          expect(add.right, lessThanOrEqualTo(size.width - insets.right));
          await tester.tap(
            find.descendant(
              of: find.byType(FloatingBottomBar),
              matching: find.text('股票'),
            ),
          );
          await tester.pumpAndSettle();
          expect(selected, 1);
          await tester.tap(find.byKey(const ValueKey('home-actions-menu')));
          await tester.pumpAndSettle();
          await tester.tap(find.text(L10n.t('homeMenuDisplayCurrency')));
          await tester.pumpAndSettle();
          final option = find.widgetWithText(PopupMenuItem<String>, 'USD');
          final menuGlass = find.ancestor(
            of: option,
            matching: find.byType(AppGlass),
          );
          final rect = tester.getRect(menuGlass);
          expect(rect.left, greaterThanOrEqualTo(insets.left));
          expect(rect.right, lessThanOrEqualTo(size.width - insets.right));
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.byType(PopupMenuItem<String>), findsNothing);
          await tester.tap(find.byKey(const ValueKey('open-form')));
          await tester.pumpAndSettle();
          for (final keyboard in [0.0, size.height < 500 ? 160.0 : 280.0]) {
            media.value = media.value.copyWith(
              viewInsets: EdgeInsets.only(bottom: keyboard),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: 'keyboard=$keyboard',
            );
            final button = find.widgetWithText(FilledButton, 'Save');
            await tester.ensureVisible(button);
            await tester.pumpAndSettle();
            final bounds = tester.getRect(button);
            expect(
              bounds.bottom,
              lessThanOrEqualTo(size.height - keyboard + .1),
            );
            expect(bounds.top, greaterThanOrEqualTo(0));
          }
          await tester.ensureVisible(find.byKey(const ValueKey('field-0')));
          await tester.enterText(
            find.byKey(const ValueKey('field-0')),
            '123.45',
          );
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(FilledButton, 'Save'));
          await tester.pumpAndSettle();
          expect(saved, 1);
          expect(find.byType(AppSheetForm), findsNothing);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
