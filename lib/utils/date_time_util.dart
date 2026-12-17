import 'package:intl/intl.dart';

import '../l10n/l10n.dart';

/// 默认跟随应用语言。时间戳转本地时区，业务日期保留原年月日。
class AppDateTime {
  AppDateTime._();

  static String get datePattern => DateFormat.yMd(L10n.intlLocale).pattern!;
  static String get timestampPattern =>
      DateFormat.yMd(L10n.intlLocale).add_jm().pattern!;

  static String date(DateTime value) =>
      DateFormat.yMd(L10n.intlLocale).format(value);

  // intl 对部分地区只收录语言代码，例如德国的日期格式在 de 下。
  static const _regionalDefaults = {
    'BD': 'bn',
    'CZ': 'cs',
    'DE': 'de',
    'DK': 'da',
    'FI': 'fi',
    'FR': 'fr',
    'GR': 'el',
    'ID': 'id',
    'IL': 'he',
    'IT': 'it',
    'JP': 'ja',
    'KR': 'ko',
    'NL': 'nl',
    'PL': 'pl',
    'RO': 'ro',
    'RU': 'ru',
    'SA': 'ar',
    'SE': 'sv',
    'TH': 'th',
    'TR': 'tr',
    'UA': 'uk',
    'VN': 'vi',
  };

  static String get _regionalLocale {
    final device = L10n.deviceLocale;
    final region = device.countryCode;
    final fallback = L10n.intlLocale;
    if (region != null) {
      // intl 按语言和地区提供短日期，去掉 zh_Hant_HK 等标识中的文字代码。
      final local = '${device.languageCode}_$region';
      if (DateFormat.localeExists(local)) {
        return local;
      }
      // 设备语言与地区可能不同，例如中文界面搭配英国地区。
      final regional =
          _regionalDefaults[region] ??
          DateFormat.allLocalesWithSymbols()
              .where((locale) => locale.endsWith('_$region'))
              .firstOrNull;
      if (regional != null) return regional;
    }
    return Intl.verifiedLocale(
          device.toString(),
          DateFormat.localeExists,
          onFailure: (_) => fallback,
        ) ??
        fallback;
  }

  /// 业务日期保留原年月日。
  static String regionalDate(DateTime value) =>
      DateFormat.yMd(_regionalLocale).format(value);

  /// 首页最近更新按本地时间判断是否跨日，避免把旧行情误读为今天。
  static String headerTime(
    DateTime value, {
    required bool use24Hour,
    DateTime? now,
  }) {
    final local = value.toLocal();
    final today = (now ?? DateTime.now()).toLocal();
    final sameDay =
        local.year == today.year &&
        local.month == today.month &&
        local.day == today.day;
    final locale = _regionalLocale;
    if (sameDay) {
      return (use24Hour ? DateFormat.Hm(locale) : DateFormat.jm(locale)).format(
        local,
      );
    }
    final format = DateFormat.yMd(locale);
    if (use24Hour) {
      format.add_Hm();
    } else {
      format.add_jm();
    }
    return format.format(local);
  }

  static String timestamp(DateTime value, {bool seconds = false}) {
    final format = DateFormat.yMd(L10n.intlLocale);
    if (seconds) {
      format.add_jms();
    } else {
      format.add_jm();
    }
    return format.format(value.toLocal());
  }

  static String time(DateTime value) =>
      DateFormat.jm(L10n.intlLocale).format(value.toLocal());
}
