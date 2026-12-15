import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/detail_panel.dart';
import 'package:assets/widgets/common/dialog_utils.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('详情与登记表单共用居中标题、卡片边距与固定操作区 $brightness', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final original = AppColors.isDark ? Brightness.dark : Brightness.light;
      AppColors.applyBrightness(brightness);
      addTearDown(() => AppColors.applyBrightness(original));

      for (final width in [390.0, 1180.0]) {
        tester.view.physicalSize = Size(width, 820);
        Rect? previous;
        for (final isForm in [false, true]) {
          final panel = DetailPanel(
            children: [
              const DetailRow('本金', '123.00', sensitive: true),
              const DetailRow('存入日期', '2026/12/15'),
            ],
          );
          final sheet = isForm
              ? AppSheetForm(
                  title: '详情',
                  fields: [panel],
                  onConfirm: () {},
                  confirmText: '确定',
                )
              : AppActionSheet(
                  title: '详情',
                  detail: true,
                  leading: IconButton(
                    onPressed: () {},
                    icon: const Icon(Icons.help_outline),
                  ),
                  footer: confirmButton(onTap: () {}, text: '确定'),
                  child: panel,
                );
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.data(brightness),
              home: Scaffold(
                body: Align(alignment: Alignment.bottomCenter, child: sheet),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final bounds = tester.getRect(find.byType(AppFormSheet));
          final card = tester.getRect(find.byType(DetailPanel));
          final rows = find.byType(DetailRow);
          final first = tester.getRect(rows.first),
              last = tester.getRect(rows.last);
          final button = tester.getRect(find.byType(FilledButton));
          expect(bounds.width, width);
          expect(
            tester.getCenter(find.text('详情')).dx,
            closeTo(bounds.center.dx, .01),
          );
          expect(card.left, 20);
          expect(width - card.right, 20);
          expect(first.top - card.top, closeTo(card.bottom - last.bottom, .01));
          expect(first.top - card.top, closeTo(12, 1));
          expect(last.top - first.bottom, closeTo(8, .01));
          expect(
            tester.getRect(find.text('本金')).left,
            tester.getRect(find.text('存入日期')).left,
          );
          expect(
            tester.getRect(find.text('123.00')).right,
            tester.getRect(find.text('2026/12/15')).right,
          );
          expect(button.left, card.left);
          expect(button.right, card.right);
          expect(bounds.bottom - button.bottom, 20);
          if (previous != null) expect(card, previous);
          previous = card;
        }
      }
    });
  }

  testWidgets('大字体、键盘和从右向左的布局中，长文本换行且操作始终可见', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Directionality(
              textDirection: TextDirection.rtl,
              child: MediaQuery(
                data: MediaQuery.of(
                  ctx,
                ).copyWith(textScaler: const TextScaler.linear(1.8)),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: AppActionSheet(
                    title: 'تذكير',
                    subtitle: 'تاريخ الاستحقاق',
                    detail: true,
                    footer: confirmButton(onTap: () {}, text: 'حفظ'),
                    child: DetailPanel(
                      children: [
                        for (var i = 0; i < 12; i++)
                          DetailRow('تاريخ الاستحقاق $i', '2026/12/15'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final footer = find.byType(FilledButton);
    final initial = tester.getRect(footer);
    expect(initial.bottom, lessThanOrEqualTo(420));
    expect(
      tester.getTopLeft(find.text('2026/12/15').first).dy,
      greaterThan(tester.getBottomLeft(find.text('تاريخ الاستحقاق 0')).dy),
    );
    await tester.ensureVisible(find.byType(DetailRow).last);
    await tester.pumpAndSettle();
    expect(tester.getRect(footer), initial);
    expect(tester.takeException(), isNull);
  });
}
