import 'package:assets/widgets/stock/market_hours_page.dart';
import 'package:assets/widgets/common/market_time_display.dart';
import 'package:assets/utils/market_hours.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/utils/market_util.dart';
import 'package:assets/widgets/common/stock_trading_hours.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/core_fixtures.dart';

void main() {
  test('时区按交易所当地日期自动切换，设备时差支持半小时', () {
    final winter = DateTime.utc(2026, 1, 15, 16),
        summer = DateTime.utc(2026, 7, 15, 16);
    expect(
      MarketTimeDisplay.exchange('America/New_York', winter),
      contains('UTC−05:00'),
    );
    expect(
      MarketTimeDisplay.exchange('America/New_York', summer),
      contains('UTC−04:00'),
    );
    expect(
      MarketTimeDisplay.exchange('Europe/London', summer),
      contains('UTC+01:00'),
    );
    expect(MarketTimeDisplay.offset(const Duration(minutes: 330)), 'UTC+05:30');
    expect(
      MarketTimeDisplay.preview('America/New_York', (
        open: 570,
        close: 960,
      ), winter),
      startsWith(AppDateTime.timestamp(DateTime.utc(2026, 1, 15, 14, 30))),
    );
  });
  final weekend = DateTime.utc(2026, 12, 27, 16);
  final us = stock();
  final hk = stock(currency: 'HKD')
      .copyWith(secid: '116.00700', marketType: MarketUtil.exchangeHK);
  Future<void> render(
    WidgetTester tester,
    List<StockModel> holdings, {
    String lang = 'zh',
    DateTime? now,
  }) async {
    L10n.applyLanguage(lang);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(
              size: Size(250, 600),
              textScaler: TextScaler.linear(1.5),
            ),
            child: Directionality(
              textDirection: ['ar', 'he'].contains(lang)
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: SizedBox(
                width: 250,
                child: SingleChildScrollView(
                  child: StockTradingHours(
                    holdings,
                    now: now ?? weekend,
                    key: ValueKey(lang),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  tearDown(() => L10n.applyLanguage('zh'));
  testWidgets(
    'only held markets, one schedule per market, half-day close and next open in device time',
    (tester) async {
      await render(tester, [stock(custom: true), stock(shares: 0)]);
      expect(find.text(L10n.t('stockTradingHours')), findsNothing);
      await render(tester, [us, us.openIn('b'), hk, stock(custom: true)]);
      expect(find.text(L10n.t('marketUS')), findsNothing);
      await tester.tap(find.text(L10n.t('stockTradingHours')));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('marketUS')), findsOneWidget);
      expect(find.text(L10n.t('marketHK')), findsOneWidget);
      expect(find.textContaining(L10n.t('stockNextOpen')), findsNWidgets(2));
      final start = DateTime.utc(2026, 12, 24, 14, 30);
      final end = DateTime.utc(2026, 12, 24, 18);
      expect(find.textContaining(AppDateTime.timestamp(start)), findsOneWidget);
      expect(find.textContaining(AppDateTime.timestamp(end)), findsOneWidget);
      expect(find.text(L10n.t('marketOpenTime')), findsNWidgets(2));
      expect(find.text(L10n.t('marketCloseTime')), findsNWidgets(2));
      expect(
        find.textContaining(
          AppDateTime.timestamp(DateTime.utc(2026, 12, 28, 14, 30)),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('帮助默认折叠，多个市场可独立上下滑动，重新展开回到首项', (tester) async {
    final title = find.text(L10n.t('stockTradingHours'));
    final list = find.byKey(const ValueKey('trading-hours-markets'));
    await render(tester, [
      us,
      hk,
      us.copyWith(marketType: MarketUtil.exchangeJPX),
      us.copyWith(marketType: MarketUtil.exchangeLSE),
    ]);
    expect(list, findsNothing);
    Future<void> toggle() async {
      await tester.tap(title);
      await tester.pumpAndSettle();
    }

    await toggle();
    final first = find.text(L10n.t('marketUS')).hitTestable();
    final last = find.text(L10n.t('marketUK')).hitTestable();
    final origin = tester.getTopLeft(title);
    expect(first, findsOneWidget);
    expect(last, findsNothing);
    await tester.dragUntilVisible(
      last,
      list,
      const Offset(0, -74),
      maxIteration: 30,
    );
    await tester.pumpAndSettle();
    expect(first, findsNothing);
    expect(last, findsOneWidget);
    await tester.drag(list, const Offset(0, -1400));
    await tester.pumpAndSettle();
    expect(
      find.text(L10n.t('stockNextOpen')).last.hitTestable(),
      findsOneWidget,
    );
    expect(tester.getTopLeft(title), origin);
    await tester.drag(list, const Offset(0, 1400));
    await tester.pumpAndSettle();
    expect(first, findsOneWidget);
    await tester.drag(list, const Offset(0, -1400));
    await tester.pumpAndSettle();
    await toggle();
    expect(list, findsNothing);
    await toggle();
    expect(first, findsOneWidget);
    await toggle();
    await render(tester, [us]);
    await toggle();
    expect(first, findsOneWidget);
    expect(list, findsNothing);
  });
  testWidgets(
    'next open after US daylight saving transition fits narrow localized layouts',
    (tester) async {
      for (final lang in L10n.languages.keys) {
        await render(
          tester,
          [us],
          lang: lang,
          now: DateTime.utc(2026, 3, 8, 16),
        );
        await tester.tap(find.text(L10n.t('stockTradingHours')));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            AppDateTime.timestamp(DateTime.utc(2026, 3, 9, 13, 30)),
          ),
          findsOneWidget,
          reason: lang,
        );
        expect(tester.takeException(), isNull, reason: lang);
      }
    },
  );

  testWidgets('设置显示六个市场，恢复默认后才能保存，窄屏大字体不溢出', (tester) async {
    const zone = 'America/New_York';
    MarketHours.apply({
      MarketHours.key(zone): [600, 900],
    });
    addTearDown(() => MarketHours.apply({}));
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 700),
              textScaler: TextScaler.linear(1.45),
            ),
            child: Align(
              child: SizedBox(
                width: 320,
                child: MarketHoursPage(key: ValueKey(lang)),
              ),
            ),
          ),
        ),
      );
      for (final p in MarketHours.presets.values) {
        expect(find.text(L10n.t(p.label)), findsOneWidget);
      }
      await tester.ensureVisible(find.text(L10n.t('marketUS')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(L10n.t('marketUS')));
      await tester.pumpAndSettle();
      expect(find.text(AppDateTime.timeOfDay(600)), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      final reset = find.text(L10n.t('marketHoursReset'));
      await tester.ensureVisible(reset);
      await tester.pumpAndSettle();
      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(find.text(AppDateTime.timeOfDay(570)), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull, reason: lang);
    }
  });

  testWidgets('选取时间后校验同日先后关系，错误时不允许保存', (tester) async {
    L10n.applyLanguage('zh');
    await tester.pumpWidget(const MaterialApp(home: MarketHoursPage()));
    await tester.tap(find.text(L10n.t('marketUS')));
    await tester.pumpAndSettle();
    Future<void> pick(String label, int hour) async {
      await tester.tap(find.text(L10n.t(label)));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(TimePickerDialog)))
          .pop(TimeOfDay(hour: hour, minute: 0));
      await tester.pumpAndSettle();
    }

    await pick('marketOpenTime', 17);
    expect(find.text(L10n.t('marketHoursInvalid')), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await pick('marketCloseTime', 18);
    expect(find.text(L10n.t('marketHoursInvalid')), findsNothing);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
    expect(MarketHours.get('America/New_York'), (open: 570, close: 960));
  });
}
