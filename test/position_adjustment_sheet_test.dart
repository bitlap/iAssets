import 'package:assets/config/app_config.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/widgets/records/records_dialog.dart';
import 'package:assets/widgets/records/records_op_tab.dart';
import 'package:assets/widgets/records/records_div_tab.dart';
import 'dart:async';
import 'dart:io';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:assets/widgets/common/app_action_button.dart';
import 'package:assets/widgets/stock/position_adjustment_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/core_fixtures.dart';

Widget host(
  Widget child, {
  double scale = 1,
  Brightness brightness = Brightness.dark,
  double keyboard = 0,
}) => MaterialApp(
  theme: AppTheme.data(brightness),
  locale: L10n.currentLocale,
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  supportedLocales: L10n.languages.values.map((v) => v.locale).toList(),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(scale),
        viewInsets: EdgeInsets.only(bottom: keyboard),
      ),
      child: Directionality(
        textDirection: {'ar', 'he', 'fa'}.contains(L10n.currentLang)
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: Scaffold(
          body: Align(alignment: Alignment.bottomCenter, child: child),
        ),
      ),
    ),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUpAll(() async => dir = await initializeTestStorage());
  tearDownAll(() => dir.deleteSync(recursive: true));
  tearDown(() => L10n.applyLanguage('zh'));
  Finder field(String key) => find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(TextField),
  );
  bool enabled(WidgetTester tester) =>
      tester.widget<AppActionButton>(find.byType(AppActionButton)).onTap !=
      null;
  PositionAdjustmentSheet sheet({
    double quantity = 10,
    double totalCost = 2000,
    Future<void> Function(double, double)? save,
  }) => PositionAdjustmentSheet(
    stock: stock(custom: true, price: 225, shares: quantity),
    initialCost: totalCost,
    onSave: save ?? (_, _) async {},
  );

  testWidgets('校正记录快照只读不可删除，记录与股息卡片等高', (tester) async {
    final correction = OperationRecord(
      date: DateTime.now(),
      type: 'positionAdjustment',
      description: '',
      action: TradeAction.adjust,
      amount: 0,
      shares: 0,
      adjustment: const PositionAdjustment(
        beforeShares: 10,
        beforeCost: 2000,
        shares: 12,
        cost: 2340,
        referencePrice: 225,
      ),
    );
    await tester.pumpWidget(
      host(
        RecordsDialog(
          stock: stock(custom: true, shares: 12),
          operationRecords: [correction, trade()],
          dividendRecords: [dividend()],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final opCards = find.descendant(
      of: find.byType(OperationRecordsTab),
      matching: find.byType(Dismissible),
    );
    final height = tester.getSize(opCards.first).height;
    expect(tester.getSize(opCards.last).height, height);
    await tester.tap(find.text('校正持仓 TEST'));
    await tester.pumpAndSettle();
    expect(find.byType(PositionAdjustmentPreview), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    final time = find.byKey(const ValueKey('record-detail-time'));
    final hint = find.byKey(const ValueKey('record-detail-hint'));
    expect(
      tester.getRect(time).top,
      closeTo(tester.getRect(hint).bottom + 6, .01),
    );
    expect(
      find.byKey(const ValueKey('position-before-shares')),
      findsOneWidget,
    );
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    await tester.drag(opCards.first, const Offset(-600, 0));
    await tester.pumpAndSettle();
    // 左滑不会删除或切换到派息列表。
    expect(find.byType(DividendRecordsTab), findsNothing);
    expect(
      tester.widget<Dismissible>(opCards.first).direction,
      DismissDirection.none,
    );
    expect(opCards, findsNWidgets(2));
    expect(find.text(AppConfig.btnDelete), findsNothing);
    final remainingHeight = tester.getSize(opCards.first).height;
    await tester.pumpWidget(
      host(
        RecordsDialog(
          stock: stock(custom: true, shares: 12),
          kind: StockRecordKind.dividends,
          operationRecords: [correction, trade()],
          dividendRecords: [dividend()],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final divCards = find.descendant(
      of: find.byType(DividendRecordsTab),
      matching: find.byType(Dismissible),
    );
    // 只读交易与可编辑派息仍使用相同的记录卡片高度规则。
    expect(tester.getSize(divCards.first).height, remainingHeight);
  });

  testWidgets('未修改禁用保存，微小数量及成本原值完整保留', (tester) async {
    for (final pair in [
      (10.0, 2000.0),
      (1.23456789, 12.3456789),
      (1e-20, 1e-18),
    ]) {
      await tester.pumpWidget(
        host(sheet(quantity: pair.$1, totalCost: pair.$2)),
      );
      await tester.pumpAndSettle();
      expect(
        double.parse(
          tester.widget<TextField>(field('position-shares')).controller!.text,
        ),
        pair.$1,
      );
      expect(
        double.parse(
          tester.widget<TextField>(field('position-cost')).controller!.text,
        ),
        pair.$2,
      );
      expect(enabled(tester), isFalse);
      await tester.pumpWidget(const SizedBox());
    }
  });
  testWidgets('对比仅显示变更项，恢复原值后禁用保存；微小成本变化可见', (tester) async {
    await tester.pumpWidget(host(sheet()));
    await tester.pumpAndSettle();
    await tester.enterText(field('position-shares'), '12');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('position-after-cost')), findsNothing);
    expect(find.byKey(const ValueKey('position-after-shares')), findsOneWidget);
    expect(enabled(tester), isTrue);
    await tester.enterText(field('position-shares'), '10');
    await tester.pumpAndSettle();
    expect(enabled(tester), isFalse);
    await tester.enterText(field('position-cost'), '2000.000001');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('position-after-cost')), findsOneWidget);
  });
  testWidgets('非法股数、溢出及不完整输入禁用保存，允许零和负净成本', (tester) async {
    await tester.pumpWidget(host(sheet()));
    await tester.pumpAndSettle();
    for (final value in ['0', '.', '', '9' * 309]) {
      await tester.enterText(field('position-shares'), value);
      await tester.pumpAndSettle();
      expect(enabled(tester), isFalse);
      expect(find.text(L10n.t('positionInvalidInput')), findsOneWidget);
    }
    await tester.enterText(field('position-shares'), '12');
    for (final value in ['0', '-100']) {
      await tester.enterText(field('position-cost'), value);
      await tester.pumpAndSettle();
      expect(enabled(tester), isTrue);
    }
  });
  testWidgets('保存防连点，失败保留输入并允许重试', (tester) async {
    final pending = Completer<void>();
    var calls = 0;
    await tester.pumpWidget(
      host(
        sheet(
          save: (q, c) async {
            calls++;
            expect(q, 12);
            expect(c, 2340);
            await pending.future;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(field('position-shares'), '12');
    await tester.enterText(field('position-cost'), '2340');
    await tester.tap(find.byKey(const ValueKey('position-save')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('position-save')));
    await tester.pump();
    expect(calls, 1);
    expect(enabled(tester), isFalse);
    pending.completeError(
      const FileSystemException('disk full', '', OSError('disk full', 28)),
    );
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('operationStorageFull')), findsWidgets);
    expect(
      tester.widget<TextField>(field('position-cost')).controller!.text,
      '2340',
    );
    expect(enabled(tester), isTrue);
  });
  testWidgets('33语言黑白主题、窄屏大字体和横屏表单可滚动，按钮始终可见', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1;
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      for (final scenario in [
        (const Size(320, 640), 2.0, Brightness.dark, 0.0),
        (const Size(1024, 768), 2.0, Brightness.light, 0.0),
        (const Size(320, 640), 1.5, Brightness.light, 230.0),
      ]) {
        tester.view.physicalSize = scenario.$1;
        AppColors.applyBrightness(scenario.$3);
        await tester.pumpWidget(
          host(
            sheet(),
            scale: scenario.$2,
            brightness: scenario.$3,
            keyboard: scenario.$4,
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(field('position-shares'), '12');
        await tester.enterText(field('position-cost'), '2340');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$language/$scenario');
        final bounds = tester.getRect(find.byType(AppFormSheet));
        expect(bounds.width, scenario.$1.width);
        final save = tester.getRect(
          find.byKey(const ValueKey('position-save')),
        );
        expect(
          save.bottom,
          lessThanOrEqualTo(scenario.$1.height - scenario.$4),
        );
        for (final group in tester.widgetList<AppFormFieldGroup>(
          find.byType(AppFormFieldGroup),
        )) {
          final label = find.descendant(
            of: find.byWidget(group),
            matching: find.text(group.label),
          );
          expect(
            tester.getRect(find.byWidget(group.child)).top -
                tester.getRect(label.first).bottom,
            closeTo(6, .01),
          );
        }
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}
