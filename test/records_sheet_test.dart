import 'package:assets/widgets/stock/stock_entry_header.dart';
import 'package:assets/widgets/stock/stock_logo.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/widgets/records/records_op_tab.dart';
import 'package:assets/widgets/records/records_div_tab.dart';
import 'package:assets/widgets/common/sensitive_text.dart';
import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/records/records_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));

  for (final brightness in Brightness.values) {
    testWidgets('股票记录在全部语言的小屏大字体下可切换标签：$brightness', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      AppColors.applyBrightness(brightness);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        L10n.applyLanguage('zh');
        AppColors.applyBrightness(previous);
      });
      for (final language in L10n.languages.keys) {
        L10n.applyLanguage(language);
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(language),
            theme: AppTheme.data(brightness),
            locale: L10n.currentLocale,
            supportedLocales: L10n.supportedLocales,
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showAppBottomSheet<void>(
                    context: context,
                    builder: (_) => RecordsDialog(
                      stock: stock(),
                      operationRecords: [
                        trade(),
                        trade(price: 1234567.89, shares: 12345.6789),
                      ],
                      dividendRecords: [
                        dividend(),
                        dividend(amount: 12345.6789, shares: 123456.789),
                      ],
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: language);
        final operationCards = find.descendant(
          of: find.byType(OperationRecordsTab),
          matching: find.byType(Dismissible),
        );
        final operationHeight = tester.getSize(operationCards.first).height;
        final operationScroll = tester.state<ScrollableState>(
          find
              .descendant(
                of: find.byType(OperationRecordsTab),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        operationScroll.position.jumpTo(
          operationScroll.position.maxScrollExtent,
        );
        await tester.pumpAndSettle();
        expect(
          operationCards.last.evaluate().single.widget.key.toString(),
          contains('op_1_'),
        );
        expect(
          tester.getSize(operationCards.last).height,
          closeTo(operationHeight, .01),
          reason: language,
        );
        await tester.tap(find.text(StockConfig.recordsDivTab));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: language);
        final dividendCards = find.descendant(
          of: find.byType(DividendRecordsTab),
          matching: find.byType(Dismissible),
        );
        expect(
          tester.getSize(dividendCards.first).height,
          closeTo(operationHeight, .01),
          reason: language,
        );
        final dividendScroll = tester.state<ScrollableState>(
          find
              .descendant(
                of: find.byType(DividendRecordsTab),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        dividendScroll.position.jumpTo(dividendScroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(
          dividendCards.last.evaluate().single.widget.key.toString(),
          contains('div_1_'),
        );
        expect(
          tester.getSize(dividendCards.last).height,
          closeTo(operationHeight, .01),
          reason: language,
        );
        final rtl =
            Directionality.of(tester.element(find.byType(RecordsDialog))) ==
            TextDirection.rtl;
        // 从列表边缘的留白起滑，卡片上的横向手势继续保留给删除。
        final body = tester.getRect(find.byType(DividendRecordsTab));
        await tester.timedDragFrom(
          Offset(rtl ? body.right - 2 : body.left + 2, body.center.dy),
          Offset(rtl ? -160 : 160, 0),
          const Duration(seconds: 1),
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<TabBar>(find.byType(TabBar)).controller!.index,
          0,
          reason: language,
        );
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
        expect(find.byType(RecordsDialog), findsNothing);
      }
    });
  }
  for (final brightness in Brightness.values) {
    testWidgets('空股息弹窗低于单条交易记录，两个空标签保持紧凑：$brightness', (tester) async {
      L10n.applyLanguage('zh');
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      AppColors.applyBrightness(brightness);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        L10n.applyLanguage('zh');
        AppColors.applyBrightness(previous);
      });
      Future<void> open(List<OperationRecord> operations) async {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(L10n.currentLang),
            theme: AppTheme.data(brightness),
            locale: L10n.currentLocale,
            supportedLocales: L10n.supportedLocales,
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showAppBottomSheet<void>(
                    context: context,
                    builder: (_) => RecordsDialog(
                      stock: stock(),
                      operationRecords: operations,
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
      }

      await open([trade()]);
      final withRecord = tester.getSize(find.byType(BottomSheet)).height;
      await tester.tap(find.text(StockConfig.recordsDivTab));
      await tester.pumpAndSettle();
      final emptyDividend = tester.getSize(find.byType(BottomSheet)).height;
      expect(emptyDividend, lessThan(withRecord));
      expect(
        tester.getSize(find.byType(DividendRecordsTab)).height,
        lessThan(100),
      );
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      await open([]);
      final emptyOperation = tester.getSize(find.byType(BottomSheet)).height;
      expect(
        tester.getSize(find.byType(OperationRecordsTab)).height,
        lessThan(100),
      );
      expect(emptyOperation, lessThan(withRecord));
      await tester.tap(find.text(StockConfig.recordsDivTab));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(BottomSheet)).height,
        closeTo(emptyDividend, .01),
      );
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      for (final language in L10n.languages.keys) {
        L10n.applyLanguage(language);
        await open([]);
        expect(find.text(StockConfig.recordsEmptyOpHint), findsOneWidget);
        expect(tester.takeException(), isNull, reason: language);
        await tester.tap(find.text(StockConfig.recordsDivTab));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(StockConfig.recordsEmptyDivHint));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: language);
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final action in [TradeAction.open, TradeAction.close]) {
    testWidgets('编辑 ${action.name} 实时显示前后对照，按内容展开并保留原记录字段', (tester) async {
      L10n.applyLanguage('zh');
      tester.view.physicalSize = const Size(390, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        L10n.applyLanguage('zh');
      });
      final original = trade(fee: 1.23).copyWith(
        action: action,
        type: action == TradeAction.close
            ? StockConfig.opSellType
            : StockConfig.opBuyType,
      );
      OperationRecord? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OperationRecordsTab(
              stock: stock(),
              operationRecords: [original],
              onEditRecord: (_, _, value) => saved = value,
            ),
          ),
        ),
      );
      await tester.tap(find.byType(InkWell).first);
      await tester.pumpAndSettle();
      expect(find.byType(StockEntryHeader), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(StockEntryHeader),
          matching: find.byType(StockLogo),
        ),
        findsOneWidget,
      );
      expect(find.text(L10n.t('entryCurrentShares')), findsOneWidget);
      final height = tester.getSize(find.byType(BottomSheet)).height;
      expect(height, lessThan(800));
      tester.view.physicalSize = const Size(390, 1500);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(BottomSheet)).height,
        closeTo(height, .01),
      );
      String preview(String key) =>
          tester.widget<SensitiveText>(find.byKey(ValueKey(key))).value;
      expect(find.byKey(const ValueKey('record-before-gross')), findsNothing);
      await tester.enterText(find.byType(TextField).first, '12.5');
      await tester.enterText(find.byType(TextField).last, '12');
      await tester.pumpAndSettle();
      expect(preview('record-after-gross'), r'$150.0000');
      expect(preview('record-before-gross'), r'$100.0000');
      await tester.enterText(find.byType(TextField).last, '');
      await tester.pumpAndSettle();
      expect(preview('record-after-gross'), '—');
      await tester.tap(find.text(AppConfig.btnSave));
      await tester.pumpAndSettle();
      expect(saved, isNull);
      await tester.enterText(find.byType(TextField).last, '12');
      await tester.tap(find.text(AppConfig.btnSave));
      await tester.pumpAndSettle();
      expect(saved!.amount, 12.5);
      expect(saved!.shares, 12);
      expect(saved!.fee, original.fee);
      expect(saved!.date, original.date);
      expect(saved!.type, original.type);
      expect(saved!.action, original.action);
      expect(original.amount, 10);
      expect(original.shares, 10);
      expect(tester.takeException(), isNull);
    });
  }
}
