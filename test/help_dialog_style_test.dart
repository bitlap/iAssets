import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/dialog_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets('help dialog uses the primary action in $brightness', (
      tester,
    ) async {
      final previousBrightness = AppColors.isDark
          ? Brightness.dark
          : Brightness.light;
      AppColors.applyBrightness(brightness);
      addTearDown(() => AppColors.applyBrightness(previousBrightness));

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => InfoDialog.show(
                  context,
                  title: const Text('Help'),
                  content: const Text('Details'),
                  closeText: 'OK',
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final action = tester.widget<FilledButton>(
        find.ancestor(of: find.text('OK'), matching: find.byType(FilledButton)),
      );
      expect(
        action.style!.backgroundColor!.resolve({}),
        AppColors.primaryButton,
      );
      expect(action.style!.foregroundColor!.resolve({}), AppColors.onAccent);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Help'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
