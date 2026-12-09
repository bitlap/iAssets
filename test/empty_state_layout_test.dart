import 'package:assets/widgets/common/empty_state_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('空状态图标和文字整体居中，窄屏大字体自然换行', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final width in [320.0, 390.0, 768.0]) {
      tester.view.physicalSize = Size(width, 1024);
      for (final scale in [1.0, 2.0, 3.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        for (final iconSize in [28.0, 64.0]) {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      EmptyStateWidget(
                        icon: Icons.show_chart,
                        iconSize: iconSize,
                        title: '暂无股票持仓',
                        subtitle: '点击右下角 + 添加股票开始投资',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          final row = find.descendant(
            of: find.byType(EmptyStateWidget),
            matching: find.byType(Row),
          );
          expect(tester.getRect(row).center.dx, closeTo(width / 2, .01));
          if (width >= 390 && scale == 1) {
            expect(tester.getSize(row).width, lessThan(width - 40));
          }
          final text = tester.getRect(find.text('点击右下角 + 添加股票开始投资'));
          expect(text.right, lessThanOrEqualTo(width - 20));
          expect(tester.takeException(), isNull);
        }
      }
    }
  });
}
