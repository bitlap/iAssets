import 'package:assets/services/exchange_rate_service.dart';
import 'package:assets/utils/currency_util.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/currency_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final compact in [false, true]) {
    testWidgets('${compact ? '表单' : '顶部'}货币菜单汇率在下方，支持主题和大字体', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final brightness in Brightness.values) {
        for (final scale in [1.0, 2.0]) {
          tester.view.physicalSize = const Size(320, 700);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          var selected = '';
          await tester.pumpWidget(
            MaterialApp(
              key: UniqueKey(),
              theme: AppTheme.data(brightness),
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: compact
                        ? CompactCurrencySelector(
                            currency: 'USD',
                            onChanged: (value) => selected = value,
                          )
                        : CurrencySelectorButton(
                            currency: 'USD',
                            onTap: (context) => CurrencySelector.show(
                              context: context,
                              selectedCurrency: 'USD',
                              onCurrencyChanged: (value) => selected = value,
                            ),
                          ),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('USD'));
          await tester.pumpAndSettle();
          expect(find.byType(BottomSheet), findsNothing);
          final option = find.byWidgetPredicate(
            (w) => w is PopupMenuItem<String> && w.value == 'USD',
          );
          final title = find.descendant(of: option, matching: find.text('USD'));
          final rateLabel =
              '${CurrencyUtil.getSymbol('USD')} ${CurrencyUtil.formatRate(ExchangeRateService().effectiveRates['USD'])}';
          final rate = find.descendant(
            of: option,
            matching: find.text(rateLabel),
          );
          expect(
            tester.getRect(rate).top,
            greaterThan(tester.getRect(title).bottom),
          );
          expect(tester.getRect(rate).left, tester.getRect(title).left);
          expect(
            tester.widget<Text>(rate).style!.fontSize!,
            lessThan(tester.widget<Text>(title).style!.fontSize!),
          );
          expect(find.byIcon(Icons.check), findsOneWidget);
          final check = find.descendant(
            of: option,
            matching: find.byIcon(Icons.check),
          );
          final menuRect = tester.getRect(option);
          final checkRect = tester.getRect(check);
          expect(checkRect.left, greaterThan(tester.getRect(title).right));
          expect(
            tester.getRect(title).left - menuRect.left,
            closeTo(menuRect.right - checkRect.right, 1),
          );
          await tester.scrollUntilVisible(
            find.text('EUR'),
            100,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.tap(find.text('EUR'));
          await tester.pumpAndSettle();
          expect(selected, 'EUR');
          expect(
            find.byWidgetPredicate((w) => w is PopupMenuItem),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        }
      }
    });
  }
}
