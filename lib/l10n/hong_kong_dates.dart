import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Flutter 通过 zh_Hant_HK 选择繁体控件，但 intl 的日期表使用 zh_HK。
/// 分开指定，避免日历周首日和日期输入顺序回退为简中。
class HongKongDates extends LocalizationsDelegate<MaterialLocalizations> {
  const HongKongDates();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'zh' &&
      locale.scriptCode == 'Hant' &&
      locale.countryCode == 'HK';

  @override
  Future<MaterialLocalizations> load(Locale locale) {
    const region = 'zh_HK';
    return SynchronousFuture(
      getMaterialTranslation(
        locale,
        DateFormat.y(region),
        DateFormat.yMd(region),
        DateFormat.yMMMd(region),
        DateFormat.MMMEd(region),
        DateFormat.yMMMMEEEEd(region),
        DateFormat.yMMMM(region),
        DateFormat.MMMd(region),
        NumberFormat.decimalPattern(region),
        NumberFormat('00', region),
      )!,
    );
  }

  @override
  bool shouldReload(HongKongDates old) => false;
}
