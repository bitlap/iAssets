import 'package:material_ui/material_ui.dart';

import '../widgets/common/app_colors.dart';
import 'currency_util.dart';

/// 涨跌显示工具：按用户偏好显示涨跌色，零值灰显。
class ProfitUtil {
  static const double _zeroThreshold = 0.0001;

  /// 是否约等于零
  static bool isZero(double value) => value.abs() < _zeroThreshold;

  /// 涨跌颜色：正值使用涨色 / 负值使用跌色 / 零值灰显。
  static Color colorOf(double value) {
    if (!value.isFinite || isZero(value)) return AppColors.textTertiary;
    return value > 0 ? AppColors.rise : AppColors.fall;
  }

  /// 涨跌符号：正 "+" / 负 "-" / 零 ""
  static String signOf(double value) {
    if (!value.isFinite || isZero(value)) return '';
    return value > 0 ? '+' : '-';
  }

  /// 带符号的金额（+123.45）
  static String amount(double value) => !value.isFinite
      ? '—'
      : '${signOf(value)}${CurrencyUtil.formatCompact(value.abs())}';

  /// 带符号的百分比（+1.23%）
  static String percent(double value, {int digits = 2}) => !value.isFinite
      ? '—'
      : '${signOf(value)}${CurrencyUtil.formatDecimal(value.abs(), digits: digits)}%';
}
