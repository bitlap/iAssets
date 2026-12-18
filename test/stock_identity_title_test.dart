import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/stock/stock_identity_title.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  tearDown(() => L10n.applyLanguage('zh'));
  testWidgets('长名称保留代码和货币，31种语言跟随阅读方向排列', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(400, 900);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    final item = stock().copyWith(companyName: '很长的股票名称 Long company name');
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      await t.pumpWidget(
        MaterialApp(
          locale: L10n.currentLocale,
          supportedLocales: L10n.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: SizedBox(
              width: 340,
              child: StockIdentityTitle(stock: item, currency: 'HKD'),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final name = find.text(item.companyName);
      final symbol = find.text(' · TEST · ');
      final currency = find.text('HKD');
      expect(symbol, findsOneWidget, reason: language);
      expect(currency, findsOneWidget, reason: language);
      expect(t.widget<Text>(name).overflow, TextOverflow.ellipsis);
      if (L10n.isRtl) {
        expect(t.getCenter(name).dx, greaterThan(t.getCenter(symbol).dx));
        expect(t.getCenter(symbol).dx, greaterThan(t.getCenter(currency).dx));
      } else {
        expect(t.getCenter(name).dx, lessThan(t.getCenter(symbol).dx));
        expect(t.getCenter(symbol).dx, lessThan(t.getCenter(currency).dx));
      }
      expect(t.takeException(), isNull, reason: language);
    }
  });
  testWidgets('极窄宽度和大字体自然换行，保留完整标识', (t) async {
    L10n.applyLanguage('zh');
    final item = stock();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: SizedBox(width: 110, child: StockIdentityTitle(stock: item)),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('TEST company'), findsOneWidget);
    expect(find.text('· TEST ·'), findsOneWidget);
    expect(find.text('USD'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
