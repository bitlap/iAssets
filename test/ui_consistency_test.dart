import 'package:assets/utils/date_time_util.dart';
import 'package:assets/widgets/common/form_sheet.dart';

import 'dart:async';
import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/widgets/common/sensitive_text.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/services/crypto/crypto_store.dart';
import 'package:assets/widgets/asset/asset_dialogs.dart';
import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/currency_selector.dart';
import 'package:assets/widgets/common/dialog_utils.dart';
import 'package:assets/widgets/common/file_browser_dialog.dart';
import 'package:assets/widgets/common/section_title.dart';
import 'package:assets/widgets/crypto/add_exchange_sheet.dart';
import 'package:assets/widgets/dividend/dividend_filter_row.dart';
import 'package:assets/widgets/stock/stock_list_header.dart';
import 'package:assets/widgets/stock/trade_entry_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  tearDown(() => L10n.applyLanguage(L10n.langZh));

  test('深浅主题的导航栏、时间选择与勾选使用公共样式', () {
    for (final brightness in Brightness.values) {
      final theme = AppTheme.data(brightness);
      expect(theme.appBarTheme.centerTitle, isTrue);
      expect(theme.appBarTheme.scrolledUnderElevation, 0);
      expect(theme.timePickerTheme.dialHandColor, AppColors.primaryButton);
      const selected = {WidgetState.selected};
      expect(
        theme.checkboxTheme.fillColor!.resolve(selected),
        AppColors.primaryButton,
      );
      expect(
        theme.checkboxTheme.checkColor!.resolve(selected),
        AppColors.onAccent,
      );
    }
  });

  testWidgets('时间选择器与应用时制一致，保留初始时间', (tester) async {
    for (final lang in [L10n.langZh, L10n.langEn]) {
      L10n.applyLanguage(lang);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(alwaysUse24HourFormat: !AppDateTime.uses24HourFormat),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAppTimePicker(context, 930),
                child: const Text('time'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('time'));
      await tester.pumpAndSettle();
      final dialog = find.byType(TimePickerDialog);
      expect(
        tester.widget<TimePickerDialog>(dialog).initialTime,
        const TimeOfDay(hour: 15, minute: 30),
      );
      final context = tester.element(dialog);
      expect(
        MediaQuery.alwaysUse24HourFormatOf(context),
        AppDateTime.uses24HourFormat,
      );
      Navigator.pop(context);
      await tester.pumpAndSettle();
    }
  });

  test('关闭开关时滑块与轨道在深浅主题下均清晰可辨', () {
    final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
    addTearDown(() => AppColors.applyBrightness(previous));
    for (final brightness in Brightness.values) {
      AppColors.applyBrightness(brightness);
      final thumb = AppColors.switchInactiveThumb.computeLuminance() + .05;
      final track = AppColors.switchInactiveTrack.computeLuminance() + .05;
      final contrast = thumb > track ? thumb / track : track / thumb;
      expect(contrast, greaterThanOrEqualTo(3), reason: brightness.name);
    }
  });

  testWidgets('资产保存等待持久化，失败保留输入且不重复提交', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.display.size = tester.view.physicalSize;
    addTearDown(tester.view.display.resetSize);
    addTearDown(tester.view.reset);
    var calls = 0;
    String? draftId;
    var pending = Completer<bool>();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showCashAssetDialog(
                context,
                defaultCurrency: 'USD',
                assetCount: 0,
                onSave: (asset) {
                  calls++;
                  expect(asset.name, '工资账户');
                  draftId ??= asset.id;
                  expect(asset.id, draftId);
                  return pending.future;
                },
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '工资账户');
    await tester.enterText(find.byType(TextField).last, '123.45');
    await tester.pump();
    await tester.tap(find.text(L10n.t('btnSave')));
    await tester.pump();
    // 加载中只展示进度文案，重复点击仍应由同一按钮拦截。
    await tester.tap(find.byType(FilledButton));
    expect(calls, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.drag(find.byType(BottomSheet), const Offset(0, 500));
    // 保存进度会持续旋转，只推进布局与路由动画，不等待进度自行结束。
    await tester.pump(const Duration(milliseconds: 300));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(BottomSheet), findsOneWidget);
    pending.complete(false);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      '123.45',
    );
    pending = Completer<bool>();
    await tester.pump();
    await tester.tap(find.text(L10n.t('btnSave')));
    await tester.pump();
    pending.complete(true);
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('币种选择返回只关闭浮层，选取后回调一次', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => CurrencySelector.show(
                context: context,
                selectedCurrency: 'USD',
                onCurrencyChanged: (_) => calls++,
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('打开'), findsOneWidget);
    expect(calls, 0);
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('USD'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('目录读取失败显示重试而非空目录，恢复后可继续浏览', (tester) async {
    final folder = Directory('${storage.path}/不可读目录')..createSync();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => FileBrowserDialog.show(context),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
      if (find.text('不可读目录').evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('不可读目录'));
    folder.deleteSync();
    await tester.tap(find.text('不可读目录'));
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
      if (find.text(L10n.t('activityRetry')).evaluate().isNotEmpty) break;
    }
    expect(find.text(L10n.t('activityRetry')), findsOneWidget);
    expect(find.text(L10n.t('fileBrowserEmpty')), findsNothing);
    folder.createSync();
    await tester.tap(find.text(L10n.t('activityRetry')));
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
      if (find.text(L10n.t('fileBrowserEmpty')).evaluate().isNotEmpty) break;
    }
    expect(find.text(L10n.t('fileBrowserEmpty')), findsOneWidget);
    expect(find.text(L10n.t('activityRetry')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  for (final brightness in Brightness.values) {
    testWidgets('日期选中无描边，未选中今天保留文字标记：$brightness', (tester) async {
      AppColors.applyBrightness(brightness);
      final today = DateUtils.dateOnly(DateTime.now());
      final other = today.day < 28
          ? today.add(const Duration(days: 1))
          : today.subtract(const Duration(days: 1));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showDatePickerDialog(context, initialDate: today),
                child: const Text('日期'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('日期'));
      await tester.pumpAndSettle();
      Finder day(DateTime date) => find.descendant(
        of: find.byType(CalendarDatePicker),
        matching: find.text('${date.day}'),
      );
      ShapeDecoration decoration(DateTime date) =>
          tester
                  .widget<Ink>(
                    find
                        .ancestor(of: day(date), matching: find.byType(Ink))
                        .first,
                  )
                  .decoration!
              as ShapeDecoration;
      expect(
        (decoration(today).shape as OutlinedBorder).side.style,
        BorderStyle.none,
      );
      expect(decoration(today).color, AppColors.primaryButton);
      expect(tester.widget<Text>(day(today)).style!.color, AppColors.onAccent);
      await tester.tap(day(other));
      await tester.pumpAndSettle();
      expect(
        (decoration(other).shape as OutlinedBorder).side.style,
        BorderStyle.none,
      );
      expect(decoration(other).color, AppColors.primaryButton);
      expect(
        (decoration(today).shape as OutlinedBorder).side.style,
        BorderStyle.none,
      );
      expect(decoration(today).color, Colors.transparent);
      expect(
        tester.widget<Text>(day(today)).style!.color,
        brightness == Brightness.dark
            ? const Color(0xFF5B9CF6)
            : const Color(0xFF007AFF),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('既有日期超出默认年份范围仍能打开并保留原日期', (tester) async {
    for (final date in [
      DateTime(1998, 12, 20),
      DateTime(2100, 1, 15),
      DateTime(2102, 5, 1),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showDatePickerDialog(context, initialDate: date),
                child: const Text('日期'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('日期'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DatePickerDialog>(find.byType(DatePickerDialog))
            .initialDate,
        date,
      );
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('汇总金额在大字体和窄宽度下保持完整单行并遵守隐私隐藏', (tester) async {
    final privacy = PrivacyService.instance.hideAmounts;
    final previous = privacy.value;
    privacy.value = false;
    addTearDown(() => privacy.value = previous);
    for (final scale in [1.0, 2.0, 3.0]) {
      for (final width in [120.0, 280.0, 760.0]) {
        const value = r'$225000000000.00';
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: width,
                    child: SensitiveText(
                      value,
                      fitWidth: true,
                      style: TextStyles.amountLarge,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final paragraph = tester.renderObject<RenderParagraph>(
          find.text(value),
        );
        final boxes = paragraph.getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: value.length),
        );
        expect(boxes.map((b) => b.top.round()).toSet().length, 1);
        expect(
          tester.getSize(find.byType(SensitiveText)).width,
          lessThanOrEqualTo(width),
        );
        privacy.value = true;
        await tester.pump();
        expect(find.text(value), findsNothing);
        expect(find.text('••••'), findsOneWidget);
        privacy.value = false;
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('大字体标题和筛选按内容展开：$brightness', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final size in const [
        Size(320, 568),
        Size(568, 320),
        Size(768, 1024),
        Size(1366, 768),
      ]) {
        tester.view.physicalSize = size;
        tester.view.display.size = tester.view.physicalSize;
        addTearDown(tester.view.display.resetSize);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    AnimatedHomeHeader(
                      currency: 'USD',
                      onSelectCurrency: (_) {},
                      page: 0,
                      stockTitle: '股票',
                      cryptoTitle: '加密货币',
                      assetTitle: '资产',
                      onBackup: () {},
                      onSettings: () {},
                      onPrivacy: () {},
                    ),
                    StockListHeader(
                      sortColumn: 'name',
                      sortAscending: true,
                      onColumnTap: (_) {},
                      onMarketChanged: (_) {},
                      filterMarket: null,
                    ),
                    DividendFilterRow(
                      filterMarket: null,
                      onScopeChanged: (_) {},
                      onFilterChanged: (_) {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$size');
        for (final button in find.byType(IconButton).evaluate()) {
          final size = tester.getSize(find.byWidget(button.widget));
          expect(size.height, greaterThanOrEqualTo(44));
          expect(size.width, greaterThanOrEqualTo(44));
        }
      }
    });

    testWidgets('大字体底部表单适应大小屏、横屏和平板居中：$brightness', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      AppColors.applyBrightness(brightness);
      addTearDown(() => AppColors.applyBrightness(previous));
      final store = CryptoStore();
      addTearDown(store.dispose);
      for (final size in const [
        Size(320, 568),
        Size(568, 320),
        Size(768, 1024),
        Size(1366, 768),
        Size(600, 900),
      ]) {
        tester.view.physicalSize = size;
        tester.view.display.size = tester.view.physicalSize;
        addTearDown(tester.view.display.resetSize);
        for (final open in <void Function(BuildContext)>[
          (context) => showCashAssetDialog(
            context,
            defaultCurrency: 'USD',
            assetCount: 0,
          ),
          (context) => showAppBottomSheet<void>(
            context: context,
            builder: (_) =>
                TradeEntrySheet(stock: stock(), mode: TradeEntryMode.dividend),
          ),
          (context) => showAddExchangeSheet(context, store),
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              key: UniqueKey(),
              theme: AppTheme.data(brightness),
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => open(context),
                    child: const Text('打开'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('打开'));
          await tester.pumpAndSettle();
          final tablet = size.shortestSide >= 600;
          final rect = tester.getRect(
            tablet ? find.byType(AppSheetDialog) : find.byType(BottomSheet),
          );
          expect(rect.width, closeTo(tablet ? 560 : size.width, .01));
          if (tablet) {
            expect(
              (rect.center - size.center(Offset.zero)).distance,
              lessThan(.01),
            );
          } else {
            expect(rect.bottom, size.height);
          }
          expect(rect.height, lessThanOrEqualTo(size.height));
          expect(tester.takeException(), isNull, reason: '$size');
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        }
      }
    });
  }
}
