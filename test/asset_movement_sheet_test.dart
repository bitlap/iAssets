import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/asset_movement.dart';
import 'package:assets/widgets/asset/asset_movement_sheet.dart';
import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_glass.dart';
import 'package:assets/widgets/common/app_sliding_tab_track.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final embedded in [false, true]) {
    testWidgets('资产模式等宽滑动，保留金额和备注 (embedded=$embedded)', (tester) async {
      L10n.applyLanguage('zh');
      final messenger = tester.binding.defaultBinaryMessenger;
      final haptics = <Object?>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = embedded
          ? const Size(1032, 1376)
          : const Size(402, 874);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final source = CashAccount(
        id: 'cash',
        name: '备用金',
        currency: 'CNY',
        balance: 1000,
      );
      final target = CurrentAccount(
        id: 'bank',
        name: '日常账户',
        currency: 'CNY',
        balance: 20,
      );
      var closed = false;
      final saved = <AssetMovement>[];
      final appPages = PageController(initialPage: 1);
      addTearDown(appPages.dispose);
      Widget form(BuildContext context) => AssetMovementSheet(
        embedded: embedded,
        initialAsset: source,
        assets: [source, target],
        assetName: (asset) => asset.id,
        onSave: (movement) async => saved.add(movement),
        onClose: () => closed = true,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PageView(
              controller: appPages,
              children: [
                const Center(child: Text('上一顶级页')),
                Builder(
                  builder: (context) => embedded
                      ? Align(
                          alignment: Alignment.centerRight,
                          child: SizedBox(width: 515, child: form(context)),
                        )
                      : TextButton(
                          onPressed: () => showAppBottomSheet<void>(
                            context: context,
                            builder: form,
                          ),
                          child: const Text('打开'),
                        ),
                ),
                const Center(child: Text('下一顶级页')),
              ],
            ),
          ),
        ),
      );
      if (!embedded) await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      final increase = find.byKey(const ValueKey('movement-increase'));
      final decrease = find.byKey(const ValueKey('movement-decrease'));
      final transfer = find.byKey(const ValueKey('movement-transfer'));
      final indicator = find.byKey(const ValueKey('movement-mode-indicator'));
      final destination = find.byKey(const ValueKey('movement-destination'));
      final amount = find.descendant(
        of: find.byKey(const ValueKey('movement-amount')),
        matching: find.byType(TextField),
      );
      final note = find.byKey(const ValueKey('movement-note'));
      expect(tester.getSize(decrease), tester.getSize(increase));
      expect(tester.getSize(transfer), tester.getSize(increase));
      for (final (index, tab) in [(1, increase), (2, decrease)]) {
        final line = tester.getRect(
          find.byKey(ValueKey('movement-mode-separator-$index')),
        );
        final slot = tester.getRect(tab);
        expect(line.width, 1);
        expect(line.center.dx, closeTo(slot.right, .01));
        expect(line.center.dy, closeTo(slot.center.dy, .01));
      }
      final track = find.byType(AppSlidingTabTrack);
      final trackDecoration =
          tester
                  .widget<DecoratedBox>(
                    find
                        .descendant(
                          of: track,
                          matching: find.byType(DecoratedBox),
                        )
                        .first,
                  )
                  .decoration
              as BoxDecoration;
      expect(trackDecoration.border, isNull);
      expect(trackDecoration.borderRadius, AppSlidingTabTrack.trackRadius);
      void expectIndicatorAt(Finder tab) {
        final actual = tester.getRect(indicator);
        final expected = tester.getRect(tab);
        expect(actual.left, closeTo(expected.left, .01));
        expect(actual.right, closeTo(expected.right, .01));
        expect(actual.top, closeTo(expected.top + 3, .01));
        expect(actual.bottom, closeTo(expected.bottom - 3, .01));
      }

      expectIndicatorAt(transfer);

      await tester.tap(increase);
      await tester.pumpAndSettle();
      expect(haptics, ['HapticFeedbackType.selectionClick']);
      expect(destination, findsNothing);
      await tester.tap(amount);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.enterText(amount, '128.50');
      await tester.enterText(note, '月底调整');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      for (final next in [decrease, transfer]) {
        final before = tester.getCenter(indicator).dx;
        await tester.tap(next);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        final intermediate = tester.getCenter(indicator).dx;
        expect(intermediate, greaterThan(before));
        expect(intermediate, lessThan(tester.getCenter(next).dx));
        await tester.pumpAndSettle();
        expectIndicatorAt(next);
        expect(tester.widget<TextField>(amount).controller!.text, '128.50');
        expect(tester.widget<TextField>(note).controller!.text, '月底调整');
        expect(destination, next == transfer ? findsOneWidget : findsNothing);
        expect(tester.takeException(), isNull);
      }
      haptics.clear();
      final pages = find.byKey(const ValueKey('movement-pages'));
      final width = tester.getSize(pages).width;
      final slotWidth = tester.getSize(transfer).width;
      final transferBody = find.byKey(const ValueKey('movement-page-transfer'));
      final decreaseBody = find.byKey(const ValueKey('movement-page-decrease'));
      final start = tester.getCenter(transfer);
      final transferHeight = tester.getSize(pages).height;
      final drag = await tester.startGesture(tester.getCenter(transfer));
      await drag.moveBy(Offset(width * .6, 0));
      await tester.pump();
      expect(
        tester.getCenter(indicator).dx,
        closeTo(start.dx - slotWidth * .6, .1),
      );
      final left = tester.getTopLeft(pages).dx;
      expect(
        tester.getTopLeft(transferBody).dx,
        closeTo(left + width * .6, .1),
      );
      expect(
        tester.getTopLeft(decreaseBody).dx,
        closeTo(left - width * .4, .1),
      );
      final midwayHeight = tester.getSize(pages).height;
      expect(destination, findsOneWidget);
      expect(appPages.page, 1);
      await drag.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final settling = tester.getCenter(indicator).dx;
      expect(settling, lessThan(start.dx - slotWidth * .6));
      expect(settling, greaterThan(tester.getCenter(decrease).dx));
      expect(appPages.page, 1);
      await tester.pumpAndSettle();
      expectIndicatorAt(decrease);
      expect(destination, findsNothing);
      expect(
        midwayHeight,
        closeTo(transferHeight * .4 + tester.getSize(pages).height * .6, .1),
      );

      final cancelled = await tester.startGesture(tester.getCenter(decrease));
      await cancelled.moveBy(Offset(-width * .65, 0));
      await tester.pump();
      expect(
        tester.getCenter(indicator).dx,
        closeTo(tester.getCenter(decrease).dx + slotWidth * .65, .1),
      );
      await cancelled.cancel();
      await tester.pumpAndSettle();
      expectIndicatorAt(decrease);

      Future<void> swipe(
        Finder origin,
        double fraction,
        Finder selected,
      ) async {
        await tester.drag(origin, Offset(-width * fraction, 0));
        await tester.pumpAndSettle();
        expectIndicatorAt(selected);
        expect(appPages.page, 1);
        expect(tester.widget<TextField>(amount).controller!.text, '128.50');
        expect(tester.widget<TextField>(note).controller!.text, '月底调整');
      }

      await swipe(decrease, .25, decrease);
      await tester.fling(decrease, Offset(-width * .3, 0), 1400);
      await tester.pumpAndSettle();
      expectIndicatorAt(transfer);
      await swipe(transfer, .8, transfer);
      await swipe(
        find.byKey(const ValueKey('movement-preview')),
        -.7,
        decrease,
      );
      await swipe(find.text(L10n.t('movementTitle')), -.7, increase);
      await swipe(increase, -.8, increase);
      await swipe(increase, .7, decrease);
      await swipe(amount, .7, transfer);
      await swipe(note, -.7, decrease);
      await swipe(decrease, .7, transfer);
      expect(destination, findsOneWidget);
      final from = tester.getRect(
        find.byKey(const ValueKey('movement-source')),
      );
      final to = tester.getRect(destination);
      expect(to.top, greaterThan(from.bottom));
      expect(to.left, closeTo(from.left, .1));
      expect(to.width, closeTo(from.width, .1));
      expect(haptics, isEmpty);

      // 连点跨页时，即使点到保存也不能提交上一页的变动。
      final save = find.byKey(const ValueKey('movement-save'));
      await tester.tap(increase);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(save);
      expect(saved, isEmpty);
      await tester.tap(decrease);
      await tester.pumpAndSettle();
      expectIndicatorAt(decrease);
      expect(appPages.page, 1);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saved.single.kind, AssetMovementKind.decrease);
      expect(saved.single.amount, AssetMovement.parseAmount('128.50'));
      expect(saved.single.note, '月底调整');
      expect(saved.single.destination, isNull);
      closed = false;
      if (embedded) {
        final back = find.byType(BackButton);
        expect(tester.widget<BackButton>(back).color, AppColors.headerAction);
        expect(
          find.ancestor(of: back, matching: find.byType(AppGlass)),
          findsNothing,
        );
        await tester.tap(back);
        expect(closed, isTrue);
      } else {
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();
      }
      await tester.flingFrom(const Offset(90, 430), const Offset(260, 0), 1200);
      await tester.pumpAndSettle();
      expect(appPages.page, 0);
    });
  }
}
