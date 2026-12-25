import 'package:assets/widgets/common/form_sheet.dart';

import 'support/material_finders.dart';

import 'package:assets/config/stock_config.dart';

import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/models/dividend_announcement.dart';
import 'package:assets/services/demo/demo_portfolio.dart';
import 'package:assets/services/demo/demo_sources.dart';
import 'package:assets/services/first_use.dart';
import 'package:assets/services/pro_service.dart';
import 'package:assets/utils/dividend_analysis.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/section_title.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/currency_selector.dart';
import 'package:assets/widgets/usage_guide.dart';
import 'package:assets/widgets/stock/company_action_notice.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => L10n.applyLanguage('zh'));
  test('First use is local, once only, and never inferred from an empty position list', () async {
    for (final existing in [true, false]) {
      final dir = Directory.systemTemp.createTempSync('guide-test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final docs = Directory('${dir.path}/docs')..createSync();
      if (existing) {
        File('${docs.path}/settings.json').writeAsStringSync('{}');
      }
      expect(await FirstUse.claim(documents: docs, support: dir), !existing);
      expect(await FirstUse.claim(documents: docs, support: dir), false);
    }
  });
  test('Practice data is per route and uses normal announcements, ledger and receipt rules', () async {
    final now = DateTime.now();
    final pro = ProService.instance.isPro;
    final demo = DemoPortfolio(now, seed: 42);
    final next = DemoPortfolio(now, seed: 42);
    final service = DemoDividends(demo.market);
    addTearDown(service.dispose);
    final snapshot = await demo.loadStockSnapshot();
    final holding = snapshot.stocks.first;
    final records = snapshot.operations[holding.symbol]!;
    final announcements = (await service.fetch(holding)).announcements;
    final row = stockDividendActions(
      holding,
      records,
      [],
      announcements,
    ).single;
    final item = CompanyActionItem.forDividend(row, () {});
    expect(item.title, contains('每股派息金额'));
    expect(item.subtitle, contains('派息日'));
    final receipt = DividendRecord(
      date: now,
      amount: row.amount!,
      shares: holding.shares,
      currency: 'USD',
      announcementId: row.id,
    );
    final updated = await demo.saveDividendRecords({
      ...snapshot.dividends,
      holding.symbol: [receipt, ...snapshot.dividends[holding.symbol]!],
    }, base: snapshot);
    expect(
      stockDividendActions(
        holding,
        records,
        updated.dividends[holding.symbol]!,
        announcements,
      ),
      isEmpty,
    );
    expect(updated.closed, snapshot.closed);
    expect(
      (await next.loadStockSnapshot()).dividends[holding.symbol]!.length,
      5,
    );
    await demo.saveOperationRecords({
      ...updated.operations,
      holding.symbol: [
        ...records,
        OperationRecord(
          date: now,
          type: StockConfig.opBuyType,
          amount: 180,
          shares: 3,
          description: '',
          action: TradeAction.add,
        ),
      ],
    }, base: updated);
    expect(
      (await demo.loadStockSnapshot()).stocks.first.shares,
      holding.shares + 3,
    );
    expect(
      (await next.loadStockSnapshot()).stocks.first.shares,
      holding.shares,
    );
    demo.estimates[row.id] = const DividendEstimateOverride(
      shares: 4,
      taxRate: .1,
    );
    expect(next.estimates, isEmpty);
    final assets = await demo.loadAssets();
    final initial = (assets.first as CashAccount).balance;
    (assets.first as CashAccount).balance = 55;
    await demo.saveAssets(assets);
    final activity = await demo.loadAssetActivity();
    expect(activity.last.before?['balance'], initial);
    await demo.annotateAssetActivity(activity.last.id, 'practice');
    expect((await demo.loadAssetActivity()).last.note, 'practice');
    await demo.saveAssets([]);
    expect(await demo.loadAssets(), isEmpty);
    expect(await next.loadAssets(), hasLength(assets.length));
    expect((await next.loadAssetActivity()).every((r) => r.note.isEmpty), true);
    await demo.crypto.refresh();
    expect(demo.crypto.storageError, isNull);
    expect(demo.crypto.errors, isEmpty);
    expect(demo.crypto.totalUsd.toDouble(), greaterThan(0));
    expect(ProService.instance.isPro, pro);
    demo.crypto.dispose();
  });
  testWidgets('Localized guide and demo exit stay reachable with large text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.view.display.size = tester.view.physicalSize;
    addTearDown(tester.view.display.resetSize);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(() => L10n.applyLanguage('zh'));
    for (final (index, locale) in L10n.languages.keys.indexed) {
      L10n.applyLanguage(locale);
      final brightness = Brightness.values[index % 2];
      AppColors.applyBrightness(brightness);
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(locale),
          locale: L10n.currentLocale,
          supportedLocales: L10n.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: AppTheme.data(brightness),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Column(
                children: [
                  AnimatedHomeHeader(
                    currency: 'USD',
                    onSelectCurrency: (_) {},
                    page: 0,
                    analysisTitle: L10n.t('analysisTitle'),
                    stockTitle: L10n.t('tabStock'),
                    cryptoTitle: L10n.t('cryptoTitle'),
                    assetTitle: L10n.t('tabAsset'),
                    onBackup: () {},
                    onSettings: () {},
                    onPrivacy: () {},
                    onExitDemo: () => showUsageGuide(ctx, 'USD', first: true),
                  ),
                  const Expanded(child: SizedBox()),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(findTooltip(L10n.t('demoExit')));
      await tester.pumpAndSettle();
      expect(
        find.text(L10n.t('guideSkip')).hitTestable(),
        findsOneWidget,
        reason: locale,
      );
      await tester.tap(find.text(L10n.t('guideSkip')));
      await tester.pumpAndSettle();
    }
  });
  for (final size in [const Size(320, 568), const Size(1180, 820)]) {
    testWidgets(
      'Guide supports large text, skip and adaptive sheet width at $size',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        tester.view.display.size = tester.view.physicalSize;
        addTearDown(tester.view.display.resetSize);
        tester.platformDispatcher.textScaleFactorTestValue = 1.8;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        GuideChoice? choice;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(Brightness.light),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    choice = await showUsageGuide(context, 'USD', first: true);
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        final tablet = size.shortestSide >= 600;
        final modal = tablet
            ? find.byType(AppSheetDialog)
            : find.byType(BottomSheet);
        expect(tester.getSize(modal).width, tablet ? 560 : size.width);
        expect(find.byType(CurrencySelectorButton), findsOneWidget);
        await tester.tap(find.text('跳过'));
        await tester.pumpAndSettle();
        expect(choice, isNull);
        expect(find.text('跳过'), findsNothing);
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('演示组合'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('演示组合'));
        await tester.pumpAndSettle();
        expect(choice?.action, GuideAction.demo);
      },
    );
  }
}
