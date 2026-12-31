import 'package:assets/utils/currency_util.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/dividend_announcement.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/widgets/dividend/dividend_amount_comparison.dart';
import 'package:assets/utils/dividend_analysis.dart';
import 'package:assets/utils/income_review.dart';
import 'package:assets/widgets/common/app_borders.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/company_action_form.dart';
import 'package:assets/widgets/dividend/dividend_announcement_sheet.dart';
import 'package:assets/widgets/stock/company_action_carousel.dart';
import 'package:assets/widgets/stock/company_action_notice.dart'
    show CompanyActionNotice;
import 'package:assets/widgets/stock/corporate_action_sheet.dart';
import 'package:assets/widgets/stock/stock_card.dart';
import 'package:assets/widgets/stock/stock_columns.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'corporate_action_test.dart' as fixture;
import 'support/core_fixtures.dart';

DividendAnnouncement announcement({
  DateTime? ex,
  DateTime? pay,
  String symbol = 'TEST',
  bool confirmed = true,
}) => DividendAnnouncement(
  symbol: symbol,
  source: 'Nasdaq',
  sourceUrl: 'https://www.nasdaq.com/',
  fetchedAt: DateTime(2026, 12, 14),
  declaredDate: confirmed ? DateTime(2026, 12, 10) : null,
  exDate: ex ?? DateTime(2026, 12, 18),
  paymentDate: pay ?? DateTime(2026, 12, 24),
  amount: .25,
  currency: 'USD',
);
void main() {
  final scheduled = DividendAnnouncement(
    symbol: 'VUG',
    source: 'Yahoo Chart',
    sourceUrl: 'https://finance.yahoo.com/',
    fetchedAt: DateTime(2026, 12, 18),
    exDate: DateTime(2026, 12, 17),
    estimatedAmount: 0.13,
    currency: 'USD',
  );
  testWidgets('冲突金额并排对照，大字体时换行，隐藏金额不泄露原值', (tester) async {
    final hidden = PrivacyService.instance.hideAmounts;
    final original = hidden.value;
    hidden.value = false;
    addTearDown(() {
      hidden.value = original;
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(410, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final row = DividendAnnouncement(
      symbol: 'TEST',
      source: 'Nasdaq',
      sourceUrl: 'https://www.nasdaq.com/',
      exDate: DateTime(2026, 12, 18),
      fetchedAt: DateTime(2026, 12, 18),
      currency: 'USD',
      description: '每股派人民币 0.27 元',
      components: const [
        (amount: .325641, currency: 'USD'),
        (amount: .27, currency: 'USD'),
      ],
    );
    const manual = DividendEstimateOverride(amount: .325, currency: 'USD');
    Finder amount(String value) =>
        find.text(CurrencyUtil.moneyFromNumericText(value, 'USD'));
    Future<void> pump(
      double scale, {
      DividendEstimateOverride? estimate,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: L10n.currentLocale,
          supportedLocales: L10n.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: AppTheme.data(
            AppColors.isDark ? Brightness.dark : Brightness.light,
          ),
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: tester.view.physicalSize,
                textScaler: TextScaler.linear(scale),
              ),
              child: DividendAnnouncementSheet(
                stock: stock(),
                row: row,
                records: const [],
                estimate: estimate,
                currency: 'USD',
                recorded: false,
                onAdjust: () {},
                onRegister: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DividendAmountComparison), findsOneWidget);
      expect(
        find.text(L10n.t('analysisAmountReview')),
        estimate == null ? findsOneWidget : findsNothing,
      );
      expect(tester.takeException(), isNull);
    }

    L10n.applyLanguage('zh');
    await pump(1);
    expect(
      tester.getCenter(amount('0.325641')).dy,
      tester.getCenter(amount('0.27')).dy,
    );
    expect(CompanyActionItem.forDividend(row, () {}).title, contains('待核对'));
    await pump(1, estimate: manual);
    expect(find.text(r'$0.325'), findsOneWidget);
    expect(find.text(L10n.t('analysisSourceAmount')), findsOneWidget);
    expect(
      CompanyActionItem.forDividend(row, () {}, estimate: manual).title,
      isNot(contains('待核对')),
    );
    hidden.value = true;
    await tester.pump();
    expect(amount('0.325641'), findsNothing);
    expect(amount('0.27'), findsNothing);
    expect(find.text(r'$0.325'), findsNothing);
    expect(find.text(row.description!), findsNothing);
    hidden.value = false;
    tester.view.physicalSize = const Size(320, 720);
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      for (final theme in Brightness.values) {
        AppColors.applyBrightness(theme);
        await pump(1.8);
        expect(
          tester.getCenter(amount('0.325641')).dy,
          lessThan(tester.getCenter(amount('0.27')).dy),
          reason: lang,
        );
      }
    }
  });
  testWidgets('公司行动缺字段逐项标橙，用户输入及本地估算仍用普通颜色', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 760);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(() => L10n.applyLanguage('zh'));
    final row = DividendAnnouncement(
      symbol: 'TEST',
      source: 'Nasdaq',
      sourceUrl: 'https://www.nasdaq.com/',
      paymentDate: DateTime(2026, 12, 23),
      fetchedAt: DateTime(2026, 12, 18),
    );
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      for (final theme in Brightness.values) {
        AppColors.applyBrightness(theme);
        final item = CompanyActionItem.forDividend(row, () {});
        expect(item.title, L10n.t('analysisNoDividendAmount'));
        expect(item.color, AppColors.warningText);
        final adjusted = theme == Brightness.light;
        await tester.pumpWidget(
          MaterialApp(
            locale: L10n.currentLocale,
            supportedLocales: L10n.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: AppTheme.data(theme),
            home: Scaffold(
              body: DividendAnnouncementSheet(
                stock: stock(),
                row: row,
                records: const [],
                estimate: adjusted
                    ? const DividendEstimateOverride(
                        amount: .325641,
                        currency: 'USD',
                      )
                    : null,
                currency: 'USD',
                recorded: false,
                onAdjust: () {},
                onRegister: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final key in [
          'analysisNoExDate',
          'analysisNoDeclaredDate',
          if (adjusted)
            'analysisNoSourceAmount'
          else
            'analysisNoDividendAmount',
        ]) {
          final label = L10n.t(key);
          expect(label, isNot(key), reason: lang);
          final field = find.text(label);
          expect(field, findsOneWidget, reason: '$lang $key');
          expect(
            tester.widget<Text>(field).style?.color,
            AppColors.warningText,
            reason: '$lang $key',
          );
        }
        expect(find.text(L10n.t('analysisNoPaymentDate')), findsNothing);
        expect(find.text(L10n.t('analysisNoCurrency')), findsNothing);
        for (final t in tester.widgetList<Text>(
          find.text(L10n.t('profitNoData')),
        )) {
          expect(t.style?.color, isNot(AppColors.warningText));
        }
        expect(tester.takeException(), isNull, reason: lang);
      }
    }
  });
  testWidgets('派息详情在所有语言窄屏显示缺失项和每个来源，税率未知时不推算税后金额', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final row = DividendAnnouncement(
      symbol: 'TEST',
      source: 'Nasdaq',
      sourceUrl: 'https://www.nasdaq.com/',
      additionalSources: const {'Yahoo Chart': 'https://finance.yahoo.com/'},
      fetchedAt: DateTime(2026, 12, 18),
      exDate: DateTime(2026, 12, 15),
      estimatedAmount: .12345678,
      currency: 'USD',
    );
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      await tester.pumpWidget(
        MaterialApp(
          locale: L10n.currentLocale,
          supportedLocales: L10n.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: AppTheme.data(Brightness.dark),
          home: Scaffold(
            body: DividendAnnouncementSheet(
              stock: stock(),
              row: row,
              records: const [],
              estimate: null,
              currency: 'USD',
              recorded: false,
              onAdjust: () {},
              onRegister: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final missing = L10n.t('profitNoData');
      expect(missing, isNot('profitNoData'));
      expect(find.text(missing), findsNWidgets(4), reason: lang);
      final noPayment = find.text(L10n.t('analysisNoPaymentDate'));
      expect(noPayment, findsOneWidget, reason: lang);
      expect(
        tester.widget<Text>(noPayment).style?.color,
        AppColors.warningText,
      );
      expect(
        find.text(L10n.t('analysisNoDeclaredDate')),
        findsOneWidget,
        reason: lang,
      );
      expect(
        find.text(L10n.t('analysisReferenceOnly')),
        findsOneWidget,
        reason: lang,
      );
      expect(
        find.text(
          "≈ ${CurrencyUtil.moneyFromNumericText('0.12345678', 'USD')}",
        ),
        findsOneWidget,
      );
      expect(find.text('Nasdaq · Yahoo Chart'), findsOneWidget);
      final button = find.text(L10n.t('analysisViewSource'));
      expect(button, findsOneWidget, reason: lang);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      final trigger = tester.getRect(
        find.ancestor(of: button, matching: find.bySubtype<TextButton>()),
      );
      final footer = tester.getRect(
        find.byKey(const ValueKey('form-feedback-actions')),
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      for (final key in row.sources.keys) {
        expect(find.text(key), findsOneWidget, reason: lang);
      }
      final options = find.byType(PopupMenuItem<String>);
      final menu = tester.getRect(
        find
            .ancestor(of: options.first, matching: find.byType(IntrinsicWidth))
            .first,
      );
      expect(menu.bottom, closeTo(trigger.top - 4, .01), reason: lang);
      expect(menu.overlaps(footer), isFalse, reason: lang);
      // 按实际文字宽度核对，不能把 Expanded 分到的空白也算进来。
      final widest = tester
          .renderObject<RenderBox>(find.text('Yahoo Chart'))
          .getMaxIntrinsicWidth(double.infinity);
      final option = tester.getRect(options.last);
      expect(
        option.width,
        closeTo(widest.ceilToDouble() + 12 * 2 + 8 + 16, .01),
        reason: lang,
      );
      final icon = tester.getRect(
        find.descendant(
          of: options.last,
          matching: find.byIcon(Icons.open_in_new),
        ),
      );
      final label = tester.getRect(find.text('Yahoo Chart'));
      final rtl =
          Directionality.of(tester.element(options.last)) == TextDirection.rtl;
      expect(
        rtl ? label.left - icon.right : icon.left - label.right,
        closeTo(8, .01),
        reason: lang,
      );
      expect(
        rtl ? icon.left - option.left : option.right - icon.right,
        closeTo(12, .01),
        reason: lang,
      );
      await tester.tapAt(const Offset(1, 1));
      await tester.pumpAndSettle();
      expect(find.text('Yahoo Chart'), findsNothing);
      expect(tester.takeException(), isNull, reason: lang);
    }
  });
  test('股票提醒单独回退日期，不把公告或登记计入收益日历', () {
    L10n.applyLanguage('zh');
    final now = DateTime(2026, 12, 18);
    final dates = [
      DateTime(2026, 12, 28),
      DateTime(2026, 12, 21),
      now,
      DateTime(2026, 12, 22),
    ];
    final labels = ['派息日', '除息日', '公告日', '股权登记日'];
    final events = [
      for (var i = 0; i <= 4; i++)
        DividendAnnouncement(
          symbol: 'TEST',
          source: 'Nasdaq',
          sourceUrl: 'https://www.nasdaq.com/',
          fetchedAt: now,
          paymentDate: i == 0 ? dates[0] : null,
          exDate: i <= 1 ? dates[1] : null,
          declaredDate: i <= 2 ? dates[2] : null,
          recordDate: i <= 3 ? dates[3] : null,
        ),
    ];
    for (var i = 0; i < 4; i++) {
      final item = CompanyActionItem.forDividend(events[i], () {});
      expect(item.date, dates[i]);
      expect(item.subtitle, startsWith(labels[i]));
      expect(item.subtitle, isNot(contains(L10n.t('analysisReferenceOnly'))));
      expect(item.compactDividend, isTrue);
      if (i >= 2) expect(events[i].calendarDate, isNull);
    }
    expect(
      stockDividendActions(stock(), [], [], events.skip(1).toList(), now: now),
      [events[2], events[1], events[3]],
    );
  });
  testWidgets('ETF 估算显示近似金额，登记时预填参考单价', (tester) async {
    L10n.applyLanguage('zh');
    double? registered;
    final sheet = DividendAnnouncementSheet(
      stock: stock(symbol: 'VUG'),
      row: scheduled,
      records: [trade()],
      estimate: const DividendEstimateOverride(shares: 10, taxRate: 0.1),
      currency: 'USD',
      recorded: false,
      onAdjust: () {},
      onRegister: (record) => registered = record.amount,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.dark),
        home: Scaffold(body: sheet),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(r'≈ $0.13'), findsOneWidget);
    expect(find.text(L10n.t('analysisReferenceOnly')), findsOneWidget);
    expect(find.text(L10n.t('analysisReferenceHelp')), findsOneWidget);
    await tester
        .widget<CompanyActionForm>(find.byType(CompanyActionForm))
        .onConfirm();
    expect(registered, .13);
  });
  test('核对按日历日跨年，保留参考金额并跳过未来公告，无派息日不能用其他日期算逾期', () {
    final now = DateTime(2027, 1, 1, 9);
    final yesterday = DateTime(2026, 12, 31, 23, 59);
    DividendAnnouncement event({
      DateTime? pay,
      DateTime? ex,
      DateTime? declared,
      double? estimate,
    }) => DividendAnnouncement(
      symbol: 'TEST',
      source: 'fixture',
      sourceUrl: '',
      fetchedAt: now,
      paymentDate: pay,
      exDate: ex,
      declaredDate: declared,
      estimatedAmount: estimate,
      currency: 'USD',
    );
    bool due(DividendAnnouncement row) =>
        IncomeRange.initial.includesPastDividend(row, now);
    expect(due(event(pay: yesterday)), isTrue);
    expect(due(event(pay: DateTime(2026, 12, 2))), isTrue);
    expect(due(event(pay: DateTime(2026, 12, 1, 23))), isFalse);
    expect(due(event(pay: DateTime(2027, 1, 1))), isFalse);
    final reference = event(
      pay: yesterday,
      declared: DateTime(2026, 12, 25),
      estimate: 1,
    );
    expect(due(reference), isTrue);
    expect(reference.announcementConfirmed, isFalse);
    expect(DividendProjection(reference, null).registerAmount, isNull);
    expect(stockDividendActions(stock(), [], [], [reference], now: now), [
      reference,
    ]);
    expect(
      CompanyActionItem.forDividend(reference, () {}, review: true).title,
      contains('≈'),
    );
    expect(due(event(pay: yesterday, declared: DateTime(2027, 1, 2))), isFalse);
    expect(due(event(ex: yesterday)), isFalse);
    expect(IncomeRange.needsPaymentDate(event(ex: yesterday), now), isTrue);
    expect(
      IncomeRange.needsPaymentDate(event(ex: yesterday, estimate: 1), now),
      isTrue,
    );
    expect(IncomeRange.needsPaymentDate(event(ex: now), now), isFalse);
    expect(IncomeRange.needsPaymentDate(event(), now), isFalse);
  });
  test('同股两账户各自核对过去 30 天的派息，登记和校正互不影响', () {
    final now = DateTime(2026, 12, 18, 14);
    DateTime ago(int days) => DateTime(now.year, now.month, now.day - days);
    DividendAnnouncement event(int days, {bool confirmed = true}) =>
        DividendAnnouncement(
          symbol: 'TEST',
          source: 'fixture',
          sourceUrl: '',
          fetchedAt: now,
          declaredDate: confirmed ? ago(days + 10) : null,
          exDate: ago(days + 4),
          paymentDate: ago(days),
          amount: 0.25,
          currency: 'USD',
        );
    final a = stock().copyWith(institutionId: 'FUTU');
    final b = stock().openIn('IBKR');
    final recent = event(30), today = event(0), next = event(-1);
    final events = [recent, recent, event(31), event(-90), today, next];
    final missingDeclaration = event(1, confirmed: false);
    final last = event(-89);
    expect(
      stockDividendActions(a, [], [], [last, missingDeclaration], now: now),
      [missingDeclaration, last],
    );
    for (final days in [-90, -89, 0, 30, 31]) {
      expect(stockSplitInWindow(ago(days), now), days >= -89 && days <= 30);
    }
    final paid = DividendRecord(
      date: recent.paymentDate!,
      shares: 10,
      amount: 0.25,
      currency: 'USD',
      taxRate: 0,
      announcementId: recent.id,
    );
    final estimates = {
      recent.estimateKey(b.positionId): const DividendEstimateOverride(
        shares: 0,
      ),
    };
    for (final position in [a, b]) {
      expect(stockDividendActions(position, [trade()], [], events, now: now), [
        recent,
        today,
        next,
      ]);
    }
    expect(stockDividendActions(a, [trade()], [paid], events, now: now), [
      today,
      next,
    ]);
    expect(stockDividendActions(b, [trade()], [], events, now: now), [
      recent,
      today,
      next,
    ]);
    expect(
      stockDividendActions(
        a,
        [trade()],
        [],
        events,
        now: now,
        estimates: estimates,
      ),
      [recent, today, next],
    );
    expect(
      stockDividendActions(
        b,
        [trade()],
        [],
        events,
        now: now,
        estimates: estimates,
      ),
      [today, next],
    );
    expect(stockDividendActions(a, [], [], [recent], now: now), [recent]);
    final late = trade().copyWith(date: ago(1));
    expect(stockDividendActions(a, [late], [], [recent], now: now), isEmpty);
    expect(
      stockDividendActions(
        a,
        [late],
        [],
        [recent],
        now: now,
        estimates: {
          recent.estimateKey(a.positionId): const DividendEstimateOverride(
            shares: 5,
          ),
        },
      ),
      [recent],
    );
  });
  test('股票卡片不显示更早的历史、已登记及确认无权益的派息', () {
    final row = announcement();
    final old = announcement(
      ex: DateTime(2026, 11, 1),
      pay: DateTime(2026, 11, 13),
    );
    expect(
      stockDividendActions(
        stock(),
        [trade()],
        [],
        [row, row, old],
        now: DateTime(2026, 12, 14),
      ),
      [row],
    );
    expect(
      stockDividendActions(
        stock(),
        [trade()],
        [],
        [announcement(symbol: 'OTHER')],
        now: DateTime(2026, 12, 14),
      ),
      isEmpty,
    );
    final recorded = DividendRecord(
      date: row.paymentDate!,
      amount: .25,
      shares: 10,
      taxRate: 0,
      currency: 'USD',
      announcementId: row.id,
    );
    expect(
      stockDividendActions(stock(), [trade()], [recorded], [
        row,
      ], now: DateTime(2026, 12, 14)),
      isEmpty,
    );
    final afterEx = trade().copyWith(date: DateTime(2026, 12, 20));
    expect(
      stockDividendActions(
        stock(),
        [afterEx],
        [],
        [row],
        now: DateTime(2026, 12, 21),
      ),
      isEmpty,
    );
    expect(
      stockDividendActions(stock(), [], [], [row], now: DateTime(2026, 12, 14)),
      [row],
    );
  });
  testWidgets('开启减少动态效果后轻点分页圆点立即切换公司行动', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: CompanyActionCarousel(
              items: [
                CompanyActionItem.forSplit(fixture.event(), () {}),
                CompanyActionItem.forDividend(announcement(), () {}),
              ],
            ),
          ),
        ),
      ),
    );
    final page = tester.widget<PageView>(find.byType(PageView)).controller!;
    expect(page.page, 0);
    final dot = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.value == '2/2',
    );
    await tester.tap(dot);
    await tester.pump();
    expect(page.page, 1);
    expect(page.position.isScrollingNotifier.value, isFalse);
  });

  testWidgets(
    'single slot swipes without expanding stock; retains page and hides dots for one/zero events',
    (tester) async {
      L10n.applyLanguage('zh');
      AppColors.applyBrightness(Brightness.light);
      var tapped = '';
      var expands = 0;
      final a = CompanyActionItem.forSplit(
        fixture.event(),
        () => tapped = 'split',
      );
      final b = CompanyActionItem.forDividend(
        announcement(),
        () => tapped = 'dividend',
      );
      expect(b.title, endsWith(r'$0.25'));
      Future<void> show(
        List<CompanyActionItem> items, {
        bool expanded = false,
      }) => tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: StockCard(
                stock: stock(),
                isExpanded: expanded,
                onExpandTap: () => expands++,
                onRecordTap: (_) {},
                onAdd: () {},
                onReduce: () {},
                onDividend: () {},
                onMoreTap: (_) {},
                companyActions: items,
              ),
            ),
          ),
        ),
      );
      await show([a, b]);
      Rect firstDot() => tester.getRect(
        find.descendant(
          of: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.value == '1/2',
          ),
          matching: find.byType(AnimatedContainer),
        ),
      );
      expect(
        firstDot().top - tester.getBottomLeft(find.byType(PageView)).dy,
        8,
      );
      expect(
        tester.getBottomLeft(find.byType(StockCard)).dy -
            AppBorders.width -
            firstDot().bottom,
        8,
      );
      final height = tester.getSize(find.byType(StockCard)).height;
      expect(find.byType(PageView), findsOneWidget);
      await tester.drag(find.byType(PageView), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(find.text(b.title)).dy,
        closeTo(tester.getCenter(find.text(b.subtitle)).dy, 1),
      );
      await tester.tap(find.text(b.title));
      expect(tapped, 'dividend');
      expect(expands, 0);
      expect(tester.getSize(find.byType(StockCard)).height, height);
      await show([b, a]);
      await tester.pumpAndSettle();
      expect(
        tester.widget<PageView>(find.byType(PageView)).controller!.page,
        0,
      );
      await tester.tap(find.text(b.title));
      expect(tapped, 'dividend');
      await show([b]);
      await tester.pumpAndSettle();
      expect(find.byType(AnimatedContainer), findsOneWidget);
      final singleNotice = tester.getRect(find.byType(CompanyActionNotice));
      expect(
        singleNotice.top - tester.getBottomLeft(find.byType(StockColumns)).dy,
        4,
      );
      expect(
        tester.getBottomLeft(find.byType(StockCard)).dy -
            AppBorders.width -
            singleNotice.bottom,
        4,
      );
      await show([]);
      await tester.pumpAndSettle();
      expect(find.byType(PageView), findsNothing);
      for (final items in [
        <CompanyActionItem>[],
        [a],
        [a, b],
      ]) {
        await show(items, expanded: true);
        await tester.pumpAndSettle();
        final bottom = tester
            .getBottomLeft(find.byType(CompanyActionCarousel))
            .dy;
        final top = tester.getTopLeft(find.byType(StockDetails)).dy;
        expect(
          top - (items.length > 1 ? firstDot().bottom : bottom),
          items.length == 1 ? 4 : 8,
        );
      }
    },
  );
  testWidgets('派息按可用宽度换行，单条和横滑都保留字号、日期与点击区域', (tester) async {
    L10n.applyLanguage('zh');
    var taps = 0;
    final item = CompanyActionItem.forDividend(announcement(), () => taps++);
    final other = CompanyActionItem.forDividend(scheduled, () {});
    for (final items in [
      [item],
      [item, other],
    ]) {
      for (final (width, scale, stack) in [
        (400.0, 1.0, false),
        (280.0, 1.8, true),
        (720.0, 1.8, false),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(Brightness.light),
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: SizedBox(
                  width: width,
                  child: CompanyActionCarousel(items: items),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final title = find.textContaining(r'$0.25');
        final date = find.text(item.subtitle);
        expect(
          find.ancestor(of: title, matching: find.byType(FittedBox)),
          findsNothing,
        );
        expect(tester.getSize(title).height, greaterThanOrEqualTo(11 * scale));
        if (stack) {
          expect(
            tester.getTopLeft(date).dy,
            greaterThan(tester.getBottomLeft(title).dy),
          );
          expect(
            tester.getTopLeft(date).dx,
            closeTo(tester.getTopLeft(title).dx, 1),
          );
        } else {
          expect(
            tester.getCenter(date).dy,
            closeTo(tester.getCenter(title).dy, 1),
          );
        }
        final before = taps;
        await tester.tap(date);
        await tester.pumpAndSettle();
        expect(taps, before + 1);
        expect(tester.takeException(), isNull);
      }
    }
  });
  testWidgets(
    'All languages and themes: all slides keep one height at small large-text and tablet widths',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final lang in L10n.languages.keys) {
        L10n.applyLanguage(lang);
        for (final brightness in Brightness.values) {
          AppColors.applyBrightness(brightness);
          for (final width in [320.0, 1024.0]) {
            tester.view.physicalSize = Size(width, 900);
            final items = [
              CompanyActionItem.forSplit(fixture.event(), () {}),
              CompanyActionItem.forDividend(announcement(), () {}),
              CompanyActionItem.forDividend(scheduled, () {}),
              CompanyActionItem.forDividend(
                announcement(confirmed: false, ex: DateTime(2027, 1, 4)),
                () {},
              ),
            ];
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.data(brightness),
                locale: L10n.currentLocale,
                supportedLocales: L10n.supportedLocales,
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(1.8)),
                  child: child!,
                ),
                home: Scaffold(
                  body: Padding(
                    padding: const EdgeInsets.all(16),
                    child: CompanyActionCarousel(
                      key: ValueKey((lang, brightness, width)),
                      items: items,
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final size = tester.getSize(find.byType(CompanyActionCarousel));
            await tester.drag(
              find.byType(PageView),
              Offset(L10n.isRtl ? width * .8 : -width * .8, 0),
            );
            await tester.pumpAndSettle();
            expect(tester.getSize(find.byType(CompanyActionCarousel)), size);
            await tester.drag(
              find.byType(PageView),
              Offset(L10n.isRtl ? width * .8 : -width * .8, 0),
            );
            await tester.pumpAndSettle();
            expect(tester.getSize(find.byType(CompanyActionCarousel)), size);
            expect(
              find.textContaining(L10n.t('analysisReferenceOnly')),
              findsNothing,
            );
            final title = tester.getRect(
              find.textContaining(CurrencyUtil.formatMoney(.13, 'USD')),
            );
            final date = tester.getRect(find.text(items[2].subtitle));
            expect(title.overlaps(date), isFalse, reason: lang);
            expect(
              tester.getRect(find.byType(PageView)).bottom,
              greaterThanOrEqualTo(date.bottom),
              reason: lang,
            );
            expect(
              tester.takeException(),
              isNull,
              reason: '$lang $brightness $width',
            );
          }
        }
      }
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'split and dividend details use the same header, rows, panel and action form',
    (tester) async {
      L10n.applyLanguage('zh');
      AppColors.applyBrightness(Brightness.dark);
      for (final sheet in [
        CorporateActionSheet(
          stock: stock(),
          records: [trade()],
          event: fixture.event(),
          onResolve: (_) async {},
        ),
        DividendAnnouncementSheet(
          stock: stock(),
          row: announcement(),
          records: [trade()],
          estimate: const DividendEstimateOverride(shares: 10, taxRate: .1),
          currency: 'USD',
          recorded: false,
          onAdjust: () {},
          onRegister: (_) {},
        ),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(Brightness.dark),
            home: Scaffold(body: sheet),
          ),
        );
        await tester.pumpAndSettle();
        if (sheet is DividendAnnouncementSheet) {
          expect(find.text(r'$0.25'), findsOneWidget);
        }
        expect(find.byType(CompanyActionForm), findsOneWidget);
        expect(find.byType(CompanyActionPanel), findsWidgets);
        expect(find.byType(CompanyActionRow), findsWidgets);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
