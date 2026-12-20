import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/utils/currency_util.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/stock/stock_card.dart';

void main() {
  final stock = StockModel(
    symbol: 'GOOG',
    companyName: '谷歌-C',
    currentPrice: 336.91,
    shares: 2,
    totalValue: 673.82,
    profitLossPercent: -3.32,
    profitLossAmount: -23.17,
    isPositive: false,
    secid: '105.GOOG',
  );
  String marketValue() =>
      CurrencyUtil.formatMoney(stock.totalValue, stock.currency, compact: true);
  final records = [
    for (final price in [348.0, 355.0, 342.0])
      OperationRecord(
        date: DateTime(2026, 10, 1),
        type: StockConfig.opBuyType,
        description: '',
        amount: price,
        shares: 1,
      ),
    OperationRecord(
      date: DateTime(2026, 10, 2),
      type: StockConfig.opSellType,
      description: '',
      amount: 348.01,
      shares: 1,
    ),
  ];
  for (final brightness in Brightness.values) {
    for (final language in [L10n.langZh, L10n.langEn, L10n.langZhHant]) {
      testWidgets(
        'grouped stock details fit a narrow $language / $brightness card',
        (tester) async {
          tester.view.physicalSize = const Size(320, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          L10n.applyLanguage(language);
          AppColors.applyBrightness(brightness);
          var expanded = true;
          var recordsTapped = false;
          var moreTapped = false;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.data(brightness),
              home: Scaffold(
                body: MediaQuery(
                  data: const MediaQueryData(
                    textScaler: TextScaler.linear(1.3),
                  ),
                  child: StatefulBuilder(
                    builder: (context, setState) => SingleChildScrollView(
                      child: StockCard(
                        stock: stock,
                        isExpanded: expanded,
                        operationRecords: records,
                        onExpandTap: () => setState(() => expanded = !expanded),
                        onRecordTap: () => recordsTapped = true,
                        onMoreTap: () => moreTapped = true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          expect(find.text(StockConfig.stockTotalValue), findsNothing);
          expect(find.text(marketValue()), findsOneWidget);
          expect(find.text('696.99'), findsOneWidget);
          expect(find.text(StockConfig.stockDetailTotalCost), findsOneWidget);
          expect(tester.widget<Text>(find.text('696.99')).style!.fontSize, 16);
          expect(tester.widget<Text>(find.text('348.495')).style!.fontSize, 16);

          expect(find.text('348.495'), findsOneWidget);
          expect(find.text('342.00'), findsOneWidget);
          expect(find.text('355.00'), findsOneWidget);
          expect(
            find.text('${StockConfig.opBuy} 3 ${AppConfig.suffixCount}'),
            findsOneWidget,
          );
          expect(
            find.text('${StockConfig.opSell} 1 ${AppConfig.suffixCount}'),
            findsOneWidget,
          );
          final cost = tester.getRect(find.text('696.99'));
          final average = tester.getRect(find.text('348.495'));
          final low = tester.getRect(find.text('342.00'));
          final high = tester.getRect(find.text('355.00'));
          expect(cost.top, closeTo(average.top, 6));
          expect(low.top, closeTo(high.top, .01));
          expect(low.top, greaterThan(cost.bottom));
          expect(cost.left, closeTo(low.left, .01));
          expect(average.left, closeTo(high.left, .01));
          expect(
            tester.getRect(find.text(StockConfig.stockDetailTotalCost)).left,
            closeTo(
              tester.getRect(find.text(StockConfig.stockDetailMinPrice)).left,
              .01,
            ),
          );
          expect(
            tester.getRect(find.text(StockConfig.stockDetailAvgPrice)).left,
            closeTo(
              tester.getRect(find.text(StockConfig.stockDetailMaxPrice)).left,
              .01,
            ),
          );
          expect(
            tester
                .getRect(find.text(StockConfig.stockDetailTradingActivity))
                .top,
            greaterThan(low.bottom),
          );
          expect(
            tester.widget<Text>(find.text('696.99')).style!.color,
            AppColors.textPrimary,
          );
          final background = find
              .ancestor(
                of: find.text('342.00'),
                matching: find.byType(Container),
              )
              .first;
          expect(
            (tester.widget<Container>(background).decoration as BoxDecoration)
                .color,
            AppColors.surfaceMuted,
          );
          final costPanel = find
              .ancestor(
                of: find.text('696.99'),
                matching: find.byType(Container),
              )
              .first;
          expect(
            (tester.widget<Container>(costPanel).decoration as BoxDecoration)
                .color,
            AppColors.surfaceMuted,
          );
          expect(
            tester.getRect(costPanel).left,
            closeTo(tester.getRect(background).left, .01),
          );
          expect(
            tester.getRect(costPanel).right,
            closeTo(tester.getRect(background).right, .01),
          );
          expect(
            tester
                .getRect(
                  find.text('${StockConfig.opSell} 1 ${AppConfig.suffixCount}'),
                )
                .right,
            closeTo(tester.getRect(background).right, .01),
          );
          expect(
            tester
                .getRect(find.text(StockConfig.stockDetailTradingActivity))
                .left,
            closeTo(tester.getRect(background).left, .01),
          );
          final labelLuminance = AppColors.textSecondary.computeLuminance();
          final backgroundLuminance = AppColors.surfaceMuted.computeLuminance();
          final contrast = labelLuminance > backgroundLuminance
              ? (labelLuminance + .05) / (backgroundLuminance + .05)
              : (backgroundLuminance + .05) / (labelLuminance + .05);
          expect(contrast, greaterThanOrEqualTo(4.5));
          await tester.tap(find.text(StockConfig.stockRecord));
          await tester.tap(find.text(StockConfig.stockMore));
          expect(recordsTapped, isTrue);
          expect(moreTapped, isTrue);
          await tester.tap(find.text('GOOG'));
          await tester.pumpAndSettle();
          expect(
            find.text(StockConfig.stockDetailTradingActivity),
            findsNothing,
          );
          await tester.tap(find.text('GOOG'));
          await tester.pumpAndSettle();
          expect(find.text('696.99'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('股票卡片仅显示市值金额，朗读保留含义并遵守金额隐藏设置', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final hidden = PrivacyService.instance.hideAmounts;
    final initial = hidden.value;
    addTearDown(() => hidden.value = initial);
    L10n.applyLanguage(L10n.langZh);
    final label = RegExp(RegExp.escape(StockConfig.stockTotalValue));
    final value = RegExp(RegExp.escape(marketValue()));
    for (final width in [320.0, 393.0, 1024.0]) {
      tester.view.physicalSize = Size(width, 768);
      hidden.value = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StockCard(
              stock: stock,
              isExpanded: false,
              onExpandTap: () {},
              onRecordTap: () {},
              onMoreTap: () {},
            ),
          ),
        ),
      );
      expect(find.text(StockConfig.stockTotalValue), findsNothing);
      expect(find.text(stock.currency), findsOneWidget);
      expect(find.bySemanticsLabel(label), findsOneWidget);
      expect(find.bySemanticsLabel(value), findsOneWidget);
      final amount = tester.getRect(find.text(marketValue()));
      final arrow = tester.getRect(find.byIcon(Icons.keyboard_arrow_down));
      expect(amount.right, closeTo(arrow.left, 1));
      hidden.value = true;
      await tester.pump();
      expect(find.text(marketValue()), findsNothing);
      expect(find.bySemanticsLabel(value), findsNothing);
      expect(find.bySemanticsLabel(label), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('collapsed card keeps trading actions behind a compact header', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    L10n.applyLanguage(L10n.langEn);
    var expanded = false;
    var recordsTapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: StockCard(
                stock: stock,
                isExpanded: expanded,
                onExpandTap: () => setState(() => expanded = !expanded),
                onRecordTap: () => recordsTapped = true,
                onMoreTap: () {},
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(StockCard)).height, lessThan(100));
    expect(find.text(StockConfig.stockTotalValue), findsNothing);
    expect(find.text(marketValue()), findsOneWidget);
    expect(find.text(StockConfig.stockRecord), findsNothing);
    await tester.tap(find.text('GOOG'));
    await tester.pumpAndSettle();
    expect(find.text(StockConfig.stockRecord), findsOneWidget);
    final recordsButton = find
        .ancestor(
          of: find.text(StockConfig.stockRecord),
          matching: find.byType(Container),
        )
        .first;
    expect(tester.getSize(recordsButton).height, greaterThanOrEqualTo(44));
    await tester.tap(find.text(StockConfig.stockRecord));
    expect(recordsTapped, isTrue);
    expect(tester.takeException(), isNull);
  });
}
