import 'dart:convert';
import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/asset_activity.dart';
import 'package:assets/models/deposit_term.dart';
import 'package:assets/services/backup_service.dart';
import 'package:assets/services/deposit_reminders.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/utils/currency_exposure.dart';
import 'package:assets/widgets/analysis/analysis_page.dart';
import 'package:assets/widgets/analysis/income_review_sheet.dart';
import 'package:assets/widgets/asset/asset_header.dart';
import 'package:assets/widgets/asset/reminder_page.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import 'support/core_fixtures.dart';
import 'support/pro_fixtures.dart';

TimeDeposit term({bool auto = false, String id = 'term'}) => TimeDeposit(
  id: id,
  name: 'A bank',
  currency: 'USD',
  principal: 10000,
  annualRate: 3,
  startDate: DateTime(2022, 1, 31),
  durationMonths: 6,
  autoRenew: auto,
);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storage;
  setUpAll(() async {
    await initializeDateFormatting();
    storage = await initializeTestStorage();
    await SettingsService.reload();
    await setTestPro();
    L10n.applyLanguage('en');
  });
  tearDownAll(() async {
    await storage.delete(recursive: true);
  });
  test(
    'maturity includes interest only and reconstructs every elapsed term once',
    () {
      final d = term(auto: true);
      final next = d.renewedThrough(DateTime(2023, 8));
      final change = AssetActivity.changes([d], [next]);
      final list = DepositTerm.collect([next], [...change, ...change]);
      expect(list.length, 4);
      expect(list.where((t) => t.current).length, 1);
      expect(list.first.amount, 150);
      expect(list[1].amount, closeTo(152.25, .001));
      expect(list[2].capitalized, true);
      expect(list.last.date, next.endDate);
      expect(
        () => list.last.record(10, next.endDate, false, next.startDate),
        throwsArgumentError,
      );
      expect(
        () => list.first.record(double.nan, d.endDate, false, next.startDate),
        throwsArgumentError,
      );
      expect(
        () => list.first.record(2, DateTime(2024), false, next.startDate),
        throwsArgumentError,
      );
    },
  );
  test(
    'a newly imported overdue deposit keeps every intervening term',
    () async {
      final now = DateTime.now();
      final d = term(auto: true)
        ..startDate = DateTime(now.year - 1, now.month, 1);
      await IcloudStorage.saveAssets(
        [d],
        restoredActivity: [],
        requireSuccess: true,
      );
      final terms = await IcloudStorage.loadDepositTerms();
      expect(terms.length, 3);
      expect(terms.first.date, d.endDate);
      expect(terms.where((t) => t.renewed).length, 2);
      expect(terms.last.current, true);
    },
  );
  test('income correction is unique and survives rollover, deletion and backup, without changing balances', () async {
    final d = term();
    await IcloudStorage.saveAssets(
      [d],
      restoredActivity: [],
      requireSuccess: true,
    );
    final pending = (await IcloudStorage.loadDepositTerms()).single;
    final paid = d.endDate.add(const Duration(days: 1));
    await IcloudStorage.recordInterest(pending, 142.1234, paid, false);
    final actual = (await IcloudStorage.loadDepositTerms()).single;
    expect(actual.date, paid);
    expect(actual.amount, 142.1234);
    await expectLater(
      IcloudStorage.recordInterest(pending, 444, paid, false),
      throwsStateError,
    );
    await IcloudStorage.recordInterest(actual, 151, paid, true);
    expect((await IcloudStorage.loadAssets()).single.toJson(), d.toJson());
    await IcloudStorage.saveAssets([
      TimeDeposit.fromJson({
        ...d.toJson(),
        'startDate': d.endDate.toIso8601String(),
        'principal': 10151.0,
      }),
    ]);
    final renewed = await IcloudStorage.loadDepositTerms();
    expect(renewed.length, 2);
    expect(renewed.first.paid, true);
    expect(renewed.first.current, false);
    expect(renewed.first.amount, 151);
    final backup = await BackupService.exportAll();
    await IcloudStorage.saveAssets([]);
    expect((await IcloudStorage.loadDepositTerms()).single.amount, 151);
    await IcloudStorage.saveAssets([], restoredActivity: []);
    expect(await IcloudStorage.loadDepositTerms(), isEmpty);
    expect(
      await BackupService.importAll(
        jsonDecode(jsonEncode(backup)),
        throwOnError: true,
      ),
      true,
    );
    expect((await IcloudStorage.loadDepositTerms()).first.amount, 151);
    final malformed = jsonDecode(jsonEncode(backup)) as Map<String, dynamic>;
    (malformed['assetActivity'] as List).firstWhere(
      (x) => x['action'] == 'interest',
    )['after']['interest'] = -1;
    expect(await BackupService.importAll(malformed), false);
    expect((await IcloudStorage.loadDepositTerms()).first.amount, 151);
  });
  test('reminders respect privacy, device defaults, same-day grouping, local rules and cancellations', () {
    final s = ReminderSettings();
    final a = term(), b = term(id: 'second', auto: true), c = term(id: 'third');
    final list = [a, b, c];
    final now = DateTime(2022, 7, 27);
    expect(s.enabled, isTrue);
    expect(s.rule, (days: 3, sameDay: false));
    expect(s.alerts(list, now).map((a) => a.time), [
      DateTime(2022, 7, 28, 9),
      DateTime(2022, 7, 28, 9),
    ]);
    expect(s.alerts(list, DateTime(2022, 7, 29)), isEmpty);
    s.rule = (days: 3, sameDay: true);
    final alerts = s.alerts(list, now);
    expect(alerts.length, 4);
    expect(alerts.first.time, DateTime(2022, 7, 28, 9));
    expect(alerts.last.time, DateTime(2022, 7, 31, 9));
    final requests = DepositReminders.requests(alerts);
    expect(requests.length, 2);
    expect(requests.first['body'], contains('(2)'));
    expect(
      (requests.first['dates'] as String).split(','),
      unorderedEquals([DepositReminders.target(a), DepositReminders.target(c)]),
    );
    expect(
      requests.first['dates'],
      isNot(contains(DepositReminders.target(b))),
    );
    expect(jsonEncode(requests), isNot(contains(a.name)));
    expect(jsonEncode(requests), isNot(contains('10000')));
    s.overrides[b.id] = (days: 1, sameDay: false);
    s.overrides[a.id] = null;
    final copy = s.copy();
    expect(copy.alerts(list, now).map((a) => a.time.day), [28, 30, 31]);
    expect(copy.alerts(list, DateTime(2022, 7, 31, 9)), isEmpty);
    expect(copy.alerts([], now), isEmpty);
    expect(copy.alerts([b], now).single.time.day, 30);
    copy.enabled = false;
    expect(copy.alerts(list, now), isEmpty);
  });
  for (final grant in [true, false]) {
    test(
      'first open requests once, preserves settings and schedules only with permission ($grant)',
      () async {
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final now = DateTime.now();
        final deposit = term()..startDate = DateTime(now.year, now.month, 1);
        await IcloudStorage.saveAssets(
          [deposit],
          restoredActivity: [],
          requireSuccess: true,
        );
        String? raw;
        var authorized = false;
        var requests = 0;
        List pending = [];
        messenger.setMockMethodCallHandler(DepositReminders.channel, (
          call,
        ) async {
          switch (call.method) {
            case 'read':
              return raw;
            case 'write':
              raw = call.arguments;
              return null;
            case 'authorized':
              return authorized;
            case 'request':
              requests++;
              return authorized = grant;
            case 'schedule':
              pending = call.arguments;
              return null;
            default:
              throw UnimplementedError();
          }
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(
            DepositReminders.channel,
            null,
          ),
        );
        final service = DepositReminders();
        await Future.wait([service.start(), service.start()]);
        await DepositReminders().start();
        expect(requests, 1);
        expect(raw, ReminderSettings().encode());
        expect(pending.length, grant ? 1 : 0);
        authorized = true;
        await service.start();
        final due = deposit.endDate;
        expect(
          DateTime.parse(pending.single['time']),
          DateTime(due.year, due.month, due.day - 3, 9),
        );
        final custom = ReminderSettings()
          ..minutes = 600
          ..rule = (days: 7, sameDay: true)
          ..overrides[deposit.id] = (days: 1, sameDay: true);
        await service.save(custom);
        await service.start();
        expect(raw, custom.encode());
        expect(pending, hasLength(2));
        custom.enabled = false;
        await service.save(custom);
        authorized = false;
        await service.start();
        expect(requests, 1);
        expect(raw, custom.encode());
        expect(pending, isEmpty);
      },
    );
  }
  test(
    'a successful save replaces the schedule and a failed save restores it',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final now = DateTime.now();
      final deposit = term()..startDate = DateTime(now.year, now.month, 1);
      await IcloudStorage.saveAssets(
        [deposit],
        restoredActivity: [],
        requireSuccess: true,
      );
      String? raw;
      bool authorized = true, fail = false;
      List pending = [];
      messenger.setMockMethodCallHandler(DepositReminders.channel, (
        call,
      ) async {
        switch (call.method) {
          case 'read':
            return raw;
          case 'authorized':
            return authorized;
          case 'schedule':
            pending = call.arguments;
            return null;
          case 'write':
            if (fail) throw StateError('write failed');
            raw = call.arguments;
            return null;
          default:
            throw UnimplementedError();
        }
      });
      addTearDown(
        () =>
            messenger.setMockMethodCallHandler(DepositReminders.channel, null),
      );
      final service = DepositReminders();
      final s = ReminderSettings()..rule = (days: 3, sameDay: true);
      final disabled = ReminderSettings()..enabled = false;
      await service.save(s);
      expect(pending, hasLength(2));
      fail = true;
      await expectLater(service.save(disabled), throwsA(anything));
      expect(pending, hasLength(2));
      expect((await service.read()).enabled, true);
      fail = false;
      authorized = false;
      await service.save(s);
      expect(pending, isEmpty);
      authorized = true;
      await service.save(s);
      expect(pending, hasLength(2));
      await service.save(disabled);
      expect(pending, isEmpty);
      expect((await service.read()).enabled, false);
    },
  );
  test('exposure uses original denominations and excludes closed shares and crypto from USD', () {
    final groups = CurrencyExposure.group(
      [CashAccount(id: 'c', currency: 'CNY', balance: 700), term()],
      [
        stock(value: 100),
        stock(shares: 0, value: 100),
        stock(currency: 'CNY', value: 700),
      ],
      'USD',
      90,
    );
    expect(groups.length, 3);
    expect(groups.first.original, 10250);
    expect(groups.first.sensitivity('USD'), isNull);
    expect(groups[1].original, 1400);
    expect(groups[1].converted, 200);
    expect(groups[1].sensitivity('USD'), 2);
    expect(groups.last.code, isNull);
    expect(groups.last.sensitivity('USD'), isNull);
    final missing = CurrencyExposure.group(
      [CashAccount(id: 'e', currency: 'XYZ', balance: 10)],
      [],
      'USD',
      0,
    ).single;
    expect(missing.original, 10);
    expect(missing.converted.isNaN, true);
    expect(missing.sensitivity('USD'), isNull);
  });
  Widget host(Widget child, {double scale = 1}) => MaterialApp(
    key: UniqueKey(),
    theme: AppTheme.data(AppColors.isDark ? Brightness.dark : Brightness.light),
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: L10n.languages.values.map((v) => v.locale),
    locale: L10n.languages[L10n.currentLang]?.locale,
    builder: (context, w) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: w!,
    ),
    home: Scaffold(body: child),
  );
  Widget page(List<DepositTerm> terms) => AnalysisPage(
    stocks: const [],
    operations: const {},
    dividends: const {},
    currency: 'USD',
    active: true,
    loadTerms: () async => terms,
    onCurrencyChanged: (_) {},
    onRegister: (_, _) {},
  );
  final now = DateTime.now();
  testWidgets('31 种语言窄屏大字下，待核对空状态可以切换时间并打开较早记录', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final previous = L10n.currentLang;
    addTearDown(() => L10n.applyLanguage(previous));
    final day = DateUtils.dateOnly(now);
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      await tester.pumpWidget(host(const SizedBox.shrink(), scale: 1.65));
      await tester.pumpAndSettle();
      var opened = false;
      final result = showIncomeReview(
        tester.element(find.byType(Scaffold)),
        () => [
          (
            date: DateUtils.addDaysToDate(day, -181),
            source: IncomeSource.interest,
            row: (_) => const Text('Deposit'),
            open: () async {
              opened = true;
            },
          ),
        ],
        day,
      );
      await tester.pumpAndSettle();
      expect(find.text(IncomeRange.days30.label), findsOneWidget, reason: lang);
      final empty = find.text(L10n.t('incomeReviewEmpty'));
      await tester.ensureVisible(empty);
      await tester.pumpAndSettle();
      expect(empty.hitTestable(), findsOneWidget, reason: lang);
      final source = find.byKey(const ValueKey('income-review-source'));
      await tester.ensureVisible(source);
      await tester.pumpAndSettle();
      await tester.tap(source);
      await tester.pumpAndSettle();
      final interest = find.text(IncomeSource.interest.label).last;
      await tester.ensureVisible(interest);
      await tester.pumpAndSettle();
      await tester.tap(interest);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: source,
          matching: find.text(IncomeSource.interest.label),
        ),
        findsOneWidget,
        reason: lang,
      );
      final choice = find.byKey(const ValueKey('income-review-range-all'));
      await tester.ensureVisible(choice);
      await tester.pumpAndSettle();
      await tester.tap(choice);
      await tester.pumpAndSettle();
      expect(empty, findsNothing, reason: lang);
      final period = find.text(
        '≤ ${DateFormat.yMd(L10n.intlLocale).format(DateUtils.addDaysToDate(day, -1))}',
      );
      final menuLabel = find.descendant(
        of: source,
        matching: find.text(IncomeSource.interest.label),
      );
      expect(
        tester.getTopLeft(period).dy - tester.getBottomLeft(choice).dy,
        greaterThanOrEqualTo(AppLayout.sectionGap - .01),
        reason: lang,
      );
      final card = find
          .ancestor(of: find.text('Deposit'), matching: find.byType(Container))
          .first;
      expect(
        tester.getTopLeft(card).dy - tester.getBottomLeft(menuLabel).dy,
        greaterThanOrEqualTo(AppLayout.sectionGap - .01),
        reason: lang,
      );
      await tester.ensureVisible(find.text('Deposit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Deposit'));
      await tester.pumpAndSettle();
      // 点开记录不关闭待核对弹窗，关闭后 future 才结束。
      expect(find.byType(AppFormSheet), findsOneWidget, reason: lang);
      expect(opened, isTrue, reason: lang);
      await tester.tap(find.byIcon(Icons.close).hitTestable().last);
      await tester.pumpAndSettle();
      expect(find.byType(AppFormSheet), findsNothing, reason: lang);
      await result;
      expect(tester.takeException(), isNull, reason: lang);
    }
  });
  testWidgets('窄屏大字长译文下待核对弹窗保留关闭按钮和滚动区', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    L10n.applyLanguage('it');
    addTearDown(() => L10n.applyLanguage('en'));
    final recent = term()
      ..startDate = DateTime(now.year, now.month - 6, now.day - 10);
    await tester.pumpWidget(host(page([DepositTerm(recent)]), scale: 1.45));
    await drainTestStorage(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('income-review')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final list = find.descendant(
      of: find.byType(AppFormSheet),
      matching: find.byType(ListView),
    );
    expect(tester.getSize(list).height, greaterThan(44));
    expect(
      tester.widget<ListView>(list).physics,
      isA<NeverScrollableScrollPhysics>(),
    );
    final note = find.text(L10n.t('incomeReviewHint'));
    await tester.ensureVisible(note);
    await tester.pumpAndSettle();
    expect(note.hitTestable(), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(L10n.t('incomeReviewHint'))).dy,
      greaterThan(tester.getBottomLeft(list).dy),
    );
    await tester.tap(find.byIcon(Icons.close).hitTestable().last);
    await tester.pumpAndSettle();
    expect(find.byType(AppFormSheet), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('跨月待核对存款登记后保留零笔入口，跳转到实际结息日', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final past = term(id: 'past')
      ..startDate = DateTime(now.year, now.month - 7, 1);
    await tester.runAsync(
      () async => IcloudStorage.saveAssets([past], restoredActivity: []),
    );
    await tester.pumpWidget(
      host(
        AnalysisPage(
          stocks: const [],
          operations: const {},
          dividends: const {},
          currency: 'USD',
          active: true,
          loadTerms: IcloudStorage.loadDepositTerms,
          onCurrencyChanged: (_) {},
          onRegister: (_, _) {},
        ),
      ),
    );
    await drainTestStorage(tester);
    await tester.pumpAndSettle();
    final entry = find.byKey(const ValueKey('income-review'));
    final zero = find.descendant(
      of: entry,
      matching: find.text(L10n.t('incomeEntryCount').replaceAll('{n}', '0')),
    );
    expect(zero, findsOneWidget);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('incomeReviewEmpty')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('income-review-range-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(past.name));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('term-register')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '117.25');
    await tester.pump();
    await tester.tap(find.text(L10n.t('btnSave')).last);
    await drainTestStorage(tester);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(zero, findsOneWidget);
    expect(find.text(r'$117.25'), findsWidgets);
    expect(find.text(past.name), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox.shrink());
  });
  final today = term()
    ..durationMonths = 48
    ..startDate = DateTime(now.year - 4, now.month, now.day);
  testWidgets(
    'a deposit-only account can register, review and edit, unchanged save is disabled',
    (tester) async {
      tester.view.physicalSize = const Size(420, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(
        () async => IcloudStorage.saveAssets([today], restoredActivity: []),
      );
      await tester.pumpWidget(
        host(
          AnalysisPage(
            stocks: const [],
            operations: const {},
            dividends: const {},
            currency: 'USD',
            active: true,
            loadTerms: IcloudStorage.loadDepositTerms,
            onCurrencyChanged: (_) {},
            onRegister: (_, _) {},
          ),
        ),
      );
      await drainTestStorage(tester);
      await tester.pumpAndSettle();
      final review = find.byKey(const ValueKey('income-review'));
      expect(
        find.descendant(
          of: review,
          matching: find.text(
            L10n.t('incomeEntryCount').replaceAll('{n}', '0'),
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('incomeReviewEmpty')), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close).hitTestable().last);
      await tester.pumpAndSettle();

      Future<void> open() async {
        await tester.tap(
          find.byKey(ValueKey('income-${DepositTerm(today).id}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('term-register')));
        await tester.pumpAndSettle();
      }

      await open();
      await tester.enterText(find.byType(TextField), '123');
      await tester.pump();
      await tester.tap(find.text(L10n.t('btnSave')).last);
      await drainTestStorage(tester);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text(r'$123.00'), findsWidgets);
      await open();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '123',
      );
      expect(
        tester.widget<AppSheetForm>(find.byType(AppSheetForm)).confirmEnabled,
        false,
      );
      await tester.enterText(find.byType(TextField), '130.75');
      await tester.pump();
      expect(
        tester.widget<AppSheetForm>(find.byType(AppSheetForm)).confirmEnabled,
        true,
      );
      await tester.tap(find.text(L10n.t('btnSave')).last);
      await drainTestStorage(tester);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text(r'$130.75'), findsWidgets);
      expect(find.text(r'$123.00'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('收益日历的星期标题、月首和折叠周一起跟随应用语言', (tester) async {
    final previous = L10n.currentLang;
    addTearDown(() => L10n.applyLanguage(previous));
    for (final (language, start) in [('zh', 1), ('en', 0), ('de', 1)]) {
      L10n.applyLanguage(language);
      await tester.pumpWidget(host(page([DepositTerm(term())])));
      await drainTestStorage(tester);
      await tester.pumpAndSettle();
      final state = tester.state<AnalysisPageState>(find.byType(AnalysisPage));
      // 2026 年 2 月从周日开始，覆盖月初需要补空白格的情况。
      await state.openMaturities({'2026-02-01@missing'});
      await tester.pumpAndSettle();
      final calendar = MaterialLocalizations.of(
        tester.element(find.byType(AnalysisPage)),
      );
      Finder day(int number) {
        final date = DateFormat.yMMMMEEEEd(L10n.intlLocale)
            .format(DateTime(2026, 2, number));
        return find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == date,
        );
      }

      final first = day(1);
      // 英语和德语的周六、周日都可能缩写为 S。
      final labels = find.text(calendar.narrowWeekdays[0]);
      final sunday = start == 0 ? labels.first : labels.last;
      expect(
        tester.getCenter(first).dx,
        closeTo(tester.getCenter(sunday).dx, 1),
        reason: language,
      );
      final monday = find.text(calendar.narrowWeekdays[1]).first;
      expect(
        tester.getCenter(monday).dx < tester.getCenter(sunday).dx,
        start == 1,
      );
      expect(first, findsOneWidget);
      expect(
        day(2),
        start == 0 ? findsOneWidget : findsNothing,
        reason: language,
      );
      expect(day(8), findsNothing);
      final toggle = find.byKey(const ValueKey('calendar-week-toggle'));
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(day(8), findsOneWidget);
      expect(day(28), findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(first, findsOneWidget);
      expect(day(8), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('到期提醒与时间选择器按应用语言显示，不受设备时制影响', (tester) async {
    final previous = L10n.currentLang;
    addTearDown(() => L10n.applyLanguage(previous));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final settings = ReminderSettings()..minutes = 15 * 60 + 7;
    messenger.setMockMethodCallHandler(
      DepositReminders.channel,
      (call) async => call.method == 'read' ? settings.encode() : true,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(DepositReminders.channel, null),
    );
    addTearDown(tester.platformDispatcher.clearAlwaysUse24HourTestValue);
    for (final (language, use24, expected) in [
      ('en', false, '3:07\u202fPM'),
      ('zh', true, '15:07'),
      ('zh_Hant', false, '下午3:07'),
      ('de', true, '15:07'),
    ]) {
      L10n.applyLanguage(language);
      tester.platformDispatcher.alwaysUse24HourFormatTestValue = !use24;
      await tester.pumpWidget(host(ReminderPage(loadDeposits: () async => [])));
      await tester.pumpAndSettle();
      final field = find.text(expected).first;
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.tap(field);
      await tester.pumpAndSettle();
      final picker = tester.element(find.byType(TimePickerDialog));
      expect(
        MediaQuery.alwaysUse24HourFormatOf(picker),
        use24,
        reason: language,
      );
      expect(
        find.text(MaterialLocalizations.of(picker).postMeridiemAbbreviation),
        use24 ? findsNothing : findsWidgets,
        reason: language,
      );
      Navigator.of(picker).pop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets(
    'permission denied shows inactive switch and returns from system settings',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var granted = false;
      var opened = 0;
      messenger.setMockMethodCallHandler(DepositReminders.channel, (
        call,
      ) async {
        switch (call.method) {
          case 'read':
            return ReminderSettings().encode();
          case 'authorized':
            return granted;
          case 'schedule':
          case 'write':
            return null;
          case 'settings':
            opened++;
            return true;
          default:
            throw UnimplementedError();
        }
      });
      addTearDown(
        () =>
            messenger.setMockMethodCallHandler(DepositReminders.channel, null),
      );
      await tester.pumpWidget(host(const ReminderPage()));
      await drainTestStorage(tester);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isFalse);
      expect(find.text(L10n.t('reminderAllow')), findsOneWidget);
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(opened, 0);
      await tester.tap(find.text(L10n.t('notificationSettings')));
      await tester.pumpAndSettle();
      expect(opened, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      granted = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await drainTestStorage(tester);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isTrue);
      expect(find.text(L10n.t('reminderAllow')), findsNothing);
      expect(find.text('3'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch).at(1)).value, isFalse);
    },
  );
  testWidgets('small screens, large type, both themes, all locales', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 620);
    addTearDown(tester.view.reset);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      DepositReminders.channel,
      (call) async =>
          call.method == 'read' ? ReminderSettings().encode() : true,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(DepositReminders.channel, null),
    );
    for (final (i, lang) in L10n.languages.keys.indexed) {
      L10n.applyLanguage(lang);
      AppColors.applyBrightness(i.isEven ? Brightness.light : Brightness.dark);
      for (final w in [
        page([DepositTerm(today)]),
        const ReminderPage(),
        AssetHeader(
          totalAssets: today.totalValue + 100,
          stockTotalValue: 0,
          currency: 'USD',
          totalsByType: const {},
          assets: [
            today,
            CashAccount(id: 'c', currency: 'CNY', balance: 700),
          ],
        ),
      ]) {
        await tester.pumpWidget(host(w, scale: 1.65));
        await drainTestStorage(tester);
        await tester.pumpAndSettle();
        if (w is AssetHeader) {
          await tester.tap(find.text(L10n.t('assetPositionRatioLabel')));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text(L10n.t('fxCurrency')));
          await tester.pumpAndSettle();
          await tester.tap(find.text(L10n.t('fxCurrency')));
          await tester.pumpAndSettle();
          final cny = find.byKey(const ValueKey('currency-group-CNY'));
          await tester.ensureVisible(cny);
          await tester.pumpAndSettle();
          final ratio =
              '${(10000 / (today.totalValue + 100)).toStringAsFixed(2)}%';
          expect(
            find.descendant(of: cny, matching: find.text(ratio)),
            findsOneWidget,
            reason: lang,
          );
          await tester.tap(cny);
          await tester.pumpAndSettle();
          expect(find.text(L10n.t('fxScenario')), findsOneWidget);
          expect(find.text('CNY / USD  +1.00%'), findsOneWidget, reason: lang);
          expect(find.text('CNY / USD  -1.00%'), findsOneWidget, reason: lang);
          expect(find.text(ratio), findsOneWidget, reason: lang);
        }
        expect(tester.takeException(), isNull, reason: lang);
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
  }, timeout: const Timeout(Duration(minutes: 4)));
}
