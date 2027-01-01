import 'package:assets/widgets/common/data_load_status.dart';
import 'package:assets/l10n/hong_kong_dates.dart';
import 'package:assets/utils/market_util.dart';
import 'package:assets/widgets/asset/institution_picker.dart';
import 'package:assets/widgets/analysis/stock_income_details.dart';
import 'package:assets/widgets/analysis/monthly_income_review_card.dart';
import 'package:assets/widgets/analysis/annual_dividend_card.dart';
import 'package:assets/widgets/dividend/global_dividend_page.dart';
import 'package:assets/widgets/dividend/dividend_receipt_card.dart';

import 'support/material_finders.dart';

import 'package:assets/widgets/stock/stock_entry_header.dart';
import 'package:assets/widgets/stock/trading_account.dart';
import 'package:assets/widgets/analysis/analysis_tabs.dart';

import 'dart:async';

import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:assets/widgets/common/portfolio_panes.dart';
import 'package:assets/widgets/common/demo_scope.dart';
import 'package:assets/services/demo/demo_portfolio.dart';
import 'package:assets/widgets/common/detail_panel.dart';
import 'package:assets/widgets/common/monthly_amount_chart.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/dividend_announcement.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/deposit_term.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/dividend_announcement_service.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/widgets/analysis/analysis_page.dart';
import 'package:assets/widgets/dividend/dividend_announcement_sheet.dart';
import 'package:assets/widgets/dividend/dividend_header.dart';
import 'package:assets/widgets/common/app_option_tile.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/empty_state_widget.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart' show DateFormat;

import 'support/core_fixtures.dart';

