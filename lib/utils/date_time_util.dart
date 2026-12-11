import 'package:intl/intl.dart';

import '../l10n/l10n.dart';

/// 展示遵循应用语言；时间戳转本地时区，业务日期保留原年月日。
class AppDateTime {
  AppDateTime._();

  static String get datePattern => DateFormat.yMd(L10n.intlLocale).pattern!;
  static String get timestampPattern =>
      DateFormat.yMd(L10n.intlLocale).add_jm().pattern!;

  static String date(DateTime value) =>
      DateFormat.yMd(L10n.intlLocale).format(value);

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
