import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/settings_expansion_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('设置汇率紧随货币，勾保留末尾位置且大字可换行：$brightness', (tester) async {
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      AppColors.applyBrightness(brightness);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        AppColors.applyBrightness(previous);
      });
      for (final size in [const Size(320, 568), const Size(1024, 768)]) {
        tester.view.physicalSize = size;
        for (final direction in TextDirection.values) {
          for (final scale in [1.0, 2.0, 3.0]) {
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.data(brightness),
                home: Scaffold(
                  body: MediaQuery(
                    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                    child: Directionality(
                      textDirection: direction,
                      child: SettingsSelectableItem(
                        label: 'USD',
                        detailText: r'$ 1.0000',
                        isSelected: true,
                        isLast: false,
                        onTap: () {},
                      ),
                    ),
                  ),
                ),
              ),
            );
            final label = tester.getRect(find.text('USD'));
            final detail = tester.getRect(find.text(r'$ 1.0000'));
            final check = tester.getRect(find.byIcon(Icons.check));
            if ((detail.center.dy - label.center.dy).abs() < 1) {
              expect(
                direction == TextDirection.ltr
                    ? detail.left - label.right
                    : label.left - detail.right,
                closeTo(8, .01),
              );
            } else {
              expect(detail.top, greaterThanOrEqualTo(label.bottom + 4));
            }
            expect(
              direction == TextDirection.ltr
                  ? size.width - check.right
                  : check.left,
              closeTo(16, .01),
            );
            expect(tester.takeException(), isNull);
          }
        }
      }
    });
  }
}
