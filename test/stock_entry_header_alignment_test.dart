import 'dart:io';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/stock/stock_entry_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/core_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  for (final brightness in Brightness.values) {
    testWidgets('股票信息持仓贴齐尾侧边缘，长名称、大数量及大字体不溢出：$brightness', (tester) async {
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      AppColors.applyBrightness(brightness);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        L10n.applyLanguage('zh');
        AppColors.applyBrightness(previous);
      });
      for (final language in L10n.languages.keys) {
        for (final size in [320.0, 1024.0]) {
          L10n.applyLanguage(language);
          tester.view.physicalSize = Size(size, 900);
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('$language-$size'),
              theme: AppTheme.data(brightness),
              locale: L10n.currentLocale,
              supportedLocales: L10n.supportedLocales,
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: StockEntryHeader(
                      stock: stock(shares: 123456789.1234).copyWith(
                        companyName:
                            '${L10n.t('appName')} International investment company',
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final header = tester.getRect(find.byType(StockEntryHeader));
          final position = tester.getRect(
            find.byKey(const ValueKey('entry-current-position')),
          );
          final rtl =
              Directionality.of(
                tester.element(find.byType(StockEntryHeader)),
              ) ==
              TextDirection.rtl;
          expect(
            rtl ? position.left : position.right,
            closeTo(rtl ? header.left : header.right, .01),
            reason: '$language/$size',
          );
          expect(tester.takeException(), isNull, reason: '$language/$size');
        }
      }
    });
  }
}
