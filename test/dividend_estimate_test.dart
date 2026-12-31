import 'package:assets/utils/currency_util.dart';

import 'dart:convert';
import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/dividend_announcement.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/utils/dividend_analysis.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/company_action_form.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:assets/widgets/dividend/dividend_announcement_sheet.dart';
import 'package:assets/widgets/dividend/dividend_estimate_sheet.dart';
import 'package:assets/widgets/dividend/dividend_amount_comparison.dart';
import 'package:assets/widgets/stock/company_action_carousel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

Finder selectedAmounts() => find.descendant(
  of: find.byType(DividendAmountComparison),
  matching: find.byWidgetPredicate(
    (w) => w is Semantics && w.properties.selected == true,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storage;
  setUpAll(() async {
    storage = await initializeTestStorage();
    await SettingsService.setSyncSettings(false);
  });
  tearDownAll(() => storage.deleteSync(recursive: true));
  tearDown(() => L10n.applyLanguage('zh'));
  final row = DividendAnnouncement(
    symbol: 'TEST',
    source: 'Nasdaq',
    sourceUrl: 'https://www.nasdaq.com/',
    fetchedAt: DateTime(2026, 12, 18),
    exDate: DateTime(2026, 12, 18),
    paymentDate: DateTime(2026, 12, 23),
    declaredDate: DateTime(2026, 12, 17),
    amount: .325641,
    currency: 'USD',
  );
  const manual = DividendEstimateOverride(
    amount: 0.123456789123,
    currency: 'USD',
  );
  DividendAnnouncement variant(Map<String, dynamic> changes) =>
      DividendAnnouncement.fromJson({...row.toJson(), ...changes});
  test('旧格式兼容、按期保存、原币锁定，补齐除息日后可恢复且不影响其他期', () async {
    final legacy = DividendEstimateOverride.fromJson({
      'shares': 10.25,
      'taxRate': .07,
    });
    expect(legacy.amount, isNull);
    expect(legacy.toJson(), {'shares': 10.25, 'taxRate': .07});
    for (final invalid in [
      {'amount': -1, 'currency': 'USD'},
      {'amount': 1.0},
      {'amount': .3, 'currency': '?'},
      {'taxRate': 1.3},
    ]) {
      expect(
        () => DividendEstimateOverride.fromJson(invalid),
        throwsFormatException,
      );
    }
    final before = jsonEncode(row.toJson());
    final payOnly = variant({'exDate': null});
    await SettingsService.setDividendEstimate(payOnly.id, manual);
    await SettingsService.setDividendEstimate('another', legacy);
    final values = await SettingsService.getDividendEstimates();
    final saved = row.estimateIn(values);
    expect(saved?.amount, manual.amount);
    final updated = variant({'amount': .99, 'currency': 'HKD'});
    final view = DividendProjection(updated, updated.estimateIn(values));
    expect(view.currency, 'USD');
    expect(view.registerAmount, .123456789123);
    expect(view.gross(10), 1.23456789123);
    expect(view.net(10), isNull);
    expect(view.perShareText(), r'$0.123456789123');
    expect(dividendReferenceShares(stock(), [trade()], row, saved), 10);
    expect(dividendReferenceShares(stock(), [], row, saved), isNull);
    expect(jsonEncode(row.toJson()), before);
    expect(
      CompanyActionItem.forDividend(row, () {}, estimate: saved).title,
      endsWith(r'$0.123456789123'),
    );
    await SettingsService.setDividendEstimate(
      row.id,
      const DividendEstimateOverride(),
      previousId: row.paymentId,
    );
    final reverted = await SettingsService.getDividendEstimates();
    expect(reverted.keys, ['another']);
    expect(
      DividendProjection(updated, updated.estimateIn(reverted)).amount,
      .99,
    );
    expect(reverted['another']!.taxRate, .07);
  });
  Widget host(Widget child, {Brightness theme = Brightness.dark}) =>
      MaterialApp(
        locale: L10n.currentLocale,
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: AppTheme.data(theme),
        home: Scaffold(body: child),
      );
  Finder field(String key) => find.descendant(
    of: find.byKey(ValueKey('estimate-$key')),
    matching: find.byType(TextField),
  );
  AppSheetForm form(WidgetTester t) =>
      t.widget<AppSheetForm>(find.byType(AppSheetForm));
  final multiple = variant({
    'currency': null,
    'amount': null,
    'components': [
      {'currency': 'USD', 'amount': .123456789123},
      {'currency': 'HKD', 'amount': .123456789123},
    ],
  });
  testWidgets('多个金额按原币和完整精度填入，切换与编辑不保存，确认保留股数和税率', (t) async {
    final hidden = PrivacyService.instance.hideAmounts;
    final previous = hidden.value;
    addTearDown(() => hidden.value = previous);
    hidden.value = true;
    DividendEstimateOverride? saved;
    await t.pumpWidget(
      host(
        DividendEstimateSheet(
          row: multiple,
          stockCurrency: 'CNY',
          referenceShares: 10,
          initial: const DividendEstimateOverride(shares: 12.34, taxRate: .075),
          onSave: (value) async {
            saved = value;
          },
        ),
      ),
    );
    await t.pumpAndSettle();
    String text(String name) =>
        t.widget<TextField>(field(name)).controller!.text;
    expect(find.textContaining('0.123456789123'), findsNothing);
    expect(find.text(L10n.t('analysisTapToFill')), findsNothing);
    expect(text('amount'), isEmpty);
    expect(form(t).confirmEnabled, isFalse);
    hidden.value = false;
    await t.pumpAndSettle();
    for (final code in ['HKD', 'USD']) {
      final label = find.text('$code 0.123456789123');
      final before = t.getRect(label);
      await t.tap(label);
      await t.pumpAndSettle();
      expect(t.getRect(label), before);
      expect(find.byIcon(Icons.check_rounded), findsNothing);
      expect(text('amount'), '0.123456789123');
      expect(
        find.text("${L10n.t('dividendAmountLabel')} ($code)"),
        findsOneWidget,
      );
      expect(selectedAmounts(), findsOneWidget);
      expect(form(t).confirmEnabled, isTrue);
      expect(saved, isNull);
    }
    await t.enterText(field('amount'), '0.23456789123');
    await t.pumpAndSettle();
    expect(selectedAmounts(), findsNothing);
    await t.tap(find.text(L10n.t('analysisRestoreSource')));
    await t.pumpAndSettle();
    expect(text('amount'), isEmpty);
    expect(form(t).confirmEnabled, isFalse);
    await t.tap(find.text('HKD 0.123456789123'));
    await t.pumpAndSettle();
    expect(saved, isNull);
    await form(t).onConfirm();
    expect(saved!.amount, .123456789123);
    expect(saved!.currency, 'HKD');
    expect(saved!.shares, 12.34);
    expect(saved!.taxRate, .075);
    expect(multiple.amount, isNull);
    expect(multiple.announcementConfirmed, isTrue);
  });

  testWidgets('单价单独补填或校正，拒绝静默截断，恢复单价保留股数和税率', (t) async {
    L10n.applyLanguage('zh');
    DividendEstimateOverride? saved;
    Future<void> show(
      DividendAnnouncement event,
      DividendEstimateOverride? initial,
    ) async {
      await t.pumpWidget(
        host(
          DividendEstimateSheet(
            key: UniqueKey(),
            row: event,
            stockCurrency: 'USD',
            referenceShares: 10,
            initial: initial,
            onSave: (value) async {
              saved = value;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(form(t).confirmEnabled, isFalse);
    }

    await show(row, null);
    expect(t.widget<TextField>(field('amount')).controller!.text, '0.325641');
    for (final value in ['0', '0.123456789123456789123456']) {
      await t.enterText(field('amount'), value);
      await t.pump();
      expect(form(t).confirmEnabled, isFalse);
    }
    await t.enterText(field('amount'), '0.123456789123');
    await t.pump();
    expect(form(t).confirmEnabled, isTrue);
    await form(t).onConfirm();
    expect(saved!.toJson(), manual.toJson());
    await show(
      row,
      const DividendEstimateOverride(
        amount: .123456789123,
        currency: 'USD',
        shares: 12.34,
        taxRate: .075,
      ),
    );
    await t.tap(find.text(L10n.t('analysisRestoreSource')));
    await t.pumpAndSettle();
    expect(form(t).confirmEnabled, isTrue);
    expect(t.widget<TextField>(field('amount')).controller!.text, '0.325641');
    await form(t).onConfirm();
    expect(saved!.toJson(), {'shares': 12.34, 'taxRate': .075});
    await show(variant({'amount': null, 'currency': null}), null);
    await t.enterText(field('amount'), '０.０００００００１２３');
    await t.pump();
    expect(form(t).confirmEnabled, isTrue);
    await form(t).onConfirm();
    expect(saved!.amount, .0000000123);
    expect(saved!.currency, 'USD');
  });
  testWidgets('参考单价只预填草稿，手动单价优先，实际到账记录不变', (t) async {
    final approx = variant({
      'amount': null,
      'estimatedAmount': .123,
      'declaredDate': null,
    });
    DividendRecord? prefill;
    for (final override in [manual, null]) {
      final view = DividendProjection(approx, override);
      expect(view.approximate, override == null);
      expect(approx.announcementConfirmed, isFalse);
      await t.pumpWidget(
        host(
          DividendAnnouncementSheet(
            stock: stock(),
            row: approx,
            records: [trade()],
            estimate: override,
            currency: 'CNY',
            recorded: false,
            onAdjust: () {},
            onRegister: (r) => prefill = r,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(
        find.textContaining(L10n.t('analysisManuallyAdjusted')),
        override == null ? findsNothing : findsOneWidget,
      );
      await t
          .widget<CompanyActionForm>(find.byType(CompanyActionForm))
          .onConfirm();
      expect(prefill!.amount, override?.amount ?? .123);
      expect(
        (prefill as DividendRegistrationDraft).approximate,
        override == null,
      );
      expect(prefill!.shares, 10);
      expect(prefill!.currency, 'USD');
      expect(prefill!.receivedAmount, isNull);
      expect(prefill!.announcementId, approx.id);
    }
    const v = DividendEstimateOverride(
      amount: .123456789123,
      currency: 'USD',
      taxRate: .1,
    );
    expect(DividendProjection(approx, v).net(10), 1.111111102107);
  });
  testWidgets('所有语言的校正、来源对照与股票卡片适配窄屏大字', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 760);
    t.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      for (final k in [
        'analysisNoDeclaredDate',
        'analysisReferenceOnly',
        'analysisAmountReview',
        'analysisTapToFill',
        'analysisManuallyAdjusted',
        'analysisSourceAmount',
        'analysisRestoreSource',
      ]) {
        expect(L10n.t(k), isNot(k), reason: lang);
      }
      for (final theme in Brightness.values) {
        AppColors.applyBrightness(theme);
        final item = CompanyActionItem.forDividend(
          row,
          () {},
          estimate: manual,
        );
        await t.pumpWidget(
          host(
            DividendEstimateSheet(
              key: UniqueKey(),
              row: multiple,
              stockCurrency: 'USD',
              referenceShares: 10,
              initial: manual,
              onSave: (_) async {},
            ),
            theme: theme,
          ),
        );
        await t.pumpAndSettle();
        expect(find.text(L10n.t('analysisRestoreSource')), findsOneWidget);
        expect(find.text(L10n.t('analysisTapToFill')), findsOneWidget);
        expect(selectedAmounts(), findsOneWidget);
        expect(t.takeException(), isNull, reason: lang);
        await t.pumpWidget(
          host(CompanyActionCarousel(items: [item]), theme: theme),
        );
        await t.pumpAndSettle();
        expect(
          t.getTopLeft(find.text(item.subtitle)).dy,
          greaterThan(
            t
                .getBottomLeft(
                  find.textContaining(
                    CurrencyUtil.moneyFromNumericText('0.123456789123', 'USD'),
                  ),
                )
                .dy,
          ),
          reason: lang,
        );
        expect(t.takeException(), isNull, reason: lang);
        await t.pumpWidget(
          host(
            DividendAnnouncementSheet(
              stock: stock(),
              row: row,
              records: [trade()],
              estimate: manual,
              currency: 'USD',
              recorded: false,
              onAdjust: () {},
              onRegister: (_) {},
            ),
            theme: theme,
          ),
        );
        await t.pumpAndSettle();
        expect(find.text(L10n.t('analysisSourceAmount')), findsOneWidget);
        expect(t.takeException(), isNull, reason: lang);
      }
    }
  });
}