class FixtureDividendService extends DividendAnnouncementService {
  final DividendAnnouncement announcement;
  final List<DividendAnnouncement> additional;
  int requests = 0;
  FixtureDividendService(this.announcement, {this.additional = const []})
    : super(client: MockClient((_) async => http.Response('', 404)));
  @override
  Future<DividendAnnouncementResult> fetch(
    StockModel stock, {
    bool force = false,
  }) async {
    requests++;
    return DividendAnnouncementResult(
      [announcement, ...additional],
      DividendSourceStatus.available,
      requestedAt: announcement.fetchedAt,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  setUpAll(() async {
    directory = await initializeTestStorage();
  });
  tearDownAll(() async {
    await directory.delete(recursive: true);
  });
  for (final language in [...L10n.languages.keys, 'zh_HK']) {
    testWidgets('收益来源在窄屏大字下完整显示 $language', (tester) async {
      if (language == 'zh_HK') {
        final device = L10n.deviceLocale;
        addTearDown(() => L10n.deviceLocale = device);
        L10n.deviceLocale = const Locale('zh', 'HK');
        L10n.applyLanguage(L10n.langSystem);
        expect(L10n.isHongKong, isTrue);
      } else {
        L10n.applyLanguage(language);
      }
      addTearDown(() => L10n.applyLanguage('zh'));
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 900);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final term = DepositTerm(
        TimeDeposit(
          id: 'term',
          name: 'Bank',
          durationMonths: 12,
          principal: 1000,
          annualRate: 3,
          currency: 'USD',
          startDate: DateTime.now(),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          locale: L10n.currentLocale,
          localizationsDelegates: const [
            HongKongDates(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(
            body: AnalysisPage(
              stocks: const [],
              dividends: const {},
              operations: const {},
              currency: 'USD',
              active: true,
              currencyInHeader: true,
              onCurrencyChanged: (_) {},
              onRegister: (_, _) {},
              loadTerms: () async => [term],
            ),
          ),
        ),
      );
      if (language == 'zh_HK' || language == 'zh') {
        final local = MaterialLocalizations.of(
          tester.element(find.byType(AnalysisPage)),
        );
        final date = DateTime(2026, 12, 17);
        final text = language == 'zh_HK' ? '17/12/2026' : '2026/12/17';
        expect(local.formatCompactDate(date), text);
        expect(local.parseCompactDate(text), date);
        expect(local.firstDayOfWeekIndex, language == 'zh_HK' ? 0 : 1);
        expect(
          DateUtils.firstDayOffset(2026, 12, local),
          language == 'zh_HK' ? 2 : 1,
        );
      }
      await tester.pumpAndSettle();
      await drainTestStorage(tester);
      Future<void> select(String key, String label) async {
        final field = find.byKey(ValueKey(key));
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        await tester.tap(field);
        await tester.pumpAndSettle();
        final option = find.text(label).last;
        await Scrollable.ensureVisible(tester.element(option), alignment: .5);
        await tester.pumpAndSettle();
        expect(
          tester.renderObject<RenderParagraph>(option).didExceedMaxLines,
          isFalse,
        );
        await tester.tap(option);
        await tester.pumpAndSettle();
        final selected = find.descendant(of: field, matching: find.text(label));
        final text = tester.renderObject<RenderParagraph>(selected);
        expect(text.didExceedMaxLines, isFalse, reason: '$key $label');
        final bounds = tester.getRect(field).inflate(.01);
        final content = tester.getRect(selected);
        expect(bounds.contains(content.topLeft), isTrue);
        expect(bounds.contains(content.bottomRight), isTrue);
        expect(tester.takeException(), isNull);
      }

      final dividends = L10n.t('incomeDividends');
      await select('income-filter', dividends);
      final tab = find.widgetWithText(AnalysisTab, L10n.t('analysisAnnual'));
      await Scrollable.ensureVisible(tester.element(tab), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(tab);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('annual-filters')));
      await tester.pumpAndSettle();
      await select('annual-source', dividends);
      await select('annual-source', L10n.t('incomeTermInterest'));
      await tester.pumpWidget(const SizedBox.shrink());
      await drainTestStorage(tester);
    });
  }
  testWidgets('同股按账户分别核对，同期重复公告和零股不计数，全部可查看超过一年的记录', (tester) async {
    L10n.applyLanguage('zh');
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final today = DateUtils.dateOnly(DateTime.now());
    DateTime ago(int days) => DateUtils.addDaysToDate(today, -days);
    DividendAnnouncement payout(int days) => DividendAnnouncement(
      symbol: 'TEST',
      source: 'Nasdaq',
      sourceUrl: '',
      fetchedAt: today,
      declaredDate: ago(days + 10),
      exDate: ago(days + 5),
      paymentDate: ago(days),
      amount: days == 180 ? null : 1,
      estimatedAmount: days == 180 ? 0.5 : null,
      currency: 'USD',
    );
    final event = payout(30);
    final service = FixtureDividendService(
      event,
      additional: [event, payout(180), payout(365), payout(366)],
    );
    addTearDown(service.dispose);
    final legacy = stock().copyWith(institutionId: 'FUTU');
    final second = stock(shares: 20).openIn('IBKR');
    final late = stock().openIn('USMART');
    final receipts = <String, List<DividendRecord>>{};
    Future<void> load() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnalysisPage(
              active: true,
              stocks: [legacy, second, late],
              dividends: Map.of(receipts),
              operations: {
                for (final s in [legacy, second, late])
                  s.positionKey: [
                    trade(shares: s.shares)
                        .copyWith(date: ago(s == late ? 1 : 400)),
                  ],
              },
              onRegister: (s, r) => receipts[s.positionKey] = [r!],
              currency: 'USD',
              onCurrencyChanged: (_) {},
              service: service,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await drainTestStorage(tester);
    }

    await load();
    expect(service.requests, 1);
    final entry = find.byKey(const ValueKey('income-review'));
    final sheet = find.byType(AppFormSheet);
    Finder inside(String label) =>
        find.descendant(of: sheet, matching: find.text(label));
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Finder rangeButton(Object range) =>
        find.byKey(ValueKey('income-review-range-$range'));
    Future<void> selectRange(Object days) => tap(rangeButton(days));

    expect(
      find.descendant(of: entry, matching: find.text('2 笔')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: entry, matching: find.text('过去 30 天')),
      findsOneWidget,
    );
    await tap(entry);
    expect(tester.widget<FilterPill>(rangeButton(30)).selected, isTrue);
    await selectRange(7);
    expect(inside(L10n.t('incomeReviewEmpty')), findsOneWidget);
    await selectRange(30);
    final firstRow = inside(withAccount(legacy.companyName, legacy));
    final secondRow = inside(withAccount(second.companyName, second));
    expect(firstRow, findsOneWidget);
    expect(secondRow, findsOneWidget);
    expect(inside(r'$10.00'), findsOneWidget);
    expect(inside(r'$20.00'), findsOneWidget);
    expect(inside(withAccount(late.companyName, late)), findsNothing);
    final source = find.byKey(const ValueKey('income-review-source'));
    await tap(source);
    await tap(find.text(L10n.t('incomeTermInterest')).last);
    expect(
      find.widgetWithText(EmptyStateWidget, L10n.t('incomeReviewEmpty')),
      findsOneWidget,
    );
    final emptyRow = find.descendant(
      of: find.widgetWithText(EmptyStateWidget, L10n.t('incomeReviewEmpty')),
      matching: find.byType(Row),
    );
    expect(
      find.descendant(of: sheet, matching: find.byType(DetailPanel)),
      findsNothing,
    );
    expect(inside(L10n.t('incomeReviewHint')), findsNothing);
    final bounds = tester.getRect(sheet);
    final areaTop = tester.getBottomLeft(source).dy;
    final areaBottom = bounds.bottom;
    expect(tester.getCenter(emptyRow).dx, closeTo(bounds.center.dx, .01));
    expect(
      tester.getCenter(emptyRow).dy,
      closeTo((areaTop + areaBottom) / 2, .01),
    );
    await selectRange(180);
    expect(inside(L10n.t('incomeReviewEmpty')), findsOneWidget);
    await tap(source);
    await tap(find.text(L10n.t('incomeDividends')).last);
    expect(firstRow, findsNWidgets(2));
    expect(secondRow, findsNWidgets(2));
    expect(inside(r'≈ $5.00'), findsOneWidget);
    expect(inside(r'≈ $10.00'), findsOneWidget);
    await selectRange('all');
    final list = find.descendant(of: sheet, matching: find.byType(ListView));
    expect(tester.widget<ListView>(list).semanticChildCount, 8);
    final oldest = ago(366);
    expect(
      inside('派息日 ${oldest.year}/${oldest.month}/${oldest.day}'),
      findsNWidgets(2),
    );
    await tester.drag(list, const Offset(0, -850));
    await tester.pumpAndSettle();
    expect(secondRow.last.hitTestable(), findsOneWidget);
    await selectRange(30);
    await tap(secondRow);
    final entryHeader = tester.widget<StockEntryHeader>(
      find.descendant(of: sheet, matching: find.byType(StockEntryHeader)),
    );
    expect(entryHeader.stock.positionKey, second.positionKey);
    expect(inside(second.companyName), findsOneWidget);
    expect(inside(second.symbol), findsWidgets);
    expect(inside(accountName(second.institutionId)), findsNothing);
    expect(find.byKey(const ValueKey('entry-market')), findsNothing);
    await tap(find.widgetWithText(FilledButton, L10n.t('analysisRegister')));
    expect(receipts.keys, [second.positionKey]);
    expect(receipts[second.positionKey]!.single.announcementId, event.id);
    expect(receipts[second.positionKey]!.single.shares, 20);
    // 登记完成后回到仍打开的待核对弹窗，手动关闭后再刷新页面。
    expect(find.byType(AppFormSheet), findsOneWidget);
    await tap(find.byIcon(Icons.close).hitTestable().last);
    expect(find.byType(AppFormSheet), findsNothing);
    await load();
    expect(
      find.descendant(of: entry, matching: find.text('1 笔')),
      findsOneWidget,
    );
    await tap(entry);
    expect(tester.widget<FilterPill>(rangeButton(30)).selected, isTrue);
    expect(firstRow, findsOneWidget);
    expect(secondRow, findsNothing);
    await selectRange(180);
    await tap(find.byIcon(Icons.close).hitTestable().last);
    await tap(entry);
    expect(tester.widget<FilterPill>(rangeButton(30)).selected, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('待核对跨月保留缺公告日的股息，缺派息日单列，排除已登记、今天及未来，切换来源自适应高度', (tester) async {
    L10n.applyLanguage('zh');
    final originalLocale = L10n.deviceLocale;
    addTearDown(() => L10n.deviceLocale = originalLocale);
    L10n.deviceLocale = const Locale('en', 'GB');
    tester.view.physicalSize = const Size(390, 800);
    tester.view.display.size = tester.view.physicalSize;
    addTearDown(tester.view.display.resetSize);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final today = DateUtils.dateOnly(DateTime.now());
    DateTime day(int offset) =>
        DateTime(today.year, today.month, today.day + offset);
    DividendAnnouncement event(
      int offset, {
      bool confirmed = true,
      bool payment = true,
    }) => DividendAnnouncement(
      symbol: 'TEST',
      source: 'Nasdaq',
      sourceUrl: '',
      fetchedAt: today,
      declaredDate: confirmed ? day(offset - 8) : null,
      exDate: day(offset - 5),
      paymentDate: payment ? day(offset) : null,
      amount: payment ? 1 : null,
      estimatedAmount: payment ? null : 0.125,
      currency: 'USD',
    );
    final service = FixtureDividendService(
      event(-45),
      additional: [
        event(-40),
        event(-35, confirmed: false),
        event(-34, payment: false),
        event(0),
        event(1),
      ],
    );
    addTearDown(service.dispose);
    final terms = [
      for (var i = 0; i < 18; i++)
        DepositTerm(
          TimeDeposit(
            id: 'd$i',
            name: 'D$i',
            principal: 1000,
            annualRate: 3,
            currency: 'USD',
            startDate: DateTime(today.year, today.month - 2, i + 1),
            durationMonths: 1,
          ),
        ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalysisPage(
            active: true,
            stocks: [stock()],
            dividends: {
              'TEST': [dividend(date: day(-40))],
            },
            operations: const {},
            currency: 'USD',
            onRegister: (_, _) {},
            onCurrencyChanged: (_) {},
            service: service,
            loadTerms: () async => terms,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await drainTestStorage(tester);
    final recent = terms.where((term) => !term.date.isBefore(day(-30))).length;
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('income-review')),
        matching: find.text('$recent 笔'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('income-filter')));
    await tester.pumpAndSettle();
    expect(find.text('股息分红'), findsOneWidget);
    await tester.tap(find.text('全部收益').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('income-review')));
    await tester.pumpAndSettle();
    final sheet = find.byType(AppFormSheet);
    expect(
      tester
          .widget<FilterPill>(
            find.byKey(const ValueKey('income-review-range-30')),
          )
          .selected,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('income-review-range-180')));
    await tester.pumpAndSettle();
    String chineseDate(DateTime d) => '${d.year}/${d.month}/${d.day}';
    expect(find.text('到期日 ${chineseDate(terms.first.date)}'), findsOneWidget);
    final tall = tester.getSize(sheet).height;
    expect(tall, closeTo(800 * .85, 1));
    final source = find.byKey(const ValueKey('income-review-source'));
    final range = find.byKey(const ValueKey('income-review-range'));
    expect(
      find.descendant(of: source, matching: find.text('全部收益')),
      findsOneWidget,
    );
    final buttons = find.descendant(
      of: range,
      matching: find.byType(FilterPill),
    );
    expect(tester.widgetList<FilterPill>(buttons).map((e) => e.label), [
      '全部',
      '7天',
      '30天',
      '180天',
      '日期待确认',
    ]);
    expect(
      tester.getTopLeft(source).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(buttons.first).dy),
    );
    expect(
      tester.getTopRight(source).dx,
      closeTo(tester.getTopRight(range).dx, .01),
    );
    final list = find.descendant(of: sheet, matching: find.byType(ListView));
    Finder firstCard() => find
        .ancestor(
          of: find.byType(DetailSummaryRow).first,
          matching: find.byType(DecoratedBox),
        )
        .first;
    void checkNote() {
      final note = find.widgetWithText(DetailNote, L10n.t('incomeReviewHint'));
      expect(note, findsOneWidget);
      final sheetRect = tester.getRect(sheet);
      final listRect = tester.getRect(list);
      final controls = tester.getRect(source);
      final buttonsBottom = tester.getBottomLeft(buttons.first).dy;
      final date = tester.getRect(
        find.text('${chineseDate(day(-180))} – ${chineseDate(day(-1))}'),
      );
      expect(controls.height, greaterThanOrEqualTo(44));
      expect(controls.center.dy, closeTo(date.center.dy, .01));
      expect(
        date.top - buttonsBottom,
        closeTo(listRect.top - date.bottom, .01),
      );
      expect(date.left, closeTo(sheetRect.left + AppFormSpacing.inset, .01));
      expect(
        controls.right,
        closeTo(sheetRect.right - AppFormSpacing.inset, .01),
      );
      // 每条记录是带边框的圆角卡片，左右各留 12 点，与交易记录一致。
      final card = tester.getRect(firstCard());
      final decoration =
          tester.widget<DecoratedBox>(firstCard()).decoration as BoxDecoration;
      expect(decoration.color, AppColors.surface);
      expect(
        decoration.borderRadius,
        BorderRadius.circular(AppLayout.cardRadius),
      );
      expect(decoration.border, isNotNull);
      expect(card.left, closeTo(sheetRect.left + 12, .01));
      expect(card.right, closeTo(sheetRect.right - 12, .01));
      final bounds = tester.getRect(note);
      expect(bounds.top - listRect.bottom, closeTo(AppLayout.sectionGap, .01));
      expect(bounds.left, closeTo(sheetRect.left + AppFormSpacing.inset, .01));
      expect(
        bounds.right,
        closeTo(sheetRect.right - AppFormSpacing.inset, .01),
      );
      expect(bounds.bottom, lessThan(sheetRect.bottom));
    }

    checkNote();
    final top = tester.getTopLeft(source);
    await tester.drag(list, const Offset(0, -380));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(source), top);
    checkNote();
    await tester.tap(source);
    await tester.pumpAndSettle();
    await tester.tap(find.text('股息分红').last);
    await tester.pumpAndSettle();
    expect(tester.getSize(sheet).height, lessThan(tall));
    expect(find.text('派息日 ${chineseDate(day(-45))}'), findsOneWidget);
    expect(find.text('派息日 ${chineseDate(day(-35))}'), findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.text('信息待补充')),
      findsNWidgets(2),
    );
    checkNote();
    expect(
      find.descendant(of: sheet, matching: find.text('TEST company')),
      findsNWidgets(2),
    );
    // 列表内不绘制分隔线，仅保留标题栏下方的一条。
    expect(
      find.descendant(of: sheet, matching: find.byType(AppDivider)),
      findsOneWidget,
    );
    // 从待核对列表进入派息详情，标题栏、关闭按钮和正文卡片使用相同基准。
    final close = find.byIcon(Icons.close).hitTestable().last;
    final divider = find
        .descendant(of: sheet, matching: find.byType(AppDivider))
        .first;
    final reviewBounds = tester.getRect(sheet);
    final card = tester.getRect(firstCard());
    final headerHeight = tester.getRect(divider).top - reviewBounds.top;
    final closeOffset = tester.getCenter(close) - reviewBounds.topLeft;
    expect(tester.widget<AppFormSheet>(sheet).showHeaderDivider, isTrue);
    expect(card.left - reviewBounds.left, 12);
    expect(reviewBounds.right - card.right, 12);
    expect(
      tester.getCenter(find.text(L10n.t('incomeReviewTitle')).hitTestable()).dx,
      reviewBounds.center.dx,
    );
    await tester.tap(
      find.descendant(of: sheet, matching: find.text('TEST company')).first,
    );
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('analysisDetails')).hitTestable(), findsOneWidget);
    // 打开详情后待核对弹窗保持在下层，不被关闭。
    expect(find.byType(AppFormSheet), findsNWidgets(2));
    final detailSheet = find.byType(AppFormSheet).last;
    final detailBounds = tester.getRect(detailSheet);
    expect(
      tester
              .getRect(
                find
                    .descendant(
                      of: detailSheet,
                      matching: find.byType(AppDivider),
                    )
                    .first,
              )
              .top -
          detailBounds.top,
      closeTo(headerHeight, .01),
    );
    expect(tester.getCenter(close) - detailBounds.topLeft, closeOffset);
    final detailPanel = find
        .descendant(of: detailSheet, matching: find.byType(DetailPanel))
        .first;
    expect(
      tester.getRect(detailPanel).left,
      detailBounds.left + AppFormSpacing.inset,
    );
    expect(
      tester.getRect(detailPanel).right,
      detailBounds.right - AppFormSpacing.inset,
    );
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(find.byType(AppFormSheet), findsOneWidget);
    // 折叠后背景列表也可能显示「派息详情」，这里只检查待核对弹窗。
    expect(
      find.descendant(
        of: sheet,
        matching: find.text(L10n.t('analysisDetails')),
      ),
      findsNothing,
    );
    expect(
      find.text(L10n.t('incomeReviewTitle')).hitTestable(),
      findsOneWidget,
    );
    // 返回后可以继续点开同一条或其他记录查看详情。
    await tester.tap(
      find.descendant(of: sheet, matching: find.text('TEST company')).first,
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppFormSheet), findsNWidgets(2));
    expect(find.text(L10n.t('analysisDetails')).hitTestable(), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close).hitTestable().last);
    await tester.pumpAndSettle();
    expect(find.byType(AppFormSheet), findsOneWidget);
    final undated = find.byKey(const ValueKey('income-review-undated'));
    await tester.ensureVisible(undated);
    await tester.pumpAndSettle();
    await tester.tap(undated);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: sheet, matching: find.text('TEST company')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: sheet,
        matching: find.text('除息日 ${chineseDate(day(-39))}'),
      ),
      findsOneWidget,
    );
    expect(find.text(L10n.t('incomeReviewUndatedHint')), findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.text(r'≈ $0.125')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('每股')),
      findsOneWidget,
    );
    await tester.tap(find.byIcon(Icons.close).hitTestable().last);
    await tester.pumpAndSettle();
    expect(find.byType(AppFormSheet), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await drainTestStorage(tester);
  });

  for (final width in [390.0, 1024.0]) {
    testWidgets('收益明细同代码一张卡，展开显示两账户盈亏 width=$width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 850);
      addTearDown(tester.view.reset);
      L10n.applyLanguage('zh');
      final a = stock(custom: true).openIn('IBKR');
      final b = stock(custom: true).openIn('CMB');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: StockIncomeDetails(
                currency: 'USD',
                months: [
                  (
                    date: DateTime(2026, 3),
                    through: DateTime(2026, 3, 17),
                    amount: 80.0,
                    priorAccounts: [(stock: a, amount: 40.0)],
                    trades: {
                      (a.securityKey, 'IBKR'): 2,
                      (b.securityKey, 'CMB'): 1,
                    },
                    accounts: [
                      (stock: a, amount: 100.0),
                      (stock: b, amount: -20.0),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final button = find.byKey(
        ValueKey('stock-income-toggle-${a.securityKey}'),
      );
      expect(find.text('盈亏占比'), findsOneWidget);
      expect(find.text('100.0%'), findsOneWidget);
      expect(find.text('交易 3 笔'), findsOneWidget);
      expect(find.text('同比 +100.00%'), findsOneWidget);
      expect(find.text('上年同期'), findsNothing);
      expect(button, findsOneWidget);
      expect(
        find.text('${a.symbol} · ${MarketUtil.marketLabel(a.marketType)}'),
        findsOneWidget,
      );
      expect(find.byType(InstitutionIcon), findsNothing);
      expect(find.text(accountName('IBKR')), findsNothing);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('上年同期'), findsOneWidget);
      expect(find.textContaining('40.00'), findsOneWidget);
      expect(find.text('交易 2 笔'), findsOneWidget);
      expect(find.text('交易 1 笔'), findsOneWidget);
      expect(find.text(accountName('IBKR')), findsOneWidget);
      expect(find.byType(TradingAccountLabel), findsNWidgets(2));
      expect(
        tester
            .widgetList<InstitutionIcon>(find.byType(InstitutionIcon))
            .map((icon) => icon.item.id),
        unorderedEquals(['IBKR', 'CMB']),
      );
      expect(find.text(accountName('CMB')), findsOneWidget);
      expect(find.text(r'+$100.00'), findsOneWidget);
      expect(find.text(r'-$20.00'), findsOneWidget);
      final hide = PrivacyService.instance.hideAmounts;
      addTearDown(() => hide.value = false);
      hide.value = true;
      await tester.pumpAndSettle();
      expect(find.textContaining('%'), findsNothing);
      expect(find.textContaining(r'$'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      hide.value = false;
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text(accountName('CMB')), findsNothing);
    });
    testWidgets('股票收益筛选与月度复盘分离现金到账，支持负数 width=$width', (tester) async {
      L10n.applyLanguage('zh');
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 1100);
      addTearDown(tester.view.reset);
      final year = DateTime.now().year - 1;
      ProfitSnapshot end(int month, double value) {
        var d = DateTime.utc(year, month + 1, 0, 22);
        while (d.weekday > 5) {
          d = d.subtract(const Duration(days: 1));
        }
        return ProfitSnapshot(
          time: d,
          totalProfit: value,
          holdingProfit: value,
          holdingDividends: 500,
          closingRates: const {'USD': 1},
        );
      }

      final service = FixtureDividendService(
        DividendAnnouncement(
          symbol: 'TEST',
          source: '',
          sourceUrl: '',
          fetchedAt: DateTime.now(),
        ),
      );
      addTearDown(service.dispose);
      var reads = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnalysisPage(
              active: true,
              service: service,
              stocks: [stock(custom: true)],
              operations: const {},
              dividends: {
                'TEST': [dividend(date: DateTime(year, 1, 9))],
              },
              currency: 'USD',
              onRegister: (_, _) {},
              onCurrencyChanged: (_) {},
              loadAnnualCloses: ({required targetCurrency}) async {
                reads++;
                return [end(0, 100), end(1, 80), end(2, 115)];
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await drainTestStorage(tester);
      final tab = find.widgetWithText(AnalysisTab, L10n.t('analysisAnnual'));
      await tester.ensureVisible(tab);
      await tester.pumpAndSettle();
      await tester.tap(tab);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('annual-filters')));
      await tester.pumpAndSettle();
      tester
          .widget<AppFilterDropdown<int>>(find.byType(AppFilterDropdown<int>))
          .onChanged(year);
      await tester.pumpAndSettle();
      MonthlyAmountChart chart() =>
          tester.widget<MonthlyAmountChart>(find.byType(MonthlyAmountChart));
      final stockSectionTitle = find.descendant(
        of: find.byType(StockIncomeDetails),
        matching: find.text(L10n.t('incomeStock')),
      );
      expect(stockSectionTitle, findsOneWidget);
      expect(chart().values.take(3), [-11, 35, 0]);
      expect(chart().stockValues!.take(3), [-20, 35, 0]);
      final menu = find.byKey(const ValueKey('annual-source'));
      if (menu.evaluate().isNotEmpty) {
        await tester.tap(menu);
        await tester.pumpAndSettle();
        await tester.tap(find.text(L10n.t('incomeStock')).last);
      } else {
        await tester.tap(
          find.byKey(const ValueKey('annual-kind-IncomeSource.stock')),
        );
      }
      await tester.pumpAndSettle();
      expect(stockSectionTitle, findsNothing);
      final footer = find.byKey(const ValueKey('annual-notes'));
      final notes = tester
          .widgetList<Text>(
            find.descendant(of: footer, matching: find.byType(Text)),
          )
          .map((t) => t.data)
          .toList();
      final items = L10n.t('annualStockNote').split('\n\n');
      expect(notes, [
        for (final (i, line) in [
          if (notes.contains(L10n.t('analysisPartialData')))
            L10n.t('analysisPartialData'),
          ...items,
        ].indexed) ...['${i + 1}.', line],
      ]);
      expect(find.textContaining('截至$year年'), findsOneWidget);
      expect(chart().values.take(3), [-20, 35, 0]);
      expect(chart().amounts[2], '—');
      expect(find.byKey(const ValueKey('annual-stock-months')), findsOneWidget);
      expect(find.text(L10n.t('incomeDetails')), findsOneWidget);
      expect(find.text(L10n.t('stockBreakdownMissing')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('monthly-bar-0')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<MonthlyIncomeReviewCard>(
              find.byType(MonthlyIncomeReviewCard),
            )
            .review
            .total
            .amount,
        -20,
      );
      expect(reads, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await drainTestStorage(tester);
    });
  }
  testWidgets('年度合并税后股息和历史实收利息，月度下钻不改变年度汇总', (tester) async {
    L10n.applyLanguage('zh');
    final now = DateTime.now();
    final year = now.year - 1;
    DepositTerm term(int month, double? amount) {
      final deposit = TimeDeposit(
        id: 'd$month',
        name: 'Bank $month',
        principal: 10000,
        annualRate: 5,
        currency: 'USD',
        startDate: DateTime(year, month - 1, 1),
        durationMonths: 1,
      );
      return DepositTerm(
        deposit,
        current: false,
        receipt: amount == null
            ? null
            : DepositTerm(deposit)
                  .record(amount, DateTime(year, month, 4), false, now),
      );
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalysisPage(
            active: true,
            stocks: [stock(custom: true)],
            dividends: {
              'TEST': [dividend(date: DateTime(year, 1, 1))],
            },
            operations: const {},
            currency: 'USD',
            onRegister: (_, _) {},
            onCurrencyChanged: (_) {},
            loadTerms: () async => [term(1, 15), term(2, 12), term(3, null)],
            service: FixtureDividendService(
              DividendAnnouncement(
                symbol: 'TEST',
                source: '',
                sourceUrl: '',
                fetchedAt: now,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await drainTestStorage(tester);
    await tester.tap(
      find.widgetWithText(AnalysisTab, L10n.t('analysisAnnual')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('annual-filters')));
    await tester.pumpAndSettle();
    expect(find.text('今年收益'), findsOneWidget);
    expect(find.text('全部收益'), findsOneWidget);
    tester
        .widget<AppFilterDropdown<int>>(find.byType(AppFilterDropdown<int>))
        .onChanged(year);
    await tester.pumpAndSettle();
    expect(find.text('月均收益'), findsOneWidget);
    expect(find.text(r'$3.00'), findsOneWidget);
    expect(find.text(r'$36.00'), findsWidgets);
    MonthlyAmountChart chart() =>
        tester.widget<MonthlyAmountChart>(find.byType(MonthlyAmountChart));
    expect(chart().values.take(3), [24, 12, 0]);
    expect(chart().upperValues!.take(3), [15, 12, 0]);
    await tester.tap(find.byKey(const ValueKey('annual-source')));
    await tester.pumpAndSettle();
    expect(find.text('股息分红'), findsWidgets);
    await tester.tap(find.text(L10n.t('incomeTermInterest')).last);
    await tester.pumpAndSettle();
    expect(chart().values.take(3), [15, 12, 0]);
    final bar = find.byKey(const ValueKey('monthly-bar-0'));
    await tester.tap(bar);
    await tester.pumpAndSettle();
    expect(chart().selectedMonth, 0);
    expect(find.text(r'$2.25'), findsOneWidget);
    final recap = find.byType(MonthlyIncomeReviewCard);
    expect(
      tester.widget<MonthlyIncomeReviewCard>(recap).review.total.amount,
      15,
    );
    revealVertically(tester.element(recap));
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('incomeDetails')), findsOneWidget);
    expect(find.text('Bank 2'), findsNothing);
    tester.widget<MonthlyIncomeReviewCard>(recap).onClose!();
    await tester.pumpAndSettle();
    expect(chart().selectedMonth, isNull);
    expect(find.text(r'$2.25'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Bank 2'),
      150,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Bank 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('annual-history')), findsNothing);
    expect(find.text('历年同期'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await drainTestStorage(tester);
  });
  for (final (width, demoMode) in [
    (390.0, false),
    (1080.0, false),
    (390.0, true),
    (1080.0, true),
  ]) {
    testWidgets('年度统计切换股息分红保留收益明细：$width / demo=$demoMode', (tester) async {
      L10n.applyLanguage('zh');
      addTearDown(() => L10n.applyLanguage('zh'));
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 1000);
      addTearDown(tester.view.reset);
      final now = DateTime.now();
      final year = now.year - 1;
      final first = stock(custom: true).openIn('account-a');
      final second = stock(custom: true).openIn('account-b');
      Widget environment(Widget child) {
        if (!demoMode) return child;
        final demo = DemoPortfolio(now);
        addTearDown(demo.crypto.dispose);
        return DemoScope(portfolio: demo, child: child);
      }

      await tester.pumpWidget(
        environment(
          MaterialApp(
            home: Scaffold(
              body: AnalysisPage(
                active: true,
                stocks: [first, second],
                dividends: {
                  first.positionKey: [
                    dividend(date: DateTime(year, 1, 1), amount: 10),
                    dividend(date: DateTime(year - 1, 1, 1), amount: 5),
                  ],
                  second.positionKey: [
                    dividend(date: DateTime(year, 2, 1), amount: 2, tax: 0),
                  ],
                },
                operations: const {},
                currency: 'USD',
                onRegister: (_, _) {},
                onCurrencyChanged: (_) {},
                loadTerms: () async => const [],
                service: FixtureDividendService(
                  DividendAnnouncement(
                    symbol: 'TEST',
                    source: '',
                    sourceUrl: '',
                    fetchedAt: now,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await drainTestStorage(tester);
      Future<void> details(int count) async {
        final cards = find.byType(AnnualDividendCard);
        final pane = tester.widget<PortfolioPanes>(
          find
              .ancestor(
                of: find.byKey(const ValueKey('annual-year')),
                matching: find.byType(PortfolioPanes),
              )
              .first,
        );
        final scroll = tester
            .stateList<ScrollableState>(
              find.descendant(
                of: find.byWidget(pane),
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is Scrollable &&
                      axisDirectionToAxis(w.axisDirection) == Axis.vertical,
                ),
              ),
            )
            .last;
        for (var i = 0; i < 20 && cards.evaluate().isEmpty; i++) {
          final position = scroll.position;
          position.jumpTo(
            (position.pixels + 200).clamp(
              position.minScrollExtent,
              position.maxScrollExtent,
            ),
          );
          await tester.pumpAndSettle();
        }
        expect(cards, findsOneWidget);
        final heading = cards.first;
        // 仅滚动最近的纵向区域，避免 ensureVisible 带动外层横向分页。
        revealVertically(tester.element(heading));
        await tester.pumpAndSettle();
        expect(heading.hitTestable(), findsOneWidget);
        final card = find.byType(AnnualDividendCard);
        expect(card, findsOneWidget);
        final dividendCard = tester.widget<AnnualDividendCard>(card);
        expect(dividendCard.recordCount, count);
        final security = dividendCard.stock;
        expect(
          find.descendant(
            of: card,
            matching: find.text(
              '${security.symbol} · ${MarketUtil.marketLabel(security.marketType)}',
            ),
          ),
          findsOneWidget,
        );
        expect(find.text(L10n.t('analysisAfterTaxReceived')), findsNothing);
        await tester.tap(
          find.descendant(of: card, matching: find.byType(InkWell)).first,
        );
        await tester.pumpAndSettle();
        expect(find.text(L10n.t('analysisAfterTaxReceived')), findsNothing);
        expect(
          find.byKey(const ValueKey('annual-view-dividend-records')),
          findsOneWidget,
        );
      }

      Future<void> top() async {
        for (final view in tester.stateList<ScrollableState>(
          find.byWidgetPredicate(
            (w) =>
                w is Scrollable &&
                axisDirectionToAxis(w.axisDirection) == Axis.vertical,
          ),
        )) {
          view.position.jumpTo(0);
        }
        await tester.pumpAndSettle();
      }

      await tester.tap(
        find.widgetWithText(AnalysisTab, L10n.t('analysisAnnual')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('annual-year')), findsNothing);
      final filterHeader = find.byKey(const ValueKey('annual-filters'));
      expect(
        find.descendant(of: filterHeader, matching: find.byType(Text)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: filterHeader,
          matching: find.text(L10n.t('incomeThisYearTitle')),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('annual-filters')));
      await tester.pumpAndSettle();
      tester
          .widget<AppFilterDropdown<int>>(find.byType(AppFilterDropdown<int>))
          .onChanged(year);
      await tester.pumpAndSettle();
      await details(2);
      expect(find.text(L10n.t('incomeDetails')), findsOneWidget);
      await top();
      expect(find.text('1月到账明细'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('monthly-bar-0')));
      await tester.pumpAndSettle();
      await details(1);
      expect(find.text(L10n.t('incomeDetails')), findsOneWidget);
      expect(find.text(L10n.t('analysisAfterTaxReceived')), findsNothing);
      expect(find.text(L10n.t('dividendReceivedAmount')), findsNothing);
      expect(find.text(L10n.t('analysisDetails')), findsNothing);
      expect(find.text(r'$90.00'), findsWidgets);
      await top();
      await tester.tap(find.byKey(const ValueKey('annual-filters')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('annual-year')), findsNothing);
      final foldedChart = tester.widget<MonthlyAmountChart>(
        find.byType(MonthlyAmountChart),
      );
      expect(foldedChart.year, year);
      expect(foldedChart.selectedMonth, 0);
      await tester.tap(find.byKey(const ValueKey('annual-filters')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<AppFilterDropdown<int>>(
              find.byKey(const ValueKey('annual-year')),
            )
            .value,
        year,
      );
      final source = find.byKey(const ValueKey('annual-source'));
      if (source.evaluate().isEmpty) {
        await tester.tap(
          find.byKey(const ValueKey('annual-kind-IncomeSource.dividend')),
        );
      } else {
        await tester.tap(source);
        await tester.pumpAndSettle();
        await tester.tap(find.text(L10n.t('incomeDividends')).last);
      }
      await tester.pumpAndSettle();
      // 切换来源按既有约定清除月份，此时全年明细也应保留。
      await details(2);
      await top();
      await tester.tap(find.byKey(const ValueKey('monthly-bar-0')));
      await tester.pumpAndSettle();
      await details(1);
      await top();
      await tester.tap(find.byKey(const ValueKey('monthly-bar-0')));
      await tester.pumpAndSettle();
      await details(2);

      await top();
      tester
          .widget<AppFilterDropdown<PositionScope>>(
            find.byType(AppFilterDropdown<PositionScope>),
          )
          .onChanged(PositionScope.closed);
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('analysisAfterTaxReceived')), findsNothing);
      expect(find.text(L10n.t('recordsEmptyDiv')), findsOneWidget);
      tester
          .widget<AppFilterDropdown<PositionScope>>(
            find.byType(AppFilterDropdown<PositionScope>),
          )
          .onChanged(PositionScope.held);
      await tester.pumpAndSettle();
      await details(2);
      final ledgerLink = find.byKey(
        const ValueKey('annual-view-dividend-records'),
      );
      revealVertically(tester.element(ledgerLink));
      await tester.pumpAndSettle();
      await tester.tap(ledgerLink);
      await tester.pumpAndSettle();
      final ledger = tester.widget<GlobalDividendPage>(
        find.byType(GlobalDividendPage),
      );
      expect(ledger.stocks, isNotEmpty);
      final ledgerCards = find.byType(DividendReceiptCard);
      expect(ledgerCards, findsWidgets);
      final raw = find.text(L10n.t('analysisAfterTaxReceived'));
      expect(raw, findsWidgets);
      expect(
        tester.widget<DividendHeader>(find.byType(DividendHeader)).year,
        year,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await drainTestStorage(tester);
    });
  }
  testWidgets('日历已到账记录关联公告时打开同一份派息详情', (tester) async {
    L10n.applyLanguage('zh');
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1200);
    addTearDown(tester.view.reset);
    final today = DateUtils.dateOnly(DateTime.now());
    final event = DividendAnnouncement(
      symbol: 'TEST',
      source: 'Nasdaq',
      sourceUrl: 'https://www.nasdaq.com/',
      fetchedAt: today,
      paymentDate: today,
      declaredDate: today,
      amount: 1,
      currency: 'USD',
    );
    final service = FixtureDividendService(event);
    addTearDown(service.dispose);
    final record = DividendRecord(
      date: today,
      amount: 1,
      shares: 10,
      taxRate: .1,
      currency: 'USD',
      announcementId: event.id,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalysisPage(
            stocks: [stock()],
            dividends: {
              'TEST': [record],
            },
            operations: const {},
            currency: 'USD',
            active: true,
            service: service,
            onCurrencyChanged: (_) {},
            onRegister: (_, _) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await drainTestStorage(tester);
    final card = find.byKey(ValueKey('calendar-receipt-${record.id}'));
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pumpAndSettle();
    final sheet = find.byType(DividendAnnouncementSheet);
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(
        of: sheet,
        matching: find.widgetWithText(FilledButton, L10n.t('analysisRecorded')),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    expect(find.byType(AppFormSheet), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await drainTestStorage(tester);
  });
  for (final (language, width) in [('zh', 390.0), ('en', 1024.0)]) {
    testWidgets('全部持仓按换算后的市值降序，缺失汇率排最后，隐藏金额也隐藏占比 $language', (tester) async {
      L10n.applyLanguage(language);
      tester.view.physicalSize = Size(width, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() => L10n.applyLanguage('zh'));
      final hide = PrivacyService.instance.hideAmounts;
      final old = hide.value;
      hide.value = false;
      addTearDown(() => hide.value = old);
      for (final missing in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AnalysisPage(
                key: ValueKey(missing),
                active: false,
                stocks: [
                  if (missing)
                    stock(symbol: 'UNKNOWN', currency: 'ZZZ', value: 999999),
                  stock(symbol: 'SMALL', currency: 'CNY', value: 7000),
                  stock(symbol: 'CLOSED', shares: 0, value: 0),
                  stock(symbol: 'SECOND', currency: 'HKD', value: 24000),
                  stock(symbol: 'THIRD', currency: 'EUR', value: 1000),
                  stock(symbol: 'FIRST', currency: 'USD', value: 4000),
                ],
                currency: 'USD',
                operations: const {},
                dividends: const {},
                onRegister: (_, _) {},
                onCurrencyChanged: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final tab = find.widgetWithText(
          AnalysisTab,
          L10n.t('analysisHoldings'),
        );
        await tester.ensureVisible(tab);
        await tester.tap(tab);
        await tester.pumpAndSettle();
        var y = 0.0;
        for (final name in [
          'FIRST',
          'SECOND',
          'THIRD',
          'SMALL',
          if (missing) 'UNKNOWN',
        ]) {
          final row = find.text('$name company');
          expect(row, findsOneWidget);
          expect(tester.getTopLeft(row).dy, greaterThan(y));
          y = tester.getTopLeft(row).dy;
        }
        expect(find.text('CLOSED company'), findsNothing);
        expect(find.text(r'$4,000.00'), findsOneWidget);
        expect(find.text(r'$1,000.00'), findsOneWidget);
        expect(find.text('40.00%'), missing ? findsNothing : findsOneWidget);
        hide.value = true;
        await tester.pumpAndSettle();
        expect(find.text(r'$4,000.00'), findsNothing);
        expect(find.text('40.00%'), findsNothing);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        hide.value = false;
        await drainTestStorage(tester);
        expect(tester.takeException(), isNull);
      }
    });
  }
  testWidgets('手机分析页完整展示四个入口，收起月份后保留日期', (tester) async {
    L10n.applyLanguage('zh');
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalysisPage(
            active: false,
            stocks: [stock()],
            currencyInHeader: true,
            currency: 'USD',
            operations: const {},
            dividends: const {},
            onCurrencyChanged: (_) {},
            onRegister: (_, _) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final key in [
      'analysisCalendar',
      'analysisHoldings',
      'analysisAnnual',
      'dividendOverviewTitle',
    ]) {
      final tab = find.widgetWithText(AnalysisTab, L10n.t(key));
      expect(tester.getRect(tab).left, greaterThanOrEqualTo(16));
      expect(tester.getRect(tab).right, lessThanOrEqualTo(374));
    }
    final toggle = find.byKey(const ValueKey('calendar-week-toggle'));
    final label = find.text(L10n.t('analysisNoEvents'));
    final top = tester.getTopLeft(label).dy;
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(label).dy, greaterThan(top + 100));
    expect(find.text(DateTime.now().day.toString()), findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(label).dy, closeTo(top, .01));
    await drainTestStorage(tester);
  });
  testWidgets('收益日历切换来源时保留已知利息并标注缺少金额的公告', (tester) async {
    L10n.applyLanguage('en');
    final now = DateTime.now();
    final service = FixtureDividendService(
      DividendAnnouncement(
        symbol: 'AAPL',
        source: 'Nasdaq',
        sourceUrl: '',
        fetchedAt: now,
        declaredDate: now,
        paymentDate: now,
        currency: 'USD',
      ),
    );
    addTearDown(service.dispose);
    final d = TimeDeposit(
      id: 'd',
      name: 'Sample bank',
      durationMonths: 48,
      principal: 1000,
      annualRate: 3,
      currency: 'USD',
      startDate: DateTime(now.year - 4, now.month, now.day),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalysisPage(
            stocks: [stock(symbol: 'AAPL')],
            operations: const {},
            dividends: const {},
            currency: 'USD',
            active: true,
            onCurrencyChanged: (_) {},
            onRegister: (_, _) {},
            service: service,
            loadTerms: () async => [DepositTerm(d)],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await drainTestStorage(tester);
    final review = find.text('${L10n.t('incomeReview')} (1)');
    expect(review, findsOneWidget);
    expect(find.text(r'$120.00 *'), findsOneWidget);
    Future<void> filter(String key) async {
      await tester.tap(find.byKey(const ValueKey('income-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(L10n.t(key)).last);
      await tester.pumpAndSettle();
    }

    await filter('incomeTermInterest');
    expect(review, findsNothing);
    expect(find.text(r'$120.00'), findsWidgets);
    await filter('incomeDividends');
    expect(review, findsOneWidget);
    expect(find.text(r'$120.00'), findsNothing);
    final card = find
        .ancestor(
          of: find.text(L10n.t('analysisAnnounced')).first,
          matching: find.byType(Container),
        )
        .first;
    expect(find.descendant(of: card, matching: find.text('—')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await drainTestStorage(tester);
  });
  for (final brightness in Brightness.values) {
    testWidgets('空数据隐藏历年同期，年度明细与日程空状态居中，窄屏可滚动 $brightness', (tester) async {
      L10n.applyLanguage('zh');
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final size in const [
        Size(390, 740),
        Size(1024, 1366),
        Size(320, 568),
      ]) {
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = size.width == 320
            ? 2
            : 1;
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: AppTheme.data(brightness),
            home: Scaffold(
              body: AnalysisPage(
                stocks: [stock()],
                operations: const {},
                dividends: const {},
                currency: 'USD',
                active: false,
                onCurrencyChanged: (_) {},
                onRegister: (_, _) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        void checkCenter(Finder top, String title, String footer) {
          final row = find.descendant(
            of: find.widgetWithText(EmptyStateWidget, L10n.t(title)),
            matching: find.byType(Row),
          );
          final note = footer == 'annual-notes'
              ? find.byKey(const ValueKey('annual-notes'))
              : find.text(L10n.t(footer));
          final bottom = tester.getTopLeft(note).dy;
          final center = tester.getCenter(row);
          final pane = find
              .ancestor(of: row, matching: find.byType(CustomScrollView))
              .first;
          if (size.width == 1024) {
            expect(tester.getRect(pane).left, greaterThan(size.width / 2));
          } else {
            expect(tester.getRect(pane).width, size.width);
          }
          expect(center.dx, closeTo(tester.getCenter(pane).dx, .1));
          expect(
            center.dy,
            closeTo((tester.getBottomLeft(top).dy + bottom) / 2, .1),
          );
          final inset = FloatingBottomBar.contentInset(tester.element(row));
          expect(
            tester.getBottomLeft(note).dy,
            closeTo(size.height - inset, .1),
          );
        }

        if (size.height > 1200) {
          final today = DateUtils.dateOnly(DateTime.now());
          final format = DateFormat.yMd(L10n.intlLocale);
          String period(int? days) => days == null
              ? '≥ ${format.format(today)}'
              : '${format.format(today)} – ${format.format(DateUtils.addDaysToDate(today, days - 1))}';
          checkCenter(
            find.text(period(30)),
            'profitNoData',
            'analysisDataNotice',
          );
          final all = find.byKey(const ValueKey('upcoming-range-all'));
          await tester.tap(all);
          await tester.pumpAndSettle();
          expect(tester.widget<FilterPill>(all).selected, isTrue);
          checkCenter(
            find.text(period(null)),
            'profitNoData',
            'analysisDataNotice',
          );
          expect(find.text(L10n.t('analysisNoEvents')), findsOneWidget);
        }
        final tab = find.widgetWithText(AnalysisTab, L10n.t('analysisAnnual'));
        await tester.ensureVisible(tab);
        await tester.pumpAndSettle();
        await tester.tap(tab);
        await tester.pumpAndSettle();
        final scrollable = find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first;
        final scroll = tester.state<ScrollableState>(scrollable);
        if (size.width == 320) {
          scroll.position.jumpTo(scroll.position.maxScrollExtent);
          await tester.pumpAndSettle();
          expect(
            find.text(L10n.t('profitNoData')).hitTestable(),
            findsOneWidget,
          );
        }
        checkCenter(
          find.text(L10n.t('incomeDetails')),
          'profitNoData',
          'annual-notes',
        );
        if (size.width == 320) {
          scroll.position.jumpTo(0);
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byKey(const ValueKey('annual-filters')));
        await tester.pumpAndSettle();
        final source = size.width == 1024
            ? 'incomeTermInterest'
            : 'incomeDividends';
        final dropdown = find.byKey(const ValueKey('annual-source'));
        if (dropdown.evaluate().isNotEmpty) {
          await tester.tap(dropdown);
          await tester.pumpAndSettle();
          await tester.tap(find.text(L10n.t(source)).last);
        } else {
          await tester.tap(find.widgetWithText(FilterPill, L10n.t(source)));
        }
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('annual-history')), findsNothing);
        expect(find.text(L10n.t('incomeSamePeriod')), findsNothing);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
      await drainTestStorage(tester);
    });
  }
  testWidgets('有持仓但没有股息时可选择持仓登记派息', (tester) async {
    final holding = stock(custom: true);
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalysisPage(
            active: false,
            stocks: [holding],
            currencyInHeader: true,
            currency: 'USD',
            operations: const {},
            dividends: const {},
            onCurrencyChanged: (_) {},
            onRegister: (stock, _) => selected = stock.positionKey,
            onAddStock: () => fail('已有持仓'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester
        .widget<PageView>(find.byKey(const ValueKey('analysis-pages')))
        .controller!
        .jumpToPage(3);
    await tester.pumpAndSettle();
    await tester.tap(find.text(L10n.t('dividendAddTitle')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(holding.companyName));
    await tester.pumpAndSettle();
    expect(selected, holding.positionKey);
    await drainTestStorage(tester);
  });

  testWidgets('分析各页等本机记录读完才显示空状态', (tester) async {
    L10n.applyLanguage('zh');
    final terms = Completer<List<DepositTerm>>();
    Widget shell(bool? stockReady) => MaterialApp(
      home: Scaffold(
        body: AnalysisPage(
          active: true,
          stockRecordsReady: stockReady,
          loadTerms: () => terms.future,
          currency: 'USD',
          currencyInHeader: true,
          onCurrencyChanged: (_) {},
          onRegister: (_, _) {},
          stocks: const [],
          operations: const {},
          dividends: const {},
        ),
      ),
    );
    await tester.pumpWidget(shell(null));
    final pager = tester
        .widget<PageView>(find.byKey(const ValueKey('analysis-pages')))
        .controller!;
    for (var index = 0; index < 4; index++) {
      pager.jumpToPage(index);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(DataLoadStatus), findsOneWidget);
      expect(find.text(L10n.t('dataReading')), findsNothing);
      expect(find.byType(EmptyStateWidget), findsNothing);
    }

    terms.complete([]);
    await tester.pumpWidget(shell(true));
    for (var index = 0; index < 4; index++) {
      pager.jumpToPage(index);
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('dataReading')), findsNothing);
      expect(find.byType(EmptyStateWidget), findsWidgets);
    }
  });

  testWidgets('已有派息首帧展示，未缓存公告逐只补齐，不等慢请求或重复请求', (tester) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    L10n.applyLanguage('zh');
    final today = DateTime.now();
    var clock = today.subtract(const Duration(hours: 1));
    final originalTime = clock;
    final slow = Completer<void>();
    final requests = <String>[];
    final service = DividendAnnouncementService(
      clock: () => clock,
      client: MockClient((request) async {
        final symbol = request.url.pathSegments[2];
        requests.add(symbol);
        if (symbol.startsWith('SLOW')) await slow.future;
        final date = '${today.month}/${today.day}/${today.year}';
        return http.Response(
          jsonEncode({
            'data': {
              'dividends': {
                'rows': [
                  {
                    'type': 'Cash',
                    'amount': r'$0.27',
                    'exOrEffDate': date,
                    'paymentDate': date,
                  },
                ],
              },
            },
          }),
          200,
        );
      }),
    );
    addTearDown(service.dispose);
    final stocks = [
      for (final symbol in [
        'SLOW1',
        'SLOW2',
        'FAST',
        'CACHED',
        'NEXT',
        'SLOW3',
        'SHARED',
      ])
        stock(symbol: symbol),
    ];
    await service.fetch(stocks[3]);
    clock = today;
    final updates = <DateTime>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalysisPage(
            stocks: stocks,
            operations: const {},
            dividends: const {},
            currency: 'USD',
            active: true,
            service: service,
            onCurrencyChanged: (_) {},
            onRegister: (_, _) {},
            onDataUpdated: updates.add,
          ),
        ),
      ),
    );
    void checkBoth(String name) {
      final monthList = find.byKey(const ValueKey('income-month-list'));
      expect(
        find.descendant(of: monthList, matching: find.text(name)),
        findsOneWidget,
      );
      expect(find.text(name), findsNWidgets(2));
    }

    checkBoth('CACHED company');
    expect(updates.first, originalTime);
    await tester.pumpAndSettle();
    checkBoth('FAST company');
    checkBoth('NEXT company');
    expect(find.text('SLOW1 company'), findsNothing);
    expect(requests.where((s) => s == 'CACHED'), hasLength(1));
    expect(updates.last, today);
    // 三个并发名额都还在等待，模拟股票页先拿到排在最后的公告。
    expect(requests, isNot(contains('SHARED')));
    await service.fetch(stocks.last);
    await tester.pumpAndSettle();
    checkBoth('SHARED company');
    slow.complete();
    await tester.pumpAndSettle();
    checkBoth('SLOW1 company');
    expect(requests.where((s) => s == 'SHARED'), hasLength(1));
    expect(tester.takeException(), isNull);
  });
  testWidgets('手动单价更新收益日历与本月预计，恢复来源或刷新不产生到账', (tester) async {
    L10n.applyLanguage('zh');
    tester.view.physicalSize = const Size(414, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final today = DateUtils.dateOnly(DateTime.now());
    final event = DividendAnnouncement(
      symbol: 'TEST',
      source: 'Nasdaq',
      sourceUrl: 'https://www.nasdaq.com/',
      fetchedAt: today,
      paymentDate: today,
      declaredDate: today,
      amount: 1,
      currency: 'USD',
    );
    final service = FixtureDividendService(event);
    addTearDown(service.dispose);
    var registered = false;
    final key = GlobalKey<AnalysisPageState>();
    Future<void> update(DividendEstimateOverride v) async {
      var done = false;
      unawaited(
        SettingsService.setDividendEstimate(
          event.id,
          v,
        ).then((_) => done = true),
      );
      await waitForTestCondition(
        tester,
        () => done,
        description: '等待派息校正写入本地设置',
      );
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalysisPage(
            key: key,
            stocks: [stock()],
            dividends: const {},
            operations: const {},
            currency: 'USD',
            active: true,
            service: service,
            onCurrencyChanged: (_) {},
            onRegister: (_, _) => registered = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await update(
      const DividendEstimateOverride(
        shares: 10,
        taxRate: .2,
        amount: .123456789123,
        currency: 'USD',
      ),
    );
    expect(find.text(r'$1.23'), findsNWidgets(3));
    expect(find.text(L10n.t('analysisManuallyAdjusted')), findsOneWidget);
    await key.currentState!.refresh(force: true);
    await tester.pumpAndSettle();
    expect(find.text(r'$1.23'), findsNWidgets(3));
    await update(const DividendEstimateOverride(shares: 10, taxRate: .2));
    expect(find.text(r'$10.00'), findsNWidgets(3));
    expect(find.text(L10n.t('analysisManuallyAdjusted')), findsNothing);
    expect(registered, isFalse);
    await update(const DividendEstimateOverride());
  });
  for (final outcome in ['false', 'exception', 'invalid', 'success', 'menu']) {
    testWidgets('打开公告来源反馈失败且不误报成功：$outcome', (tester) async {
      tester.view.physicalSize = const Size(400, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      L10n.applyLanguage('zh');
      AppColors.applyBrightness(Brightness.light);
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      var launches = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            launches++;
            if (outcome == 'menu') {
              expect(call.arguments['url'], 'https://example.org/calendar');
            }
            if (outcome == 'exception') {
              throw PlatformException(code: 'launch_failed');
            }
            return outcome == 'success' || outcome == 'menu';
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final now = DateTime.now();
      final service = FixtureDividendService(
        DividendAnnouncement(
          symbol: 'AAPL',
          source: 'test',
          additionalSources: outcome == 'menu'
              ? const {'Calendar': 'https://example.org/calendar'}
              : const {},
          sourceUrl: outcome == 'invalid' ? 'invalid' : 'https://example.com',
          fetchedAt: now,
          paymentDate: now,
          amount: 1,
          currency: 'USD',
        ),
      );
      addTearDown(service.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: Scaffold(
            body: AnalysisPage(
              stocks: [stock(symbol: 'AAPL')],
              operations: const {},
              dividends: const {},
              currency: 'USD',
              active: true,
              service: service,
              onCurrencyChanged: (_) {},
              onRegister: (_, _) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(L10n.t('analysisDetails')));
      await tester.tap(find.text(L10n.t('analysisDetails')));
      await tester.pumpAndSettle();
      final source = find.text(L10n.t('analysisViewSource'));
      await tester.ensureVisible(source);
      await tester.tap(source);
      await tester.pumpAndSettle();
      if (outcome == 'menu') {
        expect(launches, 0);
        await tester.tap(find.text('Calendar'));
        await tester.pumpAndSettle();
      }
      expect(launches, outcome == 'invalid' ? 0 : 1);
      expect(
        find.text(L10n.t('proLinkError')),
        outcome == 'success' || outcome == 'menu'
            ? findsNothing
            : findsOneWidget,
      );
      expect(find.text(L10n.t('operationCompleted')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 2));
    });
  }
  for (final brightness in Brightness.values) {
    testWidgets('holdings profit uses sign before symbol in $brightness', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      L10n.applyLanguage('en');
      AppColors.applyBrightness(brightness);
      PrivacyService.instance.hideAmounts.value = false;
      final service = FixtureDividendService(
        DividendAnnouncement(
          symbol: 'AAPL',
          source: 'test',
          sourceUrl: 'https://example.com',
          fetchedAt: DateTime.now(),
        ),
      );
      addTearDown(service.dispose);
      for (final profit in [-339.36, 339.36]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: Scaffold(
              body: AnalysisPage(
                stocks: [
                  stock(symbol: 'AAPL', profit: profit),
                  stock(symbol: 'CLOSED', shares: 0, profit: 999),
                ],
                operations: const {},
                dividends: const {},
                currency: 'USD',
                active: true,
                onCurrencyChanged: (_) {},
                onRegister: (_, _) {},
                service: service,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.widgetWithText(AnalysisTab, L10n.t('analysisHoldings')),
        );
        await tester.tap(
          find.widgetWithText(AnalysisTab, L10n.t('analysisHoldings')),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(profit < 0 ? r'-$339.36' : r'+$339.36'),
          findsOneWidget,
        );
        expect(find.text(r'$-339.36'), findsNothing);
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('后续日程全部排在首位，默认 30 天，切换范围后按自然日筛选', (tester) async {
    tester.view.physicalSize = const Size(400, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    L10n.applyLanguage('zh');
    final now = DateTime.now();
    final events = [
      for (final offset in [1, 2, 3, 4, 6, 7, 29, 30, 179, 180, -1])
        DividendAnnouncement(
          symbol: 'AAPL',
          source: 'test',
          sourceUrl: 'https://example.com',
          fetchedAt: now,
          paymentDate: DateTime(now.year, now.month, now.day + offset),
          amount: .5,
          currency: 'USD',
        ),
    ];
    final service = FixtureDividendService(
      events.first,
      additional: events.skip(1).toList(),
    );
    addTearDown(service.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        home: Scaffold(
          body: AnalysisPage(
            stocks: [stock(symbol: 'AAPL')],
            operations: const {},
            dividends: const {},
            currency: 'USD',
            active: true,
            onCurrencyChanged: (_) {},
            onRegister: (_, _) {},
            service: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(AnalysisTab, L10n.t('analysisCalendar')),
    );
    await tester.pumpAndSettle();
    Finder cards() => find.descendant(
      of: find.byKey(const ValueKey('upcoming-announcements')),
      matching: find.byType(InkWell),
    );
    final rangeButtons = find.byWidgetPredicate(
      (widget) =>
          widget is FilterPill &&
          widget.key is ValueKey<String> &&
          (widget.key as ValueKey<String>).value.startsWith('upcoming-range-'),
    );
    expect(
      tester.widgetList<FilterPill>(rangeButtons).map((button) => button.label),
      [
        'marketAll',
        'profitRange7d',
        'profitRange30d',
        'profitRange180d',
      ].map((key) => L10n.t(key)),
    );
    expect(tester.widget<FilterPill>(rangeButtons.at(2)).selected, isTrue);
    final toolbar = tester.getRect(
      find.byKey(const ValueKey('calendar-toolbar')),
    );
    final summary = tester.getRect(
      find.byKey(const ValueKey('calendar-summary')),
    );
    final grid = tester.getRect(find.byKey(const ValueKey('calendar-grid')));
    expect(toolbar.top - summary.bottom, closeTo(AppLayout.sectionGap, .01));
    expect(grid.top - toolbar.bottom, closeTo(AppLayout.sectionGap, .01));
    final source = find.byKey(const ValueKey('income-filter'));
    final month = find.byKey(const ValueKey('calendar-week-toggle'));
    String day(int offset) {
      final d = DateUtils.addDaysToDate(now, offset);
      return '${d.year}/${d.month}/${d.day}';
    }

    final period = find.text('${day(0)} – ${day(29)}');
    final heading = find.text(L10n.t('analysisUpcoming'));
    expect(
      tester.getBottomLeft(rangeButtons.first).dy,
      lessThan(tester.getTopLeft(period).dy),
    );
    expect(
      tester.getBottomLeft(source).dy,
      lessThan(tester.getTopLeft(heading).dy),
    );
    expect(
      tester.getBottomLeft(heading).dy,
      lessThan(tester.getTopLeft(rangeButtons.first).dy),
    );
    expect(tester.getCenter(period).dx, lessThan(tester.getCenter(source).dx));
    expect(
      tester.getBottomLeft(source).dy,
      lessThan(tester.getTopLeft(month).dy),
    );
    expect(cards(), findsNWidgets(7));
    for (final (range, count) in [
      ('7', 5),
      ('180', 9),
      ('all', 10),
      ('30', 7),
    ]) {
      final button = find.byKey(ValueKey('upcoming-range-$range'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(cards(), findsNWidgets(count), reason: range);
      expect(
        find.text(
          range == 'all'
              ? '≥ ${day(0)}'
              : '${day(0)} – ${day(int.parse(range) - 1)}',
        ),
        findsOneWidget,
      );
    }
    await tester.tap(rangeButtons.at(1));
    await tester.pumpAndSettle();
    Future<void> chooseSource(String label) async {
      await tester.tap(source);
      await tester.pumpAndSettle();
      await tester.tap(find.text(L10n.t(label)).last);
      await tester.pumpAndSettle();
      expect(tester.widget<FilterPill>(rangeButtons.at(1)).selected, isTrue);
    }

    await chooseSource('incomeTermInterest');
    expect(cards(), findsNothing);
    await chooseSource('incomeDividends');
    expect(cards(), findsNWidgets(5));
    expect(service.requests, 1);
    expect(tester.takeException(), isNull);
  });
  for (final (width, height, scale) in [
    (320.0, 667.0, 1.0),
    (320.0, 667.0, 2.0),
    (1024.0, 768.0, 2.0),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('分析四页及详情适配黑白主题、小屏与大字：$width/$scale/$brightness', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, height);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        AppColors.applyBrightness(brightness);
        L10n.applyLanguage('zh');
        final now = DateTime.now(),
            security = stock(symbol: 'AAPL', shares: 40);
        final date = DateTime(now.year, now.month, now.day);
        final announcement = DividendAnnouncement(
          symbol: 'AAPL',
          source: 'Nasdaq',
          sourceUrl: 'https://www.nasdaq.com',
          fetchedAt: now,
          exDate: DateTime(now.year, now.month, 1),
          paymentDate: date,
          amount: .5,
          currency: 'USD',
        );
        final service = FixtureDividendService(announcement);
        addTearDown(service.dispose);
        final key = GlobalKey<AnalysisPageState>();
        DividendRecord? registered;
        DateTime? updatedAt;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            locale: const Locale('zh'),
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            supportedLocales: L10n.supportedLocales,
            home: Scaffold(
              body: AnalysisPage(
                key: key,
                stocks: [security],
                operations: {
                  'AAPL': [trade(shares: 40)],
                },
                dividends: {
                  'AAPL': [
                    DividendRecord(
                      date: DateTime(now.year, now.month, 1),
                      amount: .1,
                      shares: 40,
                      currency: 'USD',
                    ),
                  ],
                },
                currency: 'USD',
                active: true,
                onCurrencyChanged: (_) {},
                onRegister: (_, record) => registered = record,
                service: service,
                onDataUpdated: (time) => updatedAt = time,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(updatedAt, now);
        expect(
          tester
              .widget<AnalysisTab>(
                find.widgetWithText(AnalysisTab, L10n.t('analysisCalendar')),
              )
              .selected,
          isTrue,
        );
        await tester.ensureVisible(
          find.widgetWithText(AnalysisTab, L10n.t('analysisCalendar')),
        );
        await tester.tap(
          find.widgetWithText(AnalysisTab, L10n.t('analysisCalendar')),
        );
        await tester.pumpAndSettle();
        expect(find.text(L10n.t('analysisReceived')), findsWidgets);
        for (final label in [
          'analysisAnnual',
          'analysisHoldings',
          'dividendOverviewTitle',
          'analysisCalendar',
        ]) {
          await tester.ensureVisible(
            find.widgetWithText(AnalysisTab, L10n.t(label)),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(AnalysisTab, L10n.t(label)));
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<AnalysisTab>(
                  find.widgetWithText(AnalysisTab, L10n.t(label)),
                )
                .selected,
            isTrue,
          );
          await tester.pumpAndSettle();
          if (label == 'dividendOverviewTitle') {
            expect(
              tester
                  .widget<GlobalDividendPage>(find.byType(GlobalDividendPage))
                  .embedded,
              isTrue,
            );
            expect(find.byType(DividendHeader), findsOneWidget);
            expect(find.byType(AppBar), findsNothing);
          }
          expect(tester.takeException(), isNull);
        }
        final details = find.text(L10n.t('analysisDetails'));
        await tester.scrollUntilVisible(
          details,
          200,
          scrollable: find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(details);
        await tester.pumpAndSettle();
        await tester.tap(details);
        await tester.pumpAndSettle();
        expect(find.text(L10n.t('analysisSource')), findsOneWidget);
        final button = find.widgetWithText(
          FilledButton,
          L10n.t('analysisRegister'),
        );
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(registered?.announcementId, announcement.id);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
  for (final brightness in Brightness.values) {
    testWidgets('收益日历合计共用卡片，多行标签仍垂直居中：$brightness', (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      AppColors.applyBrightness(brightness);
      L10n.applyLanguage('de');
      final now = DateTime.now();
      final service = FixtureDividendService(
        DividendAnnouncement(
          symbol: 'AAPL',
          source: 'Nasdaq',
          sourceUrl: 'https://www.nasdaq.com',
          fetchedAt: now,
          paymentDate: now,
          amount: .5,
          currency: 'USD',
        ),
      );
      addTearDown(service.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          locale: const Locale('de'),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const [Locale('de')],
          home: Scaffold(
            body: AnalysisPage(
              stocks: [stock(symbol: 'AAPL')],
              operations: const {},
              dividends: const {},
              currency: 'USD',
              active: true,
              onCurrencyChanged: (_) {},
              onRegister: (_, _) {},
              service: service,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.widgetWithText(AnalysisTab, L10n.t('analysisCalendar')),
      );
      await tester.tap(
        find.widgetWithText(AnalysisTab, L10n.t('analysisCalendar')),
      );
      await tester.pumpAndSettle();
      final bodies = <Rect>[];
      final cards = <Rect>[];
      for (final label in ['analysisReceived', 'analysisAnnounced']) {
        final text = find.text(L10n.t(label)).first;
        final card = find
            .ancestor(of: text, matching: find.byType(Container))
            .first;
        final body = find
            .ancestor(of: text, matching: find.byType(Column))
            .first;
        final border = tester.getRect(card), content = tester.getRect(body);
        cards.add(border);
        bodies.add(content);
        expect(content.center.dy, closeTo(border.center.dy, .1));
        expect(content.top - border.top, greaterThanOrEqualTo(12));
      }
      expect(cards.first, cards.last);
      expect(bodies.first.right, lessThan(bodies.last.left));
      expect(bodies.first.height, isNot(closeTo(bodies.last.height, .1)));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      L10n.applyLanguage('zh');
    });
  }
  for (final brightness in Brightness.values) {
    testWidgets('分析添加股息使用统一选项分割线并打开所选股票：$brightness', (tester) async {
      L10n.applyLanguage('zh');
      AppColors.applyBrightness(brightness);
      final key = GlobalKey<AnalysisPageState>();
      String? selectedSymbol;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: Scaffold(
            body: AnalysisPage(
              key: key,
              stocks: [
                stock(symbol: 'AAA'),
                stock(symbol: 'BBB'),
              ],
              operations: const {},
              dividends: const {},
              currency: 'USD',
              active: false,
              onCurrencyChanged: (_) {},
              onRegister: (stock, record) {
                selectedSymbol = stock.symbol;
                expect(record, isNull);
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      key.currentState!.showAddDividendPicker();
      await tester.pumpAndSettle();
      expect(find.text('添加派息记录'), findsOneWidget);
      final options = find.byType(AppOptionList);
      expect(options, findsOneWidget);
      expect(
        find.descendant(of: options, matching: find.byType(AppDivider)),
        findsOneWidget,
      );
      final tiles = find.descendant(
        of: options,
        matching: find.byType(ListTile),
      );
      expect(tiles, findsNWidgets(2));
      await tester.tap(tiles.last);
      await tester.pumpAndSettle();
      expect(selectedSymbol, 'BBB');
      expect(find.byType(AppOptionList), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('四个底栏入口和独立添加按钮，按下不改变点击区域', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: FloatingBottomBar(
            selectedIndex: 0,
            labels: const ['分析', '股票', '加密货币', '资产', '添加'],
            onSelected: (_) {},
            onAdd: () {},
          ),
        ),
      ),
    );
    expect(findTooltip('添加'), findsOneWidget);
    for (final label in ['分析', '股票', '加密货币', '资产']) {
      expect(find.text(label), findsOneWidget);
    }
  });
  testWidgets('四入口英文大字在小屏保持添加按钮与胶囊等高', (tester) async {
    tester.view.physicalSize = const Size(320, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            bottomNavigationBar: FloatingBottomBar(
              selectedIndex: 0,
              labels: const ['Analysis', 'Stocks', 'Crypto', 'Assets', 'Add'],
              onSelected: (_) {},
              onAdd: () {},
            ),
          ),
        ),
      ),
    );
    final bar = find.byType(FloatingBottomBar);
    final capsule = tester.getRect(
      find.descendant(of: bar, matching: find.byType(ClipRRect)).first,
    );
    final add = tester.getRect(findTooltip('Add'));
    expect(capsule.height, closeTo(add.height, .1));
    expect(tester.takeException(), isNull);
  });
  testWidgets('月度收益点按在柱形附近显示金额，不使用底部提示', (tester) async {
    final now = DateTime.now();
    for (final brightness in [Brightness.light, Brightness.dark]) {
      final english = brightness == Brightness.dark;
      L10n.applyLanguage(english ? 'en' : 'zh');
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: Scaffold(
            body: AnalysisPage(
              stocks: [stock(symbol: 'AAPL')],
              operations: const {},
              dividends: {
                'AAPL': [
                  DividendRecord(
                    date: DateTime(now.year),
                    amount: 1,
                    shares: 10,
                    receivedAmount: 12.34,
                    currency: 'USD',
                  ),
                ],
              },
              currency: 'USD',
              active: false,
              onCurrencyChanged: (_) {},
              onRegister: (_, _) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(AnalysisTab, L10n.t('analysisAnnual')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('annual-year')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('annual-filters')));
      await tester.pumpAndSettle();
      expect(find.text(english ? 'Monthly earnings' : '月度收益'), findsOneWidget);
      final bar = find.byKey(const ValueKey('monthly-bar-0'));
      await tester.tap(bar);
      await tester.pumpAndSettle();
      final tip = find.textContaining('\n\$12.34', findRichText: true);
      expect(tip, findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.getRect(tip).bottom, lessThan(tester.getRect(bar).top));
      await tester.tap(find.byKey(const ValueKey('monthly-bar-11')));
      await tester.pumpAndSettle();
      expect(tip, findsNothing);
      expect(
        find.textContaining('\n\$0.00', findRichText: true),
        findsOneWidget,
      );
      PrivacyService.instance.hideAmounts.value = true;
      await tester.pumpAndSettle();
      expect(find.textContaining('\n\$0.00', findRichText: true), findsNothing);
      await tester.tap(bar);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('\n\$12.34', findRichText: true),
        findsNothing,
      );
      PrivacyService.instance.hideAmounts.value = false;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('隐藏金额同时隐藏年度图形与无障碍金额', (tester) async {
    L10n.applyLanguage('zh');
    final now = DateTime.now(), security = stock(symbol: 'AAPL');
    final service = FixtureDividendService(
      DividendAnnouncement(
        symbol: 'AAPL',
        source: 'test',
        sourceUrl: 'https://example.com',
        fetchedAt: now,
      ),
    );
    addTearDown(service.dispose);
    PrivacyService.instance.hideAmounts.value = true;
    addTearDown(() => PrivacyService.instance.hideAmounts.value = false);
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        home: Scaffold(
          body: AnalysisPage(
            stocks: [security],
            operations: const {},
            dividends: {
              'AAPL': [
                DividendRecord(
                  date: now,
                  amount: 1,
                  shares: 10,
                  currency: 'USD',
                ),
              ],
            },
            currency: 'USD',
            active: true,
            onCurrencyChanged: (_) {},
            onRegister: (_, _) {},
            service: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(AnalysisTab, L10n.t('analysisAnnual')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('annual-filters')));
    await tester.pumpAndSettle();
    expect(find.textContaining(r'$10'), findsNothing);
    expect(find.bySemanticsLabel(RegExp(r'\$10')), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
