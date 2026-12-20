import 'package:intl/intl.dart';

import '../l10n/l10n.dart';

/// 日期顺序和时制跟随应用语言。时间戳转本地时区，业务日期保留原年月日。
class AppDateTime {
  AppDateTime._();

  static String get datePattern => DateFormat.yMd(L10n.intlLocale).pattern!;
  static String get timestampPattern =>
      DateFormat.yMd(L10n.intlLocale).add_jm().pattern!;

  static String date(DateTime value) =>
      DateFormat.yMd(L10n.intlLocale).format(value);

  /// 首页最近更新按本地时间判断是否跨日，避免把旧行情误读为今天。
  static String headerTime(DateTime value, {DateTime? now}) {
    final local = value.toLocal();
    final today = (now ?? DateTime.now()).toLocal();
    final sameDay =
        local.year == today.year &&
        local.month == today.month &&
        local.day == today.day;
    return sameDay ? time(local) : timestamp(local);
  }

  /// 提醒设置保存的是一天中的分钟数，不对应某个带时区的时刻。
  static String timeOfDay(int minutes) =>
      DateFormat.jm(L10n.intlLocale)
          .format(DateTime.utc(2000, 1, 1, minutes ~/ 60, minutes % 60));

  static bool get uses24HourFormat =>
      DateFormat.jm(L10n.intlLocale).pattern!.contains('H');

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
