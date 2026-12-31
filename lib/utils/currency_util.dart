import 'package:decimal/decimal.dart';
import 'package:intl/intl.dart';
import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/utils/market_util.dart';

import '../services/exchange_rate_service.dart';

/// 货币格式化与转换工具（数据源来自 ExchangeRateService）
class CurrencyUtil {
  /// Display only. Never use the language preference to select a currency.
  static String get numberLocale {
    if (!L10n.followSystem) return L10n.intlLocale;
    return switch (L10n.deviceLocale.countryCode) {
      null => L10n.intlLocale,
      'BR' => 'pt_BR',
      'ID' => 'id_ID',
      'TR' => 'tr_TR',
      'VN' => 'vi_VN',
      'IL' => 'he_IL',
      'BD' => 'bn_BD',
      'DE' => 'de_DE',
      'AT' => 'de_AT',
      'FR' => 'fr_FR',
      'CA' when L10n.deviceLocale.languageCode == 'fr' => 'fr_CA',
      'CZ' => 'cs_CZ',
      'GR' => 'el_GR',
      'RO' => 'ro_RO',
      'RU' => 'ru_RU',
      'UA' => 'uk_UA',
      'HU' => 'hu_HU',
      'BG' => 'bg_BG',
      'SK' => 'sk_SK',
      'HR' => 'hr_HR',
      'LV' => 'lv_LV',
      'LT' => 'lt_LT',
      'SI' => 'sl_SI',
      'EE' => 'et_EE',
      'IT' => 'it_IT',
      'ES' => 'es_ES',
      'NL' => 'nl_NL',
      'PT' => 'pt_PT',
      'PL' => 'pl_PL',
      'SE' => 'sv_SE',
      'FI' => 'fi_FI',
      'DK' => 'da_DK',
      'NO' => 'nb_NO',
      'BE' => L10n.deviceLocale.languageCode == 'nl' ? 'nl_BE' : 'fr_BE',
      _ => 'en_US',
    };
  }

  static final _patterns = <String, NumberFormat>{};
  static NumberFormat get _pattern => _patterns.putIfAbsent(
    numberLocale,
    () => NumberFormat.simpleCurrency(locale: numberLocale),
  );

  static String _money(
    String sign,
    String currency,
    String number,
    String gap,
  ) {
    final symbol = getSymbol(currency);
    if (_pattern.positiveSuffix.isNotEmpty) {
      final separator = _pattern.positiveSuffix.startsWith('\u00a0')
          ? '\u00a0'
          : '';
      return '$sign$number$separator$symbol';
    }
    final separator = gap.isEmpty && _pattern.positivePrefix.endsWith('\u00a0')
        ? '\u00a0'
        : gap;
    return '$sign$symbol$separator$number';
  }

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

