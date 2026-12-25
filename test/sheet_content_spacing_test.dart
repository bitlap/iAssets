import 'dart:io';

import 'package:assets/config/asset_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/widgets/asset/asset_dialogs.dart';
import 'package:assets/widgets/asset/institution_picker.dart';
import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/common/app_number_field.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/change_preview.dart';
import 'package:assets/widgets/common/detail_panel.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/core_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  tearDown(() => L10n.applyLanguage(L10n.langZh));

  Future<void> open(WidgetTester tester, WidgetBuilder builder) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.display.size = tester.view.physicalSize;
    addTearDown(tester.view.display.resetSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showAppBottomSheet<void>(context: context, builder: builder),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'short form footer follows its final field without double padding',
    (tester) async {
      const last = ValueKey('last-content');
      await open(
        tester,
        (_) => AppSheetForm(
          title: 'Short form',
          fields: const [
            SizedBox(key: last, height: 40, child: Text('Final field')),
          ],
          confirmText: 'Apply',
          onConfirm: () {},
        ),
      );
      final height = tester.getSize(find.byType(BottomSheet)).height;
      final gap =
          tester.getRect(find.byType(FilledButton)).top -
          tester.getRect(find.byKey(last)).bottom;
      expect(
        gap,
        closeTo(AppFormSpacing.bodyBottom + AppFormSpacing.action + 1, .01),
      );
      tester.view.physicalSize = const Size(390, 1800);
      tester.view.display.size = tester.view.physicalSize;
      addTearDown(tester.view.display.resetSize);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(BottomSheet)).height,
        closeTo(height, .01),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'new and unchanged asset forms reserve no space for hidden preview',
    (tester) async {
      L10n.applyLanguage(L10n.langEn);
      final cash = CashAccount(
        id: 'spacing',
        name: 'Cash',
        currency: 'USD',
        balance: 100,
      );
      for (final editing in [false, true]) {
        await open(tester, (_) => const SizedBox.shrink());
        Navigator.of(tester.element(find.byType(BottomSheet))).pop();
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(Scaffold));
        showCashAssetDialog(
          context,
          cash: editing ? cash : null,
          defaultCurrency: 'USD',
          assetCount: 0,
        );
        await tester.pumpAndSettle();
        final field = find.byType(AppNumberField);
        final button = find.byType(FilledButton);
        expect(
          tester.getTopLeft(find.text(AssetConfig.fieldBalance)).dy -
              tester.getBottomLeft(find.byType(InstitutionField)).dy,
          closeTo(12, .01),
          reason: 'editing=$editing',
        );
        final originalHeight = tester.getSize(find.byType(BottomSheet)).height;
        final gap = tester.getRect(button).top - tester.getRect(field).bottom;
        expect(
          gap,
          closeTo(AppFormSpacing.bodyBottom + AppFormSpacing.action + 1, .01),
          reason: 'editing=$editing',
        );
        if (editing) {
          await tester.enterText(
            find.descendant(of: field, matching: find.byType(TextField)),
            '200',
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('asset-after-balance')),
            findsOneWidget,
          );
          final preview = tester.getRect(
            find.descendant(
              of: find.byType(ChangePreview),
              matching: find.byType(DetailPanel),
            ),
          );
          expect(
            preview.top - tester.getBottomLeft(field).dy,
            closeTo(12, .01),
          );
          expect(
            tester.getRect(button).top - preview.bottom,
            closeTo(AppFormSpacing.bodyBottom + AppFormSpacing.action + 1, .01),
          );
          await tester.enterText(
            find.descendant(of: field, matching: find.byType(TextField)),
            '100',
          );
          await tester.pumpAndSettle();
          expect(
            tester.getSize(find.byType(BottomSheet)).height,
            closeTo(originalHeight, .01),
          );
        }
        Navigator.of(context).pop();
        await tester.pumpAndSettle();
      }
    },
  );
}
