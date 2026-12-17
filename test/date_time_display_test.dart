import 'dart:ui' show Locale;

import 'package:assets/l10n/l10n.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

void main() {
  setUpAll(() => initializeDateFormatting());
  tearDown(() => L10n.applyLanguage('zh'));

  test('所有语言更新时间遵循日期顺序、时制与本地时区，详情保留秒', () {
    final instant = DateTime.utc(2026, 12, 11, 0, 7, 59);
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      final local = instant.toLocal();
      expect(
        formatRefreshTime(instant),
        DateFormat.yMd(L10n.intlLocale).add_jm().format(local),
        reason: language,
      );
      expect(
        AppDateTime.timestamp(instant, seconds: true),
        DateFormat.yMd(L10n.intlLocale).add_jms().format(local),
        reason: language,
      );
      expect(
        AppDateTime.time(instant),
        DateFormat.jm(L10n.intlLocale).format(local),
        reason: language,
      );
    }
  });

  test('英语与德语分别使用当地日期顺序和时制', () {
    final local = DateTime(2026, 12, 11, 15, 7, 59);
    L10n.applyLanguage('en');
    expect(formatRefreshTime(local), '12/11/2026 3:07\u202fPM');
    expect(
      AppDateTime.timestamp(local, seconds: true),
      '12/11/2026 3:07:59\u202fPM',
    );
    L10n.applyLanguage('de');
    expect(formatRefreshTime(local), '11.12.2026 15:07');
    L10n.applyLanguage('zh');
    expect(formatRefreshTime(local), '2026/12/11 15:07');
  });

  test('首页、记录和提醒按应用语言显示，同一天省略日期，跨日保留日期', () {
    final previous = L10n.deviceLocale;
    addTearDown(() => L10n.deviceLocale = previous);
    final local = DateTime(2026, 12, 17, 15, 7);
    final instant = local.toUtc();
    final nextDay = DateTime(2026, 12, 18);
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      final clock = DateFormat.jm(L10n.intlLocale).format(local);
      final full = DateFormat.yMd(L10n.intlLocale).add_jm().format(local);
      for (final device in [
        const Locale('en', 'GB'),
        const Locale('zh', 'CN'),
      ]) {
        L10n.deviceLocale = device;
        expect(
          AppDateTime.headerTime(instant, now: local),
          clock,
          reason: language,
        );
        expect(
          AppDateTime.headerTime(instant, now: nextDay),
          full,
          reason: language,
        );
        expect(AppDateTime.timeOfDay(15 * 60 + 7), clock, reason: language);
        expect(
          AppDateTime.uses24HourFormat,
          !DateFormat.jm(L10n.intlLocale).pattern!.contains('a'),
          reason: language,
        );
      }
    }
  });

  test('设备地区不覆盖简中、繁中和英文的日期顺序与时制', () {
    final previous = L10n.deviceLocale;
    addTearDown(() => L10n.deviceLocale = previous);
    L10n.deviceLocale = const Locale('en', 'GB');
    final instant = DateTime(2026, 12, 17, 15, 7);
    final nextDay = DateTime(2026, 12, 18);
    L10n.applyLanguage('zh');
    expect(AppDateTime.headerTime(instant, now: nextDay), '2026/12/17 15:07');
    L10n.applyLanguage('zh_Hant');
    expect(AppDateTime.headerTime(instant, now: nextDay), '2026/12/17 下午3:07');
    for (final language in ['en', L10n.langSystem]) {
      L10n.applyLanguage(language);
      expect(
        AppDateTime.headerTime(instant, now: nextDay),
        '12/17/2026 3:07\u202fPM',
      );
      expect(
        AppDateTime.date(DateTime.utc(2026, 12, 17, 23, 59)),
        '12/17/2026',
      );
    }
  });

  test('派息日与存入日仅格式化年月日，不随UTC时区换日', () {
    final calendarDate = DateTime.utc(2026, 12, 11);
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      expect(
        AppDateTime.date(calendarDate),
        DateFormat.yMd(L10n.intlLocale).format(DateTime(2026, 12, 11)),
        reason: language,
      );
    }
  });
}
