import 'package:assets/widgets/common/scroll_edges.dart';
import 'package:assets/config/stock_config.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/app_glass.dart';

import 'support/material_finders.dart';

import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/common/currency_selector.dart';

import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/utils/dividend_analysis.dart';
import 'package:assets/widgets/records/record_card_sizing.dart';
import 'package:assets/widgets/stock/edit_delete_dialogs.dart';
import 'package:assets/widgets/stock/trade_entry_sheet.dart';
import 'package:assets/widgets/stock/stock_entry_header.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';
import 'time_deposit_rollover_test.dart' show host;

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  tearDown(() => L10n.applyLanguage('zh'));
  Finder getReferenceButton() =>
      find.byKey(const ValueKey('trade-reference-price'));
  testWidgets('实际到账独立保存且不截断股息精度，清空后恢复计算', (tester) async {
    L10n.applyLanguage('zh');
    DividendRecord? saved;
    final original = DividendRecord(
      date: DateTime(2026, 1, 1),
      amount: .123456,
      shares: 10,
      taxRate: .1,
      currency: 'USD',
      receivedAmount: 1.034567,
      announcementId: 'period',
    );
    await tester.pumpWidget(
      host(
        TradeEntrySheet(
          stock: stock(),
          mode: TradeEntryMode.dividend,
          dividend: original,
          onDividend: (value) => saved = value,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('编辑派息记录'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
    expect(find.text('添加派息记录'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      '0.123456',
    );
    final received = find.descendant(
      of: find.byKey(const ValueKey('dividend-received-amount')),
      matching: find.byType(TextField),
    );
    await tester.enterText(received, '1.044321');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trade-submit')));
    await tester.pumpAndSettle();
    expect(saved!.afterTaxAmount, 1.044321);
    expect(saved!.amount, .123456);
    expect(saved!.announcementId, 'period');
    await tester.enterText(received, '');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trade-submit')));
    await tester.pumpAndSettle();
    expect(saved!.receivedAmount, isNull);
    expect(saved!.afterTaxAmount, closeTo(.123456 * 10 * .9, 1e-12));
  });
  for (final change in [false, true]) {
    testWidgets('参考单价保留精度，保存才确认到账（修改 $change）', (tester) async {
      L10n.applyLanguage('zh');
      DividendRecord? saved;
      await tester.pumpWidget(
        host(
          TradeEntrySheet(
            stock: stock(),
            mode: TradeEntryMode.dividend,
            canSelectCurrency: true,
            initialDividend: DividendRegistrationDraft(
              approximate: true,
              date: DateTime.now(),
              amount: .123456789123,
              shares: 10,
              taxRate: .1,
              currency: 'USD',
              announcementId: 'approx',
            ),
            onDividend: (value) => saved = value,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final price = find.descendant(
        of: find.byKey(const ValueKey('trade-price-group')),
        matching: find.byType(TextField),
      );
      expect(
        tester.widget<TextField>(price).controller!.text,
        '0.123456789123',
      );
      final hint = find.text(L10n.t('entryDividendReferenceHint'));
      expect(tester.widget<Text>(hint).style!.color, AppColors.warningText);
      if (change) {
        await tester.enterText(price, '0.25');
        await tester.pumpAndSettle();
        expect(hint, findsNothing);
      }
      expect(saved, isNull);
      await tester.tap(find.byKey(const ValueKey('trade-submit')));
      await tester.pumpAndSettle();
      expect(saved!.amount, change ? 0.25 : 0.123456789123);
      expect(saved!.announcementId, 'approx');
      expect(saved, isNot(isA<DividendRegistrationDraft>()));
      expect(saved!.afterTaxAmount, closeTo(saved!.amount * 9, 1e-10));
    });
  }
  testWidgets('公告缺单价时留空，手动输入实际单价后保留精度与关联', (tester) async {
    L10n.applyLanguage('zh');
    DividendRecord? saved;
    await tester.pumpWidget(
      host(
        TradeEntrySheet(
          stock: stock(),
          mode: TradeEntryMode.dividend,
          initialDividend: DividendRecord(
            date: DateTime.now(),
            amount: 0,
            shares: 10,
            currency: 'USD',
            announcementId: 'unpriced',
          ),
          onDividend: (value) => saved = value,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final price = find.descendant(
      of: find.byKey(const ValueKey('trade-price-group')),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(price).controller!.text, isEmpty);
    expect(find.byKey(const ValueKey('trade-error')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('trade-submit')));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    await tester.enterText(price, '2.7588999');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trade-submit')));
    await tester.pumpAndSettle();
    expect(saved!.amount, 2.7588999);
    expect(saved!.announcementId, 'unpriced');
  });
  testWidgets('公告预填不允许把未来派息保存为已到账，实际到账关联保留', (tester) async {
    L10n.applyLanguage('zh');
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    DividendRecord? saved;
    await tester.pumpWidget(
      host(
        TradeEntrySheet(
          stock: stock(),
          mode: TradeEntryMode.dividend,
          initialDividend: DividendRecord(
            date: tomorrow,
            amount: .5,
            shares: 10,
            currency: 'USD',
            announcementId: 'test-announcement',
          ),
          onDividend: (value) => saved = value,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('添加派息记录'), findsOneWidget);
    expect(find.text('保存记录'), findsOneWidget);
    expect(find.text('编辑派息记录'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('trade-submit')));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    final warning = find.text(L10n.t('analysisReceiptDateError'));
    expect(warning, findsOneWidget);
    expect(
      tester.getBottomLeft(warning).dy,
      lessThan(
        tester.getTopLeft(find.byKey(const ValueKey('trade-price-group'))).dy,
      ),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
  String enteredPrice(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField).first).controller!.text;
  Future<void> showTrade(
    WidgetTester tester,
    StockModel holding, {
    bool selectCurrency = false,
  }) async {
    await tester.pumpWidget(
      host(
        TradeEntrySheet(
          stock: holding,
          mode: TradeEntryMode.open,
          canSelectCurrency: selectCurrency,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('交易和派息表单的股票信息下方不叠加按钮留白，高度随内容变化', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final brightness in Brightness.values) {
      AppColors.applyBrightness(brightness);
      for (final width in [320.0, 1024.0]) {
        for (final scale in [1.0, 2.0]) {
          tester.view.physicalSize = Size(width, 1600);
          for (final mode in TradeEntryMode.values) {
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.data(brightness),
                home: MediaQuery(
                  data: MediaQueryData(
                    size: Size(width, 1600),
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: Scaffold(
                    body: Align(
                      alignment: Alignment.bottomCenter,
                      child: TradeEntrySheet(
                        stock: stock(shares: 100),
                        mode: mode,
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final header = tester.getRect(find.byType(StockEntryHeader));
            final groups = find.byType(AppFormFieldGroup);
            final first = tester.widget<AppFormFieldGroup>(groups.first);
            final label = tester.getRect(
              find.descendant(
                of: groups.first,
                matching: find.text(first.label),
              ),
            );
            expect(
              label.top - header.bottom,
              closeTo(12, 1),
              reason: '$mode/$width/$scale',
            );
            final summary = find.byKey(const ValueKey('trade-summary'));
            final tradeFields = find.ancestor(
              of: groups.first,
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Column &&
                    widget.spacing == AppFormSpacing.inputField,
              ),
            );
            expect(
              tester.getTopLeft(summary).dy -
                  tester.getBottomLeft(tradeFields).dy,
              closeTo(12, 1),
              reason: '$mode/$width/$scale',
            );
            if (mode == TradeEntryMode.reduce) {
              final before = tester.getRect(
                find.byKey(const ValueKey('trade-price-group')),
              );
              final sharesGroup = find.byKey(
                const ValueKey('trade-shares-group'),
              );
              final shares = tester.widget<AppFormFieldGroup>(sharesGroup);
              final sharesLabel = tester.getRect(
                find.descendant(
                  of: sharesGroup,
                  matching: find.text(shares.label),
                ),
              );
              expect(
                sharesLabel.top - before.bottom,
                closeTo(AppFormSpacing.inputField, 1),
              );
            }
            final save = tester.getRect(
              find.byKey(const ValueKey('trade-submit')),
            );
            final sheet = tester.getRect(find.byType(AppFormSheet));
            expect(
              sheet.height,
              lessThanOrEqualTo(1600 * AppFormSheet.heightFactor),
            );
            expect(
              sheet.bottom - save.bottom,
              closeTo(AppFormSpacing.inset, .01),
            );
            expect(tester.takeException(), isNull);
          }
        }
      }
    }
  });
  testWidgets('参考价明细最多保留四位小数，刷新后提示与填入值同步', (tester) async {
    await http.runWithClient(
      () async {
        await showTrade(
          tester,
          stock(symbol: 'REFERENCE_FRESH', price: 1.2345),
        );
        expect(findTooltip('填入参考价: \$1.2345'), findsOneWidget);
        expect(find.text('填入参考价'), findsOneWidget);
        expect(find.text(L10n.t('entryBuyTotal')), findsOneWidget);
        expect(find.text('成交价 · USD'), findsNothing);
        expect(find.text('手续费（可选） · USD'), findsNothing);
        await tester.enterText(find.byType(TextField).first, '9');
        await tester.tap(getReferenceButton());
        await tester.pumpAndSettle();
        expect(enteredPrice(tester), '1.2367');
        expect(findTooltip('填入参考价: \$1.2367'), findsOneWidget);
        expect(findTooltip('填入参考价: \$1.2345'), findsNothing);
      },
      () => MockClient(
        (_) async => http.Response('v="0~TEST~TEST~1.2367~0";', 200),
      ),
    );
  });

  testWidgets('在线参考价按持仓币种换算，提示与输入一致', (tester) async {
    await http.runWithClient(
      () async {
        await showTrade(
          tester,
          stock(symbol: 'REFERENCE_FX', currency: 'CNY', price: 7),
        );
        await tester.tap(getReferenceButton());
        await tester.pumpAndSettle();
        expect(enteredPrice(tester), '8.6394');
        expect(findTooltip('填入参考价: ¥8.6394'), findsOneWidget);
      },
      () => MockClient(
        (_) async => http.Response('v="0~TEST~TEST~1.2342~0";', 200),
      ),
    );
  });

  testWidgets('自定义股票切换币种后参考价按汇率换算', (tester) async {
    await showTrade(
      tester,
      stock(custom: true, price: 1.2345),
      selectCurrency: true,
    );
    await tester.tap(find.byType(CompactCurrencySelector));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CNY').last);
    await tester.pumpAndSettle();
    expect(findTooltip('填入参考价: ¥8.6415'), findsOneWidget);
    await tester.tap(getReferenceButton());
    await tester.pumpAndSettle();
    expect(enteredPrice(tester), '8.6415');
  });

  testWidgets('缺少汇率时保留输入并显示参考价原币种', (tester) async {
    await http.runWithClient(() async {
      await showTrade(
        tester,
        stock(custom: true, price: 1.2345),
        selectCurrency: true,
      );
      await tester.enterText(find.byType(TextField).first, '9.8765');
      await tester.tap(find.byType(CompactCurrencySelector));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('CHF'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('CHF').last);
      await tester.pumpAndSettle();
      expect(findTooltip('填入参考价: \$1.2345'), findsOneWidget);
      await tester.tap(getReferenceButton());
      await tester.pumpAndSettle();
      expect(enteredPrice(tester), '9.8765');
      expect(findTooltip('填入参考价: \$1.2345'), findsOneWidget);
    }, () => MockClient((_) async => http.Response('{}', 400)));
  });

  for (final changeCurrency in [false, true]) {
    testWidgets('等待参考价时${changeCurrency ? '切换币种' : '修改价格'}不会被旧请求覆盖', (
      tester,
    ) async {
      final response = Completer<http.Response>();
      await http.runWithClient(() async {
        await showTrade(
          tester,
          stock(symbol: 'REFERENCE_PENDING_$changeCurrency'),
          selectCurrency: true,
        );
        await tester.tap(getReferenceButton());
        await tester.pump();
        if (changeCurrency) {
          await tester.tap(find.byType(CompactCurrencySelector));
          await tester.pumpAndSettle();
          await tester.tap(find.text('CNY').last);
          await tester.pumpAndSettle();
        } else {
          await tester.enterText(find.byType(TextField).first, '9.8765');
        }
        response.complete(http.Response('v="0~TEST~TEST~1.2345~0";', 200));
        await tester.pumpAndSettle();
        expect(enteredPrice(tester), changeCurrency ? '12' : '9.8765');
      }, () => MockClient((_) => response.future));
    });
  }

  testWidgets(
    'filled actions keep readable white text and uniform field spacing in both themes',
    (tester) async {
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      addTearDown(() => AppColors.applyBrightness(previous));
      for (final brightness in Brightness.values) {
        AppColors.applyBrightness(brightness);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: Scaffold(
              body: TradeEntrySheet(stock: stock(), mode: TradeEntryMode.open),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final button = find.byKey(const ValueKey('trade-submit'));
        final surface = tester.widget<FilledButton>(
          find
              .descendant(of: button, matching: find.byType(FilledButton))
              .first,
        );
        final label = tester.widget<Text>(
          find.descendant(of: button, matching: find.text(L10n.t('btnSave'))),
        );
        expect(label.data, L10n.t('btnSave'));
        final background = surface.style!.backgroundColor!.resolve({})!;
        final foreground = surface.style!.foregroundColor!.resolve({})!;
        expect(background, AppColors.primaryButton);
        expect(
          (foreground.computeLuminance() + .05) /
              (background.computeLuminance() + .05),
          greaterThanOrEqualTo(4.5),
        );
        for (final pair in [
          ('trade-price-group', 'trade-shares-group'),
          ('trade-shares-group', 'trade-fee-group'),
        ]) {
          final before = tester.getRect(find.byKey(ValueKey(pair.$1)));
          final after = tester.getRect(find.byKey(ValueKey(pair.$2)));
          expect(
            after.top - before.bottom,
            closeTo(AppFormSpacing.inputField, .01),
          );
        }
        for (final key in [
          'trade-price-group',
          'trade-shares-group',
          'trade-fee-group',
        ]) {
          final group = find.byKey(ValueKey(key));
          final field = tester.widget<AppFormFieldGroup>(group);
          final labelBounds = tester.getRect(
            find.descendant(of: group, matching: find.text(field.label)),
          );
          final inputBounds = tester.getRect(
            find.descendant(of: group, matching: find.byType(TextField)),
          );
          expect(
            inputBounds.top - labelBounds.bottom,
            closeTo(AppFormSpacing.label, .01),
            reason: key,
          );
        }
        final reference = find.byKey(const ValueKey('trade-reference-price'));
        expect(tester.getSize(reference).width, greaterThanOrEqualTo(44));
        final referenceLabel = tester.getRect(
          find.descendant(
            of: reference,
            matching: find.text(L10n.t('entryReferencePrice')),
          ),
        );
        final priceInput = tester.getRect(
          find.descendant(
            of: find.byKey(const ValueKey('trade-price-group')),
            matching: find.byType(TextField),
          ),
        );
        expect(
          priceInput.top - referenceLabel.bottom,
          closeTo(AppFormSpacing.label, .01),
        );
        final priceLabel = tester.getRect(find.text(StockConfig.editPriceHint));
        expect(referenceLabel.top, closeTo(priceLabel.top, .01));
        final referenceText = tester.widget<Text>(
          find.descendant(
            of: reference,
            matching: find.text(L10n.t('entryReferencePrice')),
          ),
        );
        expect(referenceText.style?.height, TextStyles.body13Grey.height);
        expect(referenceText.style?.fontSize, TextStyles.body13Grey.fontSize);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    },
  );
  testWidgets('全部语言的派息和减仓表单适配窄屏及大字体', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      for (final mode in [TradeEntryMode.dividend, TradeEntryMode.reduce]) {
        await tester.pumpWidget(
          host(
            MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 900),
                textScaler: TextScaler.linear(1.4),
              ),
              child: TradeEntrySheet(stock: stock(shares: 100), mode: mode),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final viewport = find.descendant(
          of: find.byType(TradeEntrySheet),
          matching: find.byType(ScrollEdges),
        );
        expect(tester.widget<ScrollEdges>(viewport).footer, isTrue);
        if (mode == TradeEntryMode.dividend) {
          expect(
            find.text(L10n.t('dividendAddTitle')),
            findsOneWidget,
            reason: language,
          );
          expect(
            find.text(L10n.t('dividendConfirm')),
            findsOneWidget,
            reason: language,
          );
        }
        await tester.ensureVisible(
          find.byKey(const ValueKey('trade-fee-group')),
        );
        await tester.pumpAndSettle();
        for (final key in [
          'trade-price-group',
          'trade-shares-group',
          'trade-fee-group',
        ]) {
          final group = find.byKey(ValueKey(key));
          final field = tester.widget<AppFormFieldGroup>(group);
          final labelBounds = tester.getRect(
            find.descendant(of: group, matching: find.text(field.label)),
          );
          final inputBounds = tester.getRect(find.byWidget(field.child));
          expect(
            inputBounds.top - labelBounds.bottom,
            closeTo(AppFormSpacing.label, .01),
            reason: '$language/$mode/$key',
          );
        }
        expect(tester.takeException(), isNull, reason: '$language/$mode');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    }
  });

  Future<void> open(WidgetTester tester, TradeEntrySheet sheet) async {
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              builder: (_) => sheet,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  for (final brightness in Brightness.values) {
    for (final editing in [false, true]) {
      testWidgets('派息税率菜单贴合字段并保存选择：$brightness/edit=$editing', (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
        AppColors.applyBrightness(brightness);
        addTearDown(() => AppColors.applyBrightness(previous));
        DividendRecord? saved;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: Scaffold(
              body: TradeEntrySheet(
                stock: stock(shares: 100),
                mode: TradeEntryMode.dividend,
                dividend: editing
                    ? DividendRecord(
                        date: DateTime(2026, 12, 1),
                        amount: 2,
                        shares: 100,
                        taxRate: .23,
                        currency: 'USD',
                      )
                    : null,
                onDividend: (record) => saved = record,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (!editing) {
          await tester.enterText(find.byType(TextField).first, '2');
        }
        final field = find.byType(AppFilterDropdown<double>);
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        final anchor = tester.getRect(field);
        await tester.tap(field);
        await tester.pumpAndSettle();
        final option = find.text('20.00%').last;
        final menu = find
            .ancestor(of: option, matching: find.byType(Material))
            .first;
        final bounds = tester.getRect(menu);
        expect(bounds.left, greaterThanOrEqualTo(anchor.left - 1));
        expect(bounds.right, lessThanOrEqualTo(anchor.right + 1));
        expect(bounds.height, lessThanOrEqualTo(844 * .45 + 1));
        expect(bounds.overlaps(anchor), isFalse);
        expect(tester.widget<Material>(menu).color, Colors.transparent);
        expect(
          find.ancestor(of: option, matching: find.byType(AppGlass)),
          findsOneWidget,
        );
        if (editing) expect(find.text('23.00%'), findsWidgets);
        await tester.tap(option);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: field, matching: find.text('20.00%')),
          findsOneWidget,
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('trade-submit')));
        await tester.pumpAndSettle();
        expect(saved, isNotNull);
        expect(saved!.taxRate, .2);
        expect(saved!.afterTaxAmount, closeTo(160, .001));
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('dividend quantity is independent and zero cannot be saved', (
    tester,
  ) async {
    L10n.applyLanguage('en');
    DividendRecord? saved;
    await open(
      tester,
      TradeEntrySheet(
        stock: stock(shares: 100),
        mode: TradeEntryMode.dividend,
        onDividend: (r) => saved = r,
      ),
    );
    await tester.enterText(find.byType(TextField).at(0), '.25');
    await tester.enterText(find.byType(TextField).at(1), '0');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('trade-submit')));
    await tester.pump();
    expect(saved, isNull);
    expect(find.byKey(const ValueKey('trade-error')), findsNothing);
    // 无效输入时按钮直接禁用，不触发提交或错误提示。
    await tester.enterText(find.byType(TextField).at(1), '80');
    await tester.pump();
    expect(find.text('\$18.00'), findsOneWidget);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('trade-submit')));
    expect(saved!.shares, 80);
    expect(saved!.afterTaxAmount, 18);
    expect(stock(shares: 100).shares, 100);
  });
  for (final isAdd in [true, false]) {
    testWidgets('增减仓选填成交时刻并保留保存时刻（加仓=$isAdd）', (tester) async {
      L10n.applyLanguage('en');
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(isAdd ? 430 : 1024, 950);
      addTearDown(tester.view.reset);
      final position = stock(shares: 10);
      OperationRecord? saved;
      await tester.pumpWidget(
        host(
          EditStockDialog(
            stock: position,
            isAdd: isAdd,
            operationRecords: [trade()],
            onSave: (_, record, _) => saved = record,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final selector = find.byKey(const ValueKey('trade-execution-time'));
      final clear = find
          .byKey(const ValueKey('trade-clear-execution-time'))
          .hitTestable();
      final save = find.byKey(const ValueKey('trade-submit'));
      expect(find.text('Trade time (optional)'), findsOneWidget);
      expect(find.text('Defaults to when you save'), findsOneWidget);
      expect(clear, findsNothing);
      await tester.enterText(find.byType(TextField).at(1), '2');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.ensureVisible(selector);
      final heading = find.text('Trade time (optional)');
      final timeGroup = find.ancestor(
        of: selector,
        matching: find.byType(AppFormFieldGroup),
      );
      final fee = find.byKey(const ValueKey('trade-fee-group'));
      double inputOffset() =>
          tester.getRect(selector).top - tester.getRect(fee).bottom;
      final emptyOffset = inputOffset();
      expect(
        tester.getRect(timeGroup).top - tester.getRect(fee).bottom,
        closeTo(AppFormSpacing.inputField, .01),
      );
      await tester.tap(selector);
      await tester.pumpAndSettle();
      tester
          .widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
          .onDateChanged(DateTime(2024, 6, 4));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK').last);
      await tester.pumpAndSettle();
      final timePicker = find.byType(TimePickerDialog);
      Navigator.of(tester.element(timePicker))
          .pop(const TimeOfDay(hour: 9, minute: 45));
      await tester.pumpAndSettle();

      final executedAt = DateTime(2024, 6, 4, 9, 45);
      expect(find.text(AppDateTime.timestamp(executedAt)), findsOneWidget);
      expect(clear, findsOneWidget);
      expect(
        find.descendant(of: clear, matching: find.text('Clear')),
        findsOneWidget,
      );
      expect(inputOffset(), closeTo(emptyOffset, .01));
      expect(
        tester.getRect(selector).top - tester.getRect(heading).bottom,
        closeTo(AppFormSpacing.label, .01),
      );
      expect(
        tester.getRect(find.text('Clear').hitTestable()).bottom,
        closeTo(tester.getRect(heading).bottom, .01),
      );
      if (!isAdd) {
        await tester.tap(clear);
        await tester.pumpAndSettle();
        expect(find.text(AppDateTime.timestamp(executedAt)), findsNothing);
        expect(find.text('Defaults to when you save'), findsOneWidget);
        expect(clear, findsNothing);
        expect(inputOffset(), closeTo(emptyOffset, .01));
      }
      final beforeSave = DateTime.now();
      await tester.tap(save);
      await tester.pumpAndSettle();
      final record = saved!;
      expect(record.executedAt, isAdd ? executedAt : isNull);
      expect(record.date, record.operationTime);
      expect(record.operationTime.isBefore(beforeSave), isFalse);
      expect(
        RecordCardContent.operation(position, record).timestamp,
        AppDateTime.timestamp(isAdd ? executedAt : record.operationTime),
      );
    });
  }
  testWidgets(
    'sell overflow and all-shares cancellation keep state unchanged',
    (tester) async {
      L10n.applyLanguage('en');
      var saved = false;
      await open(
        tester,
        TradeEntrySheet(
          stock: stock(shares: 100),
          mode: TradeEntryMode.reduce,
          onTrade: (_, _, _, _, _) => saved = true,
        ),
      );
      await tester.enterText(find.byType(TextField).at(1), '101');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('trade-submit')));
      await tester.pump();
      expect(saved, isFalse);
      await tester.ensureVisible(find.byKey(const ValueKey('trade-sell-all')));
      await tester.tap(find.byKey(const ValueKey('trade-sell-all')));
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        '100',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('trade-submit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(saved, isFalse);
    },
  );
  testWidgets(
    'manual fee survives price changes and all languages fit narrow screens',
    (tester) async {
      tester.view.physicalSize = const Size(320, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final language in L10n.languages.keys) {
        L10n.applyLanguage(language);
        await open(
          tester,
          TradeEntrySheet(stock: stock(), mode: TradeEntryMode.open),
        );
        await tester.enterText(find.byType(TextField).at(1), '10');
        await tester.ensureVisible(find.byType(TextField).at(2));
        await tester.enterText(find.byType(TextField).at(2), '7');
        await tester.ensureVisible(find.byType(TextField).at(0));
        await tester.enterText(find.byType(TextField).at(0), '20');
        expect(
          tester
              .widget<TextField>(find.byType(TextField).at(2))
              .controller!
              .text,
          '7',
        );
        expect(tester.takeException(), isNull, reason: language);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    },
  );
}
