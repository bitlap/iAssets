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

  test('首页时间区分本地当天和跨日，尊重设备地区及 24 小时设置', () {
    final initial = L10n.deviceLocale;
    addTearDown(() => L10n.deviceLocale = initial);
    L10n.applyLanguage('zh');
    L10n.deviceLocale = const Locale('en', 'US');
    final time = DateTime(2026, 12, 17, 15, 7).toUtc();
    final today = DateTime(2026, 12, 17, 19);
    final nextDay = DateTime(2026, 12, 18);
    expect(
      AppDateTime.headerTime(time, use24Hour: false, now: today),
      DateFormat.jm('en_US').format(time.toLocal()),
    );
    expect(AppDateTime.headerTime(time, use24Hour: true, now: today), '15:07');
    expect(
      AppDateTime.headerTime(time, use24Hour: true, now: nextDay),
      '12/17/2026 15:07',
    );
    L10n.deviceLocale = const Locale('zh', 'GB');
    expect(
      AppDateTime.headerTime(time, use24Hour: false, now: nextDay),
      '17/12/2026 15:07',
    );
  });

  test('待核对按设备地区显示业务日期，界面语言和时区不改变年月日', () {
    final previous = L10n.deviceLocale;
    addTearDown(() => L10n.deviceLocale = previous);
    L10n.applyLanguage('zh');
    final date = DateTime.utc(2026, 12, 17, 23, 59);
    for (final (device, expected) in [
      (const Locale('zh', 'CN'), '2026/12/17'),
      (const Locale('en', 'US'), '12/17/2026'),
      (const Locale('en', 'GB'), '17/12/2026'),
      (const Locale('zh', 'GB'), '17/12/2026'),
      (const Locale('de', 'DE'), '17.12.2026'),
      (const Locale('zh', 'DE'), '17.12.2026'),
      (const Locale('en', 'JP'), '2026/12/17'),
      (
        const Locale.fromSubtags(
          languageCode: 'zh',
          scriptCode: 'Hant',
          countryCode: 'HK',
        ),
        DateFormat.yMd('zh_HK').format(date),
      ),
      (const Locale('zz', 'ZZ'), '2026/12/17'),
    ]) {
      L10n.deviceLocale = device;
      expect(
        AppDateTime.regionalDate(date),
        expected,
        reason: device.toString(),
      );
      expect(AppDateTime.date(date), '2026/12/17');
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
