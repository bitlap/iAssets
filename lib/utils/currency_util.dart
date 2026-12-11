import 'package:intl/intl.dart';
import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/utils/market_util.dart';
import '../services/exchange_rate_service.dart';

/// 货币格式化与转换工具（数据源来自 ExchangeRateService）
class CurrencyUtil {
  /// 获取货币符号
  static String getSymbol(String currency) {
    switch (currency) {
      case 'CNY':
        return '¥';
      case 'CNH':
        return '¥';
      case 'USD':
        return '\$';
      case 'HKD':
        return 'HK\$';
      case 'EUR':
        return '€';
      case 'GBP':
        return '£';
      default:
        return currency;
    }
  }

  /// 带货币符号的金额统一按「正负号、货币符号、绝对值」排列。
  /// 数字本身仍沿用当前语言的小数及缩写规则，不影响无货币符号的格式化。
  static String formatMoney(
    double value,
    String currency, {
    int digits = 2,
    bool compact = false,
    bool showPositiveSign = false,
    String symbolSeparator = '',
  }) {
    if (!value.isFinite) return '—';
    final sign = value.isNegative
        ? '-'
        : showPositiveSign && value > 0
        ? '+'
        : '';
    final number = compact
        ? formatCompact(value.abs())
        : formatDecimal(value.abs(), digits: digits);
    return '$sign${getSymbol(currency)}$symbolSeparator$number';
  }

  /// 为 Decimal 或精度回退产生的 ASCII 数字添加货币符号，不转为 double。
  static String moneyFromNumericText(String number, String currency) {
    final signed = number.startsWith('-') || number.startsWith('+');
    final sign = signed ? number[0] : '';
    final magnitude = signed ? number.substring(1) : number;
    return '$sign${getSymbol(currency)}${localizeNumericText(magnitude)}';
  }

  /// 精确数字文本仅替换显示分隔符和数字字形，避免 Decimal 转 double 丢失精度。
  static String localizeNumericText(String number) {
    if (!RegExp(r'^[+-]?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?$').hasMatch(number)) {
      return number;
    }
    final symbols = NumberFormat.decimalPattern(L10n.intlLocale).symbols;
    final zero = symbols.ZERO_DIGIT.runes.single;
    return number.split('').map((character) {
      if (character == '.') return symbols.DECIMAL_SEP;
      final code = character.codeUnitAt(0);
      return code >= 48 && code <= 57
          ? String.fromCharCode(zero + code - 48)
          : character;
    }).join();
  }

  /// 格式化价格显示（统一4位小数）
  static String formatRate(double? rate) {
    return rate == null || !rate.isFinite
        ? '—'
        : formatDecimal(rate, digits: 4);
  }

  /// Form controllers use ungrouped ASCII numbers, independent of UI language.
  static String formatInput(double value, {int digits = 4}) =>
      value.isFinite ? value.toStringAsFixed(digits) : '';

  static double? parseInput(String text) {
    final value = double.tryParse(text);
    return value != null && value.isFinite ? value : null;
  }

  /// Locale-aware display only; persisted values and numeric inputs stay numeric.
  static String formatDecimal(double value, {int digits = 2}) {
    if (!value.isFinite) return '—';
    final pattern = digits == 0 ? '0' : '0.${'0' * digits}';
    return NumberFormat(pattern, L10n.intlLocale).format(value);
  }

  /// Keep existing Chinese/English thresholds; use local compact notation elsewhere.
  static String formatCompact(
    double value, {
    String Function(double)? formatBase,
  }) {
    if (!value.isFinite) return '—';
    if (formatBase == null &&
        !const {
          L10n.langZh,
          L10n.langZhHant,
          L10n.langEn,
        }.contains(L10n.currentLang)) {
      if (value.abs() < 100000) return formatDecimal(value);
      final formatter = NumberFormat.compact(locale: L10n.intlLocale)
        ..maximumFractionDigits = 2;
      return formatter.format(value);
    }
    final fmt = formatBase ?? (v) => formatDecimal(v);
    final fmtAbbr = formatBase ?? _fmtAbbr;
    if (L10n.currentLang == L10n.langZh) {
      if (value.abs() >= 100000000) {
        return '${fmtAbbr(value / 100000000)}${AppConfig.suffixYi}';
      }
      if (value.abs() >= 1000000) {
        return '${fmtAbbr(value / 10000)}${AppConfig.suffixWan}';
      }
      return fmt(value);
    }
    if (value.abs() >= 1000000000) {
      return '${fmtAbbr(value / 1000000000)}B';
    }
    if (value.abs() >= 1000000) {
      return '${fmtAbbr(value / 1000000)}M';
    }
    if (value.abs() >= 100000) {
      return '${fmtAbbr(value / 1000)}K';
    }
    return fmt(value);
  }

  /// 美式缩写数值格式：最多 2 位小数并去除尾随零（300.00K → 300K，1.50M → 1.5M）
  static String _fmtAbbr(double v) {
    final s = v.toStringAsFixed(2);
    if (s.endsWith('.00')) {
      return s.substring(0, s.length - 3);
    }
    if (s.endsWith('0')) {
      return s.substring(0, s.length - 1);
    }
    return s;
  }

  /// 根据市场类型返回对应币种
  static String currencyForMarket(String marketType) =>
      MarketUtil.currencyForMarket(marketType);

  /// 将金额从源币种转换为目标币种（以 USD 为中间货币）
  static double convertCurrency(
    double amount,
    String fromCurrency,
    String toCurrency,
  ) {
    return tryConvertCurrency(amount, fromCurrency, toCurrency) ?? double.nan;
  }

  /// 无真实汇率时返回 null，让估值页面明确标记无法估值。
  static double? tryConvertCurrency(
    double amount,
    String fromCurrency,
    String toCurrency,
  ) {
    if (!amount.isFinite) return null;
    if (amount == 0) return 0;
    final rate = ExchangeRateService().cachedConversionRate(
      fromCurrency,
      toCurrency,
    );
    return rate == null ? null : amount * rate;
  }
}
