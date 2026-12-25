import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/utils/currency_util.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_tap_surface.dart';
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
  for (final width in [390.0, 500.0]) {
    testWidgets('展开持仓后五项等宽，独立响应点击，宽度 $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 850);
      addTearDown(tester.view.reset);
      L10n.applyLanguage('zh');
      final tapped = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StockCard(
              stock: stock,
              isExpanded: true,
              onExpandTap: () => tapped.add('折叠'),
              onAdd: () => tapped.add('加仓'),
              onReduce: () => tapped.add('减仓'),
              onDividend: () => tapped.add('派息'),
              onRecordTap: (_) => tapped.add('记录'),
              onMoreTap: (_) => tapped.add('更多'),
            ),
          ),
        ),
      );
      final buttons = find.descendant(
        of: find.byType(StockDetails),
        matching: find.byType(AppTapSurface),
      );
      const labels = ['加仓', '减仓', '派息', '记录', '更多'];
      expect(buttons, findsNWidgets(labels.length));
      final first = tester.getRect(buttons.first);
      expect(first.height, greaterThanOrEqualTo(44));
      for (final (i, label) in labels.indexed) {
        final rect = tester.getRect(buttons.at(i));
        expect(rect.width, closeTo(first.width, .01));
        expect(rect.top, first.top);
        expect(rect.bottom, first.bottom);
        expect(
          find.descendant(of: buttons.at(i), matching: find.text(label)),
          findsOneWidget,
        );
        await tester.tapAt(rect.center);
        await tester.pumpAndSettle();
      }
      expect(tapped, labels);
      expect(tester.takeException(), isNull);
    });
  }

  for (final brightness in Brightness.values) {
    for (final language in [L10n.langZh, L10n.langEn, L10n.langZhHant]) {
      testWidgets('stock actions fit a narrow $language / $brightness card', (
        tester,
      ) async {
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
                data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
                child: StatefulBuilder(
                  builder: (context, setState) => SingleChildScrollView(
                    child: StockCard(
                      stock: stock,
                      isExpanded: expanded,
                      onExpandTap: () => setState(() => expanded = !expanded),
                      onRecordTap: (_) => recordsTapped = true,
                      onAdd: () {},
                      onReduce: () {},
                      onDividend: () {},
                      onMoreTap: (_) => moreTapped = true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(find.text(StockConfig.stockTotalValue), findsNothing);
        expect(find.text(marketValue()), findsOneWidget);
        expect(find.text(StockConfig.stockDetailTotalCost), findsNothing);
        expect(find.text(StockConfig.stockDetailMinPrice), findsNothing);
        expect(find.text(StockConfig.stockDetailMaxPrice), findsNothing);
        expect(find.byType(StockDetails), findsOneWidget);
        expect(find.text('交易统计'), findsNothing);
        expect(find.text('买入 3 笔'), findsNothing);
        expect(find.text('卖出 1 笔'), findsNothing);
        await tester.tap(find.text(StockConfig.stockRecord));
        await tester.tap(find.text(StockConfig.stockMore));
        expect(recordsTapped, isTrue);
        expect(moreTapped, isTrue);
        await tester.tap(find.text('GOOG'));
        await tester.pumpAndSettle();
        expect(find.byType(StockDetails), findsNothing);
        await tester.tap(find.text('GOOG'));
        await tester.pumpAndSettle();
        expect(find.byType(StockDetails), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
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
              onRecordTap: (_) {},
              onAdd: () {},
              onReduce: () {},
              onDividend: () {},
              onMoreTap: (_) {},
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
                onRecordTap: (_) => recordsTapped = true,
                onAdd: () {},
                onReduce: () {},
                onDividend: () {},
                onMoreTap: (_) {},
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
