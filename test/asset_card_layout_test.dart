import 'package:assets/widgets/common/app_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:assets/config/asset_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/asset/asset_card.dart';
import 'package:assets/widgets/asset/asset_style.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';

void main() {
  testWidgets('资产卡片标题、币种与操作按钮同行，内部各行间距为 4 点', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final brightness in Brightness.values) {
      AppColors.applyBrightness(brightness);
      for (final width in [320.0, 1024.0]) {
        for (final scale in [1.0, 2.0]) {
          tester.view.physicalSize = Size(width, 1200);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.data(brightness),
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Scaffold(
                  body: Align(
                    alignment: Alignment.topCenter,
                    child: AssetCardFrame(
                      name: '备用金',
                      colorSeed: '备用金',
                      currency: 'USD',
                      amount: '200.00',
                      detail: '账户余额',
                      createdAt: DateTime(2026, 12, 10),
                      onTap: () {},
                      trailing: const SizedBox.square(
                        dimension: 20,
                        child: Icon(Icons.more_horiz, size: 20),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          final title = tester.getRect(find.text('备用金'));
          final currency = tester.getRect(find.text('USD'));
          final amount = tester.getRect(find.text('200.00'));
          final detail = tester.getRect(find.text('账户余额'));
          expect(title.height, closeTo(currency.height, .01));
          expect(
            title.top - tester.getRect(find.byType(AssetCardFrame)).top - .5,
            closeTo(8, .01),
          );
          expect(amount.top - title.bottom, closeTo(4, .01));
          if (width == 320 || scale > 1.2) {
            expect(detail.top - amount.bottom, closeTo(4, .01));
          }
          expect(tester.takeException(), isNull);
        }
      }
    }
  });
  test('asset name color stays stable across sorting and language changes', () {
    AppColors.applyBrightness(Brightness.light);
    final color = AssetStyle.nameColor('日常备用金');
    for (final language in [L10n.langZh, L10n.langEn, L10n.langZhHant]) {
      L10n.applyLanguage(language);
      AssetStyle.nameColor('旅行基金');
      expect(AssetStyle.nameColor(' 日常备用金 '), color);
      expect(AssetStyle.nameColor('Salary'), AssetStyle.nameColor('salary'));
    }
    expect(color, const Color(0xFF2B7B71));
    AppColors.applyBrightness(Brightness.dark);
    expect(AssetStyle.nameColor('日常备用金'), const Color(0xFF84C8B9));
  });

  for (final brightness in Brightness.values) {
    for (final language in [L10n.langZh, L10n.langEn, L10n.langZhHant]) {
      testWidgets(
        'asset card fits long names and amounts in $language / $brightness',
        (tester) async {
          tester.view.physicalSize = const Size(320, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          L10n.applyLanguage(language);
          AppColors.applyBrightness(brightness);
          var edits = 0;
          final date = DateTime(2026, 10, 23, 15, 40);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.data(brightness),
              home: Scaffold(
                body: MediaQuery(
                  data: const MediaQueryData(
                    textScaler: TextScaler.linear(1.3),
                  ),
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: AssetCardFrame(
                        name: language == L10n.langEn
                            ? 'Long-term savings account for family travel and education'
                            : '招商银行家庭教育与旅行三年定期存款账户',
                        colorSeed: '家庭储蓄',
                        currency: 'CHF',
                        amount: 'CHF 123,456,789.00',
                        detail: AssetConfig.daysRemaining.replaceAll(
                          '{days}',
                          '186',
                        ),
                        createdAt: date,
                        updatedAt: date,
                        onTap: () => edits++,
                        leading: const SizedBox(
                          width: 28,
                          child: Icon(Icons.drag_indicator),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.text(
              AssetConfig.createdLabel.replaceAll(
                '{date}',
                formatRefreshTime(date),
              ),
            ),
            findsOneWidget,
          );
          expect(
            find.text(
              AssetConfig.updatedLabel.replaceAll(
                '{date}',
                formatRefreshTime(date),
              ),
            ),
            findsOneWidget,
          );
          final amount = tester.getRect(find.text('CHF 123,456,789.00'));
          final card = tester.getRect(find.byType(AssetCardFrame));
          expect(amount.left, greaterThanOrEqualTo(card.left));
          expect(amount.right, lessThanOrEqualTo(card.right));
          await tester.tap(find.text('CHF 123,456,789.00'));
          expect(edits, 1);
        },
      );
    }
  }

  testWidgets('asset key detail occupies space beside the amount', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    L10n.applyLanguage(L10n.langZh);
    AppColors.applyBrightness(Brightness.light);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: AssetCardFrame(
              name: '三年定期存款',
              colorSeed: '三年定期存款',
              currency: 'USD',
              amount: '\$33,240.00',
              detail: '年利率 3.60%\n还剩 727 天',
              onTap: () {},
              leading: const SizedBox(width: 28),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final amount = tester.getRect(find.text('\$33,240.00'));
    final detail = tester.getRect(find.text('年利率 3.60%\n还剩 727 天'));
    expect(detail.left, greaterThan(amount.left));
    expect(detail.top, lessThan(amount.bottom));
  });
}
