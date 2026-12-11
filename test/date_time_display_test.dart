import 'package:assets/l10n/l10n.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

void main() {
  setUpAll(() => initializeDateFormatting());
  tearDown(() => L10n.applyLanguage('zh'));

  test('33语言更新时间遵循日期顺序、时制与本地时区，详情保留秒', () {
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
