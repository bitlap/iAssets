import '../../utils/currency_util.dart';

/// Suppress signed zero after rounding without changing the underlying totals.
double visibleAmount(double value) => value.abs() < .005 ? 0 : value;

String signedPercent(double value, {int digits = 2}) {
  if (!value.isFinite) return '—';
  final rounded = digits == 2 ? visibleAmount(value) : value;
  return "${rounded > 0 ? '+' : ''}${CurrencyUtil.formatDecimal(rounded, digits: digits)}%";
}
