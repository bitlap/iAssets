import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;

import 'dart:io';

import 'package:assets/config/asset_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/asset_category.dart';
import 'package:assets/services/asset_data_manager.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/widgets/asset/assets_page.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/sensitive_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storage;
  final custom = AssetCategory.custom(
    'Investment Product for education and retirement savings',
    AssetType.wealthProduct,
  );
  setUpAll(() async {
    storage = await initializeTestStorage();
    await IcloudStorage.saveAssets([
      WealthProduct(id: 'investment', shares: 1, nav: 15.5),
      WealthProduct(
        id: 'custom-investment',
        categoryId: custom.id,
        shares: 1,
        nav: 30,
      ),
    ]);
    await AssetDataManager.saveCategoryState(
      [...AssetCategory.builtIns, custom],
      ['wealthProduct', custom.id],
    );
  });
  tearDownAll(() => storage.deleteSync(recursive: true));

  for (final brightness in Brightness.values) {
    for (final sample in [
      (390.0, 1.0, 'en'),
      (320.0, 2.0, 'en'),
      (1024.0, 3.0, 'en'),
      (320.0, 3.0, 'de'),
      (390.0, 1.0, 'ar'),
    ]) {
      testWidgets('分类名称使用金额之外的空间并自然换行：$brightness/$sample', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(sample.$1, 2200);
        L10n.applyLanguage(sample.$3);
        AppColors.applyBrightness(brightness);
        PrivacyService.instance.hideAmounts.value = false;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          L10n.applyLanguage('zh');
          PrivacyService.instance.hideAmounts.value = false;
        });
        await tester.pumpWidget(
          MaterialApp(
            locale: L10n.currentLocale,
            supportedLocales: L10n.supportedLocales,
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: AppTheme.data(brightness),
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(sample.$2)),
              child: const Scaffold(
                body: AssetsPage(stockTotalValue: 0, currency: 'USD'),
              ),
            ),
          ),
        );
        final section = find.byKey(const ValueKey('section_wealthProduct'));
        for (var i = 0; i < 100; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
          if (section.evaluate().isNotEmpty) break;
        }
        final label = AssetConfig.wealthProduct;
        Finder nameIn(Finder parent, String name) => find.descendant(
          of: parent,
          matching: find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText() == '$name (1)',
          ),
        );
        int lines(RenderParagraph paragraph, String name) => paragraph
            .getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: name.length),
            )
            .map((box) => (box.top * 100).round())
            .toSet()
            .length;

        final name = nameIn(section, label);
        final paragraph = tester.renderObject<RenderParagraph>(name);
        final amount = find.descendant(
          of: section,
          matching: find.byType(SensitiveText),
        );
        final nameRect = tester.getRect(name);
        final amountRect = tester.getRect(amount);
        final sectionRect = tester.getRect(section);
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(nameRect.left, greaterThanOrEqualTo(sectionRect.left));
        expect(nameRect.right, lessThanOrEqualTo(sectionRect.right));
        expect(amountRect.left, greaterThanOrEqualTo(sectionRect.left));
        expect(amountRect.right, lessThanOrEqualTo(sectionRect.right));
        if (sample.$2 >= 2) {
          expect(
            amountRect.top - nameRect.bottom,
            closeTo(AppLayout.listItemGap, .01),
          );
          expect(amountRect.left, closeTo(nameRect.left, .01));
          expect(amountRect.right, closeTo(nameRect.right, .01));
        } else if (sample.$3 == 'ar') {
          expect(amountRect.right, lessThan(nameRect.left));
          expect(nameRect.left - amountRect.right, closeTo(12, .01));
        } else {
          expect(nameRect.right, lessThan(amountRect.left));
          expect(amountRect.left - nameRect.right, closeTo(12, .01));
        }
        if (sample.$3 == 'en' && sample.$1 >= 390 && sample.$2 < 2) {
          // Widget测试使用等宽Ahem字体；验证名称拿到剩余空间，不假定真机字宽。
          expect(nameRect.width, greaterThan(amountRect.width));
        }
        if (sample.$1 == 320 && sample.$2 >= 2) {
          expect(lines(paragraph, label), greaterThan(1));
          final longSection = find.byKey(ValueKey('section_${custom.id}'));
          await tester.scrollUntilVisible(
            longSection,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          final longName = nameIn(longSection, custom.customName!);
          final longParagraph = tester.renderObject<RenderParagraph>(longName);
          expect(lines(longParagraph, custom.customName!), greaterThan(2));
          expect(longParagraph.didExceedMaxLines, isFalse);
        }
        PrivacyService.instance.hideAmounts.value = true;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
