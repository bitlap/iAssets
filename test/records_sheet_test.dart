import 'package:assets/utils/currency_util.dart';

import 'dart:async';

import 'package:assets/services/privacy_service.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/widgets/stock/stock_logo.dart';
import 'package:assets/widgets/stock/holding_summary_row.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/widgets/records/records_op_tab.dart';

import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/records/records_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

Widget recordHost(Brightness brightness, Widget records) => MaterialApp(
  key: UniqueKey(),
  theme: AppTheme.data(brightness),
  locale: L10n.currentLocale,
  supportedLocales: L10n.supportedLocales,
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: Scaffold(
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () =>
            showAppBottomSheet<void>(context: context, builder: (_) => records),
        child: const Text('Open'),
      ),
    ),
  ),
);

Finder recordCards(StockRecordKind kind) => kind == StockRecordKind.operations
    ? find.byType(OperationRecordCard)
    : find.byType(Dismissible);

void main() {
  test('股票交易记录与资产变更记录使用不同名称', () {
    addTearDown(() => L10n.applyLanguage(L10n.langZh));
    for (final (lang, trades, activity) in [
      (L10n.langZh, '交易记录', '变更记录'),
      (L10n.langZhHant, '交易記錄', '變更紀錄'),
    ]) {
      L10n.applyLanguage(lang);
      expect(StockRecordKind.operations.title, trades);
      expect(StockConfig.recordsEmptyOp, contains(trades));
      expect(L10n.t('syncTrades'), contains(trades));
      expect(L10n.t('activityTitle'), activity);
    }
  });

  for (final width in [390.0, 1024.0]) {
    testWidgets('交易记录三列汇总含卖出成交价，净投入计入手续费，支持隐私模式 $width', (tester) async {
      L10n.applyLanguage('zh');
      tester.view.physicalSize = Size(width, 932);
      tester.view.devicePixelRatio = 1;
      final hidden = PrivacyService.instance.hideAmounts;
      final previous = hidden.value;
      addTearDown(() {
        tester.view.reset();
        hidden.value = previous;
      });
      hidden.value = false;
      await tester.pumpWidget(
        recordHost(
          Brightness.light,
          RecordsDialog(
            stock: stock(shares: 8),
            operationRecords: [
              trade(price: 10, fee: 2),
              trade(
                type: StockConfig.opSellType,
                price: 6.125,
                shares: 1,
                fee: 1,
              ),
              trade(type: StockConfig.opSellType, price: 15.875, shares: 1),
            ],
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final row = find.byType(HoldingSummaryRow);
      Finder inRow(String text) =>
          find.descendant(of: row, matching: find.text(text));
      final labels = ['净投入', '最低交易价', '最高交易价'];
      final amounts = [r'$81.00', r'$6.125', r'$15.875'];
      for (var i = 0; i < 3; i++) {
        expect(inRow(labels[i]), findsOneWidget);
        expect(inRow(amounts[i]), findsOneWidget);
        expect(
          tester.getTopLeft(inRow(amounts[i])).dy,
          closeTo(tester.getTopLeft(inRow(amounts.first)).dy, .01),
        );
        if (i > 0) {
          expect(
            tester.getCenter(inRow(labels[i])).dx,
            greaterThan(tester.getCenter(inRow(labels[i - 1])).dx),
          );
        }
      }
      expect(find.text('每股净投入'), findsNothing);
      hidden.value = true;
      await tester.pumpAndSettle();
      for (final value in amounts) {
        expect(inRow(value), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });
  }

  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));

  test('芬兰语、捷克语和瑞典语的派息标题表示逐笔记录', () {
    addTearDown(() => L10n.applyLanguage('zh'));
    const titles = {
      'fi': 'Osinkokirjaukset',
      'cs': 'Dividendové záznamy',
      'sv': 'Utdelningsposter',
    };
    for (final entry in titles.entries) {
      L10n.applyLanguage(entry.key);
      expect(StockRecordKind.dividends.title, entry.value, reason: entry.key);
    }
  });

  test('交易说明涵盖开仓、加仓和减仓，派息说明与分析页标题一致', () {
    L10n.applyLanguage('zh');
    for (final action in ['开仓', '加仓', '减仓', '平仓', '校正', '不能编辑或删除']) {
      expect(StockConfig.recordsDeleteHint, contains(action));
    }
    expect(StockConfig.recordsDivDeleteHint, contains('删除派息记录后无法恢复'));
    expect(StockConfig.recordsDivDeleteHint, contains('「分析」页将重新计算股息收益'));
  });

  for (final succeeds in [false, true]) {
    testWidgets('删除派息等待持久化完成，失败保留记录且不误报成功：$succeeds', (tester) async {
      L10n.applyLanguage('zh');
      final pending = Completer<void>();
      var calls = 0;
      await tester.pumpWidget(
        recordHost(
          Brightness.light,
          RecordsDialog(
            stock: stock(),
            kind: StockRecordKind.dividends,
            dividendRecords: [dividend()],
            onDeleteDividendRecord: (_, _) {
              calls++;
              return pending.future;
            },
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Dismissible), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(find.text(StockConfig.recordsDivDeleteImpact), findsOneWidget);
      expect(StockConfig.recordsDivDeleteImpact, contains('「分析」页'));
      await tester.tap(find.text(AppConfig.btnDelete));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.byType(Dismissible), findsOneWidget);
      expect(find.text(L10n.t('resultDeleteSuccess')), findsNothing);
      if (succeeds) {
        pending.complete();
      } else {
        pending.completeError(
          const FileSystemException('fixture', '', OSError('full', 28)),
        );
      }
      await tester.pumpAndSettle();
      expect(
        find.text(
          L10n.t(succeeds ? 'resultDeleteSuccess' : 'operationStorageFull'),
        ),
        findsOneWidget,
      );
      expect(
        find.byType(Dismissible),
        succeeds ? findsNothing : findsOneWidget,
      );
      if (!succeeds) {
        expect(find.text(L10n.t('resultDeleteSuccess')), findsNothing);
      }
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('独立记录列表在全部语言、小屏大字体下等高且可滚动：$brightness', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.display.size = tester.view.physicalSize;
      addTearDown(tester.view.display.resetSize);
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
        double? commonHeight;
        for (final kind in StockRecordKind.values) {
          L10n.applyLanguage(language);
          await tester.pumpWidget(
            recordHost(
              brightness,
              RecordsDialog(
                stock: stock(),
                kind: kind,
                operationRecords: [
                  trade(),
                  trade(price: 1234567.89, shares: 12345.6789, fee: 1234.56),
                ],
                dividendRecords: [
                  dividend(),
                  dividend(amount: 12345.6789, shares: 123456.789),
                ],
              ),
            ),
          );
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          expect(find.byType(TabBar), findsNothing);
          final cards = recordCards(kind);
          commonHeight ??= tester.getSize(cards.first).height;
          expect(
            tester.getSize(cards.first).height,
            closeTo(commonHeight, .01),
          );
          expect(find.byIcon(Icons.help_outline), findsNothing);
          final note = kind == StockRecordKind.operations
              ? StockConfig.recordsDeleteHint
              : StockConfig.recordsDivDeleteHint;
          expect(note, isNot(contains('{')), reason: language);
          if (kind == StockRecordKind.dividends) {
            expect(
              find.text(CurrencyUtil.formatMoney(9, 'USD')),
              findsOneWidget,
              reason: language,
            );
            expect(note, contains(L10n.t('analysisTitle')), reason: language);
          }
          final scrollable = find.byType(Scrollable).last;
          final scroll = tester.state<ScrollableState>(scrollable);
          // 大字号下，说明可能占满一屏。先滚到第二张卡片再单独检查说明末尾。
          scroll.position.jumpTo(commonHeight);
          await tester.pumpAndSettle();
          final last = cards.last;
          expect(
            tester.getSize(last).height,
            closeTo(commonHeight, .01),
            reason: '$language/$kind',
          );
          await tester.scrollUntilVisible(
            find.text(note),
            100,
            scrollable: scrollable,
          );
          await tester.pumpAndSettle();
          scroll.position.jumpTo(scroll.position.maxScrollExtent);
          await tester.pumpAndSettle();
          final bottom = tester.getRect(find.text(note)).bottom;
          final viewport = tester.getRect(find.byType(ListView));
          expect(
            bottom,
            closeTo(viewport.bottom - 16, .1),
            reason: '$language/$kind',
          );
          expect(bottom, greaterThan(viewport.top), reason: '$language/$kind');
          expect(tester.takeException(), isNull, reason: '$language/$kind');
          await tester.tap(find.byIcon(Icons.close));
          await tester.pumpAndSettle();
        }
      }
    });

    testWidgets('交易和派息的金额、摘要和时间使用同一行序：$brightness', (tester) async {
      L10n.applyLanguage('zh');
      AppColors.applyBrightness(brightness);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(520, 840);
      tester.view.display.size = tester.view.physicalSize;
      addTearDown(tester.view.display.resetSize);
      addTearDown(tester.view.reset);
      final tradeRow = trade(fee: 1.23);
      final payout = dividend();
      final hidden = PrivacyService.instance.hideAmounts;
      final previous = hidden.value;
      addTearDown(() => hidden.value = previous);
      hidden.value = false;
      TextStyle? amountStyle;
      for (final kind in StockRecordKind.values) {
        final isTrade = kind == StockRecordKind.operations;
        await tester.pumpWidget(
          recordHost(
            brightness,
            RecordsDialog(
              stock: stock(),
              kind: kind,
              operationRecords: [tradeRow],
              dividendRecords: [payout],
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final title = find.text(isTrade ? '买入 TEST' : '派息 TEST');
        final amount = find.text(isTrade ? r'$100.00' : r'$9.00');
        final detail = find.textContaining(' × ');
        final trailing = find.text(isTrade ? '+10股' : '2026/1/2');
        final time = find.text(
          AppDateTime.timestamp(
            isTrade ? tradeRow.operationTime : payout.operationTime,
          ),
        );
        final style = tester.widget<Text>(amount).style!;
        amountStyle ??= style;
        expect(style.fontSize, 13);
        expect(style.fontWeight, FontWeight.bold);
        expect(style.fontSize, amountStyle.fontSize);
        expect(
          tester.getCenter(amount).dy,
          closeTo(tester.getCenter(title).dy, .01),
        );
        expect(
          tester.getTopLeft(detail).dy,
          closeTo(tester.getTopLeft(trailing).dy, .01),
        );
        expect(
          tester.getTopRight(trailing).dx,
          closeTo(tester.getTopRight(amount).dx, .01),
        );
        expect(
          tester.getTopLeft(detail).dy,
          greaterThan(tester.getBottomLeft(amount).dy),
        );
        expect(
          tester.getTopLeft(time).dy,
          greaterThan(tester.getBottomLeft(trailing).dy),
        );
        if (isTrade) {
          final fee = find.textContaining(r'$1.23');
          expect(
            tester.getTopLeft(fee).dy,
            closeTo(tester.getTopLeft(time).dy, .01),
          );
          expect(
            tester.getTopRight(fee).dx,
            closeTo(tester.getTopRight(amount).dx, .01),
          );
        } else {
          expect(find.textContaining(L10n.t('sectionFee')), findsNothing);
        }
        hidden.value = true;
        await tester.pumpAndSettle();
        expect(amount, findsNothing);
        expect(detail, findsNothing);
        expect(trailing, isTrade ? findsNothing : findsOneWidget);
        expect(time, findsOneWidget);
        expect(find.textContaining(r'$1.23'), findsNothing);
        hidden.value = false;
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('记录卡片可见间距为4点，操作与股息等高：$brightness', (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.display.size = tester.view.physicalSize;
      addTearDown(tester.view.display.resetSize);
      tester.view.devicePixelRatio = 1;
      AppColors.applyBrightness(brightness);
      L10n.applyLanguage('zh');
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      for (final scale in [1.0, 2.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        double? commonHeight;
        for (final kind in StockRecordKind.values) {
          await tester.pumpWidget(
            recordHost(
              brightness,
              RecordsDialog(
                stock: stock(),
                kind: kind,
                operationRecords: [trade(), trade(shares: 2)],
                dividendRecords: [dividend(), dividend(shares: 2)],
              ),
            ),
          );
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          final cards = recordCards(kind);
          Rect visibleCard(int index) => tester.getRect(
            find.descendant(
              of: cards.at(index),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is DecoratedBox &&
                    widget.decoration is BoxDecoration &&
                    (widget.decoration as BoxDecoration).border ==
                        Border.all(color: AppColors.border, width: .5),
              ),
            ),
          );
          final first = visibleCard(0);
          final second = visibleCard(1);
          final list = tester.getRect(find.byType(ListView));
          if (kind == StockRecordKind.operations) {
            final summary = tester.getRect(find.byType(HoldingSummaryRow));
            expect(summary.top - list.top, closeTo(8, .01));
            expect(first.top - summary.bottom, closeTo(0, .01));
            final values = find.descendant(
              of: find.byType(HoldingSummaryRow),
              matching: find.text(r'$10.00'),
            );
            expect(
              first.top - tester.getRect(values.first).bottom,
              closeTo(8, .01),
            );
          } else {
            expect(find.byType(HoldingSummaryRow), findsNothing);
            expect(first.top - list.top, closeTo(8, .01));
          }
          final note = find.text(
            kind == StockRecordKind.operations
                ? StockConfig.recordsDeleteHint
                : StockConfig.recordsDivDeleteHint,
          );
          expect(tester.widget<Text>(note).style, TextStyles.caption);
          final noteRect = tester.getRect(note);
          expect(noteRect.top - second.bottom, closeTo(8, .01));
          expect(noteRect.left - list.left, closeTo(16, .01));
          expect(list.right - noteRect.right, closeTo(16, .01));
          expect(list.bottom - noteRect.bottom, closeTo(16, .01));
          expect(second.top - first.bottom, closeTo(4, .01));
          commonHeight ??= first.height;
          expect(first.height, closeTo(commonHeight, .01));
          expect(second.height, closeTo(commonHeight, .01));
          expect(tester.takeException(), isNull);
          await tester.tap(find.byIcon(Icons.close));
          await tester.pumpAndSettle();
        }
      }
    });

    testWidgets('独立空记录按内容展开，全部语言无多余空白：$brightness', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.display.size = tester.view.physicalSize;
      addTearDown(tester.view.display.resetSize);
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
      L10n.applyLanguage('zh');
      await tester.pumpWidget(
        recordHost(
          brightness,
          RecordsDialog(stock: stock(), operationRecords: [trade()]),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final populatedHeight = tester.getSize(find.byType(BottomSheet)).height;
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      for (final kind in StockRecordKind.values) {
        await tester.pumpWidget(
          recordHost(brightness, RecordsDialog(stock: stock(), kind: kind)),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(
          tester.getSize(find.byType(BottomSheet)).height,
          lessThan(populatedHeight),
        );
        expect(
          find.byIcon(
            kind == StockRecordKind.operations
                ? Icons.receipt_long_outlined
                : Icons.payments_outlined,
          ),
          findsOneWidget,
        );
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
      }
      tester.view.physicalSize = const Size(320, 568);
      tester.view.display.size = tester.view.physicalSize;
      addTearDown(tester.view.display.resetSize);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      for (final language in L10n.languages.keys) {
        L10n.applyLanguage(language);
        for (final kind in StockRecordKind.values) {
          await tester.pumpWidget(
            recordHost(brightness, RecordsDialog(stock: stock(), kind: kind)),
          );
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          expect(
            find.text(
              kind == StockRecordKind.operations
                  ? StockConfig.recordsEmptyOp
                  : StockConfig.recordsEmptyDiv,
            ),
            findsOneWidget,
          );
          expect(find.byType(TabBar), findsNothing);
          expect(find.byIcon(Icons.help_outline), findsNothing);
          expect(
            find.text(
              kind == StockRecordKind.operations
                  ? StockConfig.recordsDeleteHint
                  : StockConfig.recordsDivDeleteImpact,
            ),
            findsNothing,
          );
          expect(tester.takeException(), isNull, reason: '$language/$kind');
          await tester.tap(find.byIcon(Icons.close));
          await tester.pumpAndSettle();
        }
      }
    });

    testWidgets('记录菜单与操作共用选项，选择后关闭菜单并进入独立列表：$brightness', (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.display.size = tester.view.physicalSize;
      addTearDown(tester.view.display.resetSize);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      AppColors.applyBrightness(brightness);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        L10n.applyLanguage('zh');
      });
      for (final language in L10n.languages.keys) {
        L10n.applyLanguage(language);
        for (final kind in StockRecordKind.values) {
          StockRecordKind? selected;
          await tester.pumpWidget(
            MaterialApp(
              key: UniqueKey(),
              theme: AppTheme.data(brightness),
              locale: L10n.currentLocale,
              supportedLocales: L10n.supportedLocales,
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => showAppBottomSheet<void>(
                      context: context,
                      builder: (_) => StockRecordsMenu(
                        stock: stock(),
                        onSelect: (value) {
                          selected = value;
                          showAppBottomSheet<void>(
                            context: context,
                            builder: (_) =>
                                RecordsDialog(stock: stock(), kind: value),
                          );
                        },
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
          expect(find.byType(AppSheetAction), findsNWidgets(2));
          expect(tester.getSize(find.byType(BottomSheet)).width, 320);
          final option = find.descendant(
            of: find.byType(AppSheetAction),
            matching: find.text(kind.title),
          );
          await tester.ensureVisible(option);
          await tester.tap(option);
          await tester.pumpAndSettle();
          expect(selected, kind);
          expect(find.byType(StockRecordsMenu), findsNothing);
          expect(find.byType(RecordsDialog), findsOneWidget);
          expect(find.byType(TabBar), findsNothing);
          expect(find.text(kind.title), findsOneWidget);
          expect(tester.takeException(), isNull, reason: '$language/$kind');
          await tester.tap(find.byIcon(Icons.close));
          await tester.pumpAndSettle();
        }
      }
    });
  }

  for (final action in [
    TradeAction.open,
    TradeAction.add,
    TradeAction.reduce,
    TradeAction.close,
  ]) {
    testWidgets('${action.name} 交易卡片不打开弹窗或左滑删除，手续费随金额隐藏', (tester) async {
      L10n.applyLanguage('zh');
      tester.view.physicalSize = const Size(390, 1100);
      tester.view.display.size = tester.view.physicalSize;
      addTearDown(tester.view.display.resetSize);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        L10n.applyLanguage('zh');
      });
      final original = trade(fee: 1.23).copyWith(
        action: action,
        type: action == TradeAction.close || action == TradeAction.reduce
            ? StockConfig.opSellType
            : StockConfig.opBuyType,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OperationRecordsTab(
              stock: stock(),
              operationRecords: [original],
            ),
          ),
        ),
      );
      final card = find.byType(OperationRecordCard);
      expect(find.byType(StockLogo), findsOneWidget);
      expect(find.byType(Dismissible), findsNothing);
      expect(
        find.descendant(of: card, matching: find.byType(InkWell)),
        findsNothing,
      );
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text(AppConfig.btnSave), findsNothing);
      await tester.drag(card, const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(card, findsOneWidget);
      expect(find.text(AppConfig.btnDelete), findsNothing);
      final hidden = PrivacyService.instance.hideAmounts;
      final previous = hidden.value;
      addTearDown(() => hidden.value = previous);
      expect(find.textContaining(r'$1.23'), findsOneWidget);
      hidden.value = true;
      await tester.pumpAndSettle();
      expect(find.textContaining('1.23'), findsNothing);
      expect(find.textContaining(r'$100.00'), findsNothing);
      expect(find.textContaining('10股'), findsNothing);
      expect(original.amount, 10);
      expect(original.shares, 10);
      expect(tester.takeException(), isNull);
    });
  }
}
