import 'dart:ui' show Locale;

import 'package:assets/l10n/l10n.dart';
import 'package:assets/l10n/hong_kong.dart';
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

  test('大陆及香港按地区显示日期，香港手选繁中和跟随系统一致', () {
    final previous = L10n.deviceLocale;
    addTearDown(() => L10n.deviceLocale = previous);
    final at = DateTime(2026, 12, 17, 15, 7);
    L10n.deviceLocale = const Locale('zh', 'CN');
    L10n.applyLanguage(L10n.langSystem);
    expect(AppDateTime.timestamp(at), '2026/12/17 15:07');
    expect(L10n.t('sectionCurrency'), '显示币种');
    for (final pref in [L10n.langSystem, L10n.langZhHant]) {
      L10n.deviceLocale = Locale(pref == L10n.langSystem ? 'zh' : 'en', 'HK');
      L10n.applyLanguage(pref);
      expect(L10n.followSystem, pref == L10n.langSystem);
      expect(L10n.currentLang, L10n.langZhHant);
      expect(L10n.supportedLocales, contains(L10n.currentLocale));
      expect(AppDateTime.timestamp(at), '17/12/2026 下午3:07');
      expect(L10n.t('sectionCurrency'), '顯示貨幣');
      expect(L10n.t('searchStockCode'), '股份代號');
      expect(L10n.allStockAccounts, '全部戶口');
      expect(L10n.t('cryptoAll'), '全部帳戶');
      expect(L10n.exchangeAccount, '交易帳戶');
      expect(L10n.t('profitCloseBackfilled'), '收市價');
    }
    L10n.applyLanguage(L10n.langZh);
    expect(L10n.t('searchStockCode'), '股票代码');
    L10n.deviceLocale = const Locale('zh', 'TW');
    L10n.applyLanguage(L10n.langSystem);
    expect(AppDateTime.timestamp(at), '2026/12/17 下午3:07');
    expect(L10n.t('searchStockCode'), '股票代碼');
  });

  test('香港地区文案只覆盖现有字段，保留所有参数', () {
    final base = L10n.translations[L10n.langZhHant]!;
    List<String> args(String value) =>
        RegExp(r'[{]\w+[}]').allMatches(value).map((m) => m[0]!).toList()
          ..sort();
    for (final entry in hongKongText.entries) {
      expect(base, contains(entry.key));
      expect(args(entry.value), args(base[entry.key]!), reason: entry.key);
    }
  });

  test('手选语言沿用对应格式，跟随系统区分英美日期及时制', () {
    final previous = L10n.deviceLocale;
    addTearDown(() => L10n.deviceLocale = previous);
    L10n.deviceLocale = const Locale('en', 'GB');
    final instant = DateTime(2026, 12, 17, 15, 7);
    final nextDay = DateTime(2026, 12, 18);
    L10n.applyLanguage('zh');
    expect(AppDateTime.headerTime(instant, now: nextDay), '2026/12/17 15:07');
    L10n.applyLanguage('zh_Hant');
    expect(AppDateTime.headerTime(instant, now: nextDay), '2026/12/17 下午3:07');
    L10n.applyLanguage('en');
    expect(
      AppDateTime.headerTime(instant, now: nextDay),
      '12/17/2026 3:07\u202fPM',
    );
    L10n.applyLanguage(L10n.langSystem);
    expect(AppDateTime.headerTime(instant, now: nextDay), '17/12/2026 15:07');
    for (final country in ['GB', 'IE', 'CA', 'AU', 'NZ', 'US']) {
      L10n.deviceLocale = Locale('en', country);
      L10n.applyLanguage(L10n.langSystem);
      expect(L10n.currentLang, 'en');
      expect(L10n.currentLocale, L10n.deviceLocale);
      expect(L10n.supportedLocales, contains(L10n.currentLocale));
      expect(
        AppDateTime.date(instant),
        DateFormat.yMd('en_$country').format(instant),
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