  /// 保留货币标识，按手动选择的语言或系统地区决定前置或后置。
  static String formatMoney(
    double value,
    String currency, {
    int digits = 2,
    bool compact = false,
    bool grouped = true,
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
        ? formatCompact(value.abs(), grouped: grouped)
        : formatDecimal(value.abs(), digits: digits, grouped: grouped);
    return _money(sign, currency, number, symbolSeparator);
  }

  /// 为 Decimal 或精度回退产生的 ASCII 数字添加货币符号，不转为 double。
  static String moneyFromNumericText(
    String number,
    String currency, {
    bool grouped = true,
  }) {
    final signed = number.startsWith('-') || number.startsWith('+');
    final sign = signed ? number[0] : '';
    final magnitude = signed ? number.substring(1) : number;
    return _money(
      sign,
      currency,
      localizeNumericText(magnitude, grouped: grouped),
      '',
    );
  }

  /// 直接为精确数字文本的整数部分分组，保留小数精度和科学计数法。
  static String localizeNumericText(String number, {bool grouped = false}) {
    if (!RegExp(r'^[+-]?\d+(?:\.\d+)?$').hasMatch(number)) {
      return number;
    }
    final point = number.indexOf('.');
    final end = point < 0 ? number.length : point;
    final start = number.startsWith('-') || number.startsWith('+') ? 1 : 0;
    final symbols = _pattern.symbols;
    if (!grouped || end - start <= 3) {
      return number.replaceFirst('.', symbols.DECIMAL_SEP);
    }
    final result = StringBuffer();
    for (var i = 0; i < end; i++) {
      if (i > start && (end - i) % 3 == 0) result.write(symbols.GROUP_SEP);
      result.write(number[i]);
    }
    result.write(number.substring(end).replaceFirst('.', symbols.DECIMAL_SEP));
    return result.toString();
  }

  /// 单价和净值保留两到四位小数，整数部分每三位分组。
  static String formatPrice(double? value) =>
      value == null ? '—' : formatDecimal(value, digits: 4, grouped: true);

  /// 汇率保留两到四位小数，不作金额分组。
  static String formatRate(double? rate) {
    return rate == null || !rate.isFinite
        ? '—'
        : formatDecimal(rate, digits: 4);
  }

  // Align with exact decimal text and editable fields, which use ASCII digits.
  static String _decimal(String pattern, num value) {
    final formatter = NumberFormat(pattern, numberLocale);
    final zero = formatter.symbols.ZERO_DIGIT.codeUnitAt(0);
    final text = formatter.format(value);
    if (zero == 48) return text;
    return String.fromCharCodes(
      text.codeUnits.map(
        (unit) => unit >= zero && unit < zero + 10 ? unit - zero + 48 : unit,
      ),
    );
  }

  /// 股数与份额最多四位，不在整数后补零。
  static String formatQuantity(double? value) =>
      value == null || !value.isFinite ? '—' : _decimal('0.####', value);

  /// 仅为独立股数加单位。选择词形时使用界面上可见的数量，正负号不参与判断。
  static String formatStockShares(double shares, {String sign = ''}) {
    if (!shares.isFinite) return '—';
    final number = formatQuantity(shares);
    final count = num.parse(
      number.replaceFirst(_pattern.symbols.DECIMAL_SEP, '.'),
    ).abs();
    final text = '$sign$number';
    // 右到左界面中将交易符号与数字作为一个从左到右的片段。
    final label = L10n.isRtl && sign.isNotEmpty ? '\u2066$text\u2069' : text;
    return L10n.stockShareCount(count).replaceAll('{count}', label);
  }

  /// 手续费显示两到四位，沿用金额的正负号和币种前缀。
  static String formatFee(
    double value,
    String currency, {
    bool showPositiveSign = false,
  }) => formatMoney(
    value,
    currency,
    digits: 4,
    showPositiveSign: showPositiveSign,
  );

  /// 冲突比对和多笔公告的明细至少显示两位，额外的小数不能因舍入而丢失。
  static String formatExactDecimal(
    num value, {
    bool asPercent = false,
    bool grouped = true,
  }) {
    if (!value.isFinite) return '—';
    final decimal = Decimal.parse(value.toString()).shift(asPercent ? 2 : 0);
    final text = decimal.scale < 2
        ? decimal.toStringAsFixed(2)
        : decimal.toString();
    return localizeNumericText(text, grouped: grouped);
  }

  /// 资产分类、币种分布和持仓分析共用占比格式。
  static String formatRatio(double value, double total) {
    if (!total.isFinite || !value.isFinite) return '—';
    final percent = total <= 0 ? 0.0 : value / total * 100;
    return '${formatDecimal(percent)}%';
  }

  /// 输入框回填可还原原值的十进制文本。展开科学计数法，不按显示位数舍入。
  static String formatInput(double value) {
    if (!value.isFinite) return '';
    final raw = value.toString();
    if (raw.contains('e')) return Decimal.parse(raw).toString();
    return raw.endsWith('.0') ? raw.substring(0, raw.length - 2) : raw;
  }

  static double? parseInput(String text) {
    final value = double.tryParse(text);
    return value != null && value.isFinite ? value : null;
  }

  /// 使用地区分组和小数符号，保留半角数字。
  static String formatDecimal(
    double value, {
    int digits = 2,
    bool grouped = false,
  }) {
    if (!value.isFinite) return '—';
    final integer = grouped ? '#,##0' : '0';
    // 单价、汇率和手续费的第三、四位只在有值时显示。校正时的更高精度仍按指定值展示。
    final pattern = switch (digits) {
      0 => integer,
      4 => '$integer.00##',
      _ => '$integer.${'0' * digits}',
    };
    return _decimal(pattern, value);
  }

  /// 简体中文摘要使用万、亿，其他语言使用 K、M、B。
  static String formatCompact(
    double value, {
    String Function(double)? formatBase,
    bool grouped = true,
  }) {
    if (!value.isFinite) return '—';
    final fmt = formatBase ?? (v) => formatDecimal(v, grouped: grouped);
    final fmtAbbr =
        formatBase ??
        (double v) => localizeNumericText(_fmtAbbr(v), grouped: grouped);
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
