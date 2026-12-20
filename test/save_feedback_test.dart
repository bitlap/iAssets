import 'dart:async';
import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/stock/position_adjustment_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('保存完成才提示一次，失败可重试且关闭表单后提示仍可见：$brightness', (tester) async {
      L10n.applyLanguage('zh');
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      AppColors.applyBrightness(brightness);
      addTearDown(() => AppColors.applyBrightness(previous));
      final attempts = <Completer<void>>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showAppBottomSheet<void>(
                  context: context,
                  builder: (_) => PositionAdjustmentSheet(
                    stock: stock(custom: true, shares: 10),
                    initialCost: 2000,
                    onSave: (_, _, _) {
                      final pending = Completer<void>();
                      attempts.add(pending);
                      return pending.future;
                    },
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final field = find.descendant(
        of: find.byKey(const ValueKey('position-cost')),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, '2340');
      await tester.pumpAndSettle();
      final save = find.byKey(const ValueKey('position-save'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pump();
      expect(find.text(L10n.t('toastSaved')), findsNothing);
      attempts.single.completeError(
        const FileSystemException('disk full', '', OSError('disk full', 28)),
      );
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('toastSaved')), findsNothing);
      expect(find.byType(PositionAdjustmentSheet), findsOneWidget);
      expect(find.text(L10n.t('operationStorageFull')), findsWidgets);
      await tester.tap(save);
      await tester.pump();
      expect(attempts, hasLength(2));
      expect(find.text(L10n.t('toastSaved')), findsNothing);
      attempts.last.complete();
      await tester.pumpAndSettle();
      expect(find.byType(PositionAdjustmentSheet), findsNothing);
      expect(find.text(L10n.t('toastSaved')), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('toastSaved')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
