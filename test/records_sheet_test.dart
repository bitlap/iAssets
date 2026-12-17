import 'dart:async';
import 'package:assets/widgets/common/sensitive_text.dart';
import 'package:assets/widgets/stock/stock_entry_header.dart';
import 'package:assets/widgets/stock/stock_logo.dart';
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
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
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

void main() {
  test('股票交易记录与资产操作记录使用不同名称', () {
    addTearDown(() => L10n.applyLanguage(L10n.langZh));
    for (final (lang, trades, activity) in [
      (L10n.langZh, '交易记录', '操作记录'),
      (L10n.langZhHant, '交易記錄', '操作紀錄'),
    ]) {
      L10n.applyLanguage(lang);
      expect(StockRecordKind.operations.title, trades);
      expect(StockConfig.recordsEmptyOp, contains(trades));
      expect(L10n.t('syncTrades'), contains(trades));
      expect(L10n.t('activityTitle'), activity);
    }
  });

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
    expect(StockConfig.recordsDivDeleteHint, contains('「分析」页将重新计算股息收入'));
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
                  trade(price: 1234567.89, shares: 12345.6789),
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
          final cards = find.byType(Dismissible);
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
            expect(find.text(r'$9.0000'), findsOneWidget, reason: language);
            expect(note, contains(L10n.t('analysisTitle')), reason: language);
          }
          final scrollable = find.byType(Scrollable).last;
          final scroll = tester.state<ScrollableState>(scrollable);
          // 大字号下，说明可能占满一屏。先滚到第二张卡片再单独检查说明末尾。
          scroll.position.jumpTo(commonHeight);
          await tester.pumpAndSettle();
          final last = find.byWidgetPredicate(
            (w) =>
                w is Dismissible &&
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.contains('_1_'),
          );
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

    testWidgets('记录卡片可见间距为4点，操作与股息等高：$brightness', (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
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
          final cards = find.byType(Dismissible);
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
          expect(first.top - list.top, closeTo(8, .01));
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
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
      }
      tester.view.physicalSize = const Size(320, 568);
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
                  ? StockConfig.recordsEmptyOpHint
                  : StockConfig.recordsEmptyDivHint,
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
            findsOneWidget,
          );
          expect(tester.takeException(), isNull, reason: '$language/$kind');
          await tester.tap(find.byIcon(Icons.close));
          await tester.pumpAndSettle();
        }
      }
    });

    testWidgets('记录菜单与操作共用选项，选择后关闭菜单并进入独立列表：$brightness', (tester) async {
      tester.view.physicalSize = const Size(320, 700);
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
    testWidgets('${action.name} 仅可查看，禁止编辑和左滑删除，详情高度自适应', (tester) async {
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
      final priceRow = find
          .ancestor(
            of: find.text(StockConfig.recordsEditPrice),
            matching: find.byType(Row),
          )
          .first;
      final priceValue = find.descendant(
        of: priceRow,
        matching: find.byType(SensitiveText),
      );
      expect(
        tester.getRect(priceValue).right,
        closeTo(tester.getRect(priceRow).right, .01),
      );

      final height = tester.getSize(find.byType(BottomSheet)).height;
      expect(height, lessThan(400));
      final time = find.byKey(const ValueKey('record-detail-time'));
      final hint = find.byKey(const ValueKey('record-detail-hint'));
      expect(
        tester.getRect(time).top,
        closeTo(tester.getRect(hint).bottom + 6, .01),
      );
      expect(
        tester.getRect(find.byType(BottomSheet)).bottom -
            tester.getRect(time).bottom,
        closeTo(12, .01),
      );
      tester.view.physicalSize = const Size(390, 1500);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(BottomSheet)).height,
        closeTo(height, .01),
      );
      expect(find.byType(TextField), findsNothing);
      expect(find.text(AppConfig.btnSave), findsNothing);
      expect(find.text(AppConfig.btnDelete), findsNothing);
      await tester.tap(find.byIcon(Icons.close).last);
      await tester.pumpAndSettle();
      final card = find.byType(Dismissible).first;
      expect(tester.widget<Dismissible>(card).direction, DismissDirection.none);
      await tester.drag(card, const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(find.byType(Dismissible), findsOneWidget);
      expect(find.text(AppConfig.btnDelete), findsNothing);
      expect(original.amount, 10);
      expect(original.shares, 10);
      expect(tester.takeException(), isNull);
    });
  }
}
