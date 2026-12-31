import 'package:intl/intl.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/utils/currency_util.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String display(String number) {
    final symbols = NumberFormat.decimalPattern(L10n.intlLocale).symbols;
    return number.replaceAllMapped(
      RegExp(r'[.,]'),
      (m) => m[0] == '.' ? symbols.DECIMAL_SEP : symbols.GROUP_SEP,
    );
  }

  test('各语言的占比显示两位，冲突预览保留能区分原值的小数', () {
    addTearDown(() => L10n.applyLanguage('zh'));
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      expect(CurrencyUtil.formatRatio(1, 3), display('33.33%'));
      expect(CurrencyUtil.formatRatio(1, 4), display('25.00%'));
      expect(CurrencyUtil.formatRatio(0, 0), display('0.00%'));
      expect(CurrencyUtil.formatRatio(double.nan, 1), '—');
      expect(CurrencyUtil.formatExactDecimal(7), display('7.00'));
      expect(
        CurrencyUtil.formatExactDecimal(0.07, asPercent: true),
        display('7.00'),
      );
      expect(
        CurrencyUtil.formatExactDecimal(0.1234567, asPercent: true),
        display('12.34567'),
      );
      expect(CurrencyUtil.formatExactDecimal(1e-8), display('0.00000001'));
      expect(
        CurrencyUtil.formatExactDecimal(-1234.000012),
        display('-1,234.000012'),
      );
    }
  });

  test('份额最多四位，手续费、单价和汇率保留两到四位', () {
    expect(CurrencyUtil.formatQuantity(100), '100');
    expect(CurrencyUtil.formatQuantity(12.5), '12.5');
    expect(CurrencyUtil.formatQuantity(0), '0');
    expect(CurrencyUtil.formatQuantity(0.00123), '0.0012');
    expect(CurrencyUtil.formatQuantity(12.34567), '12.3457');
    expect(CurrencyUtil.formatQuantity(null), '—');
    expect(CurrencyUtil.formatFee(1.3, 'USD'), r'$1.30');
    expect(CurrencyUtil.formatFee(-1234.565, 'HKD'), r'-HK$1,234.565');
    expect(
      CurrencyUtil.formatFee(0.00251, 'USD', showPositiveSign: true),
      r'+$0.0025',
    );
    expect(CurrencyUtil.formatFee(0, 'CNY'), '¥0.00');
    expect(CurrencyUtil.formatPrice(12), '12.00');
    expect(CurrencyUtil.formatPrice(0.125), '0.125');
    expect(CurrencyUtil.formatPrice(0.0025), '0.0025');
    expect(CurrencyUtil.formatPrice(143.52001), '143.52');
    expect(CurrencyUtil.formatPrice(1234.99999), '1,235.00');
    expect(CurrencyUtil.formatRate(7.2), '7.20');
    expect(CurrencyUtil.formatRate(7.125), '7.125');
    expect(CurrencyUtil.formatRate(7.1256), '7.1256');
    expect(CurrencyUtil.formatMoney(-1234.5, 'USD', digits: 4), r'-$1,234.50');
    expect(
      CurrencyUtil.formatMoney(1234.125, 'HKD', digits: 4),
      r'HK$1,234.125',
    );
    expect(CurrencyUtil.formatMoney(0.0025, 'USD', digits: 4), r'$0.0025');
    expect(CurrencyUtil.formatRate(1), '1.00');
  });
  test('回填不分组、不补零，不因四位显示舍入或变成科学计数法', () {
    expect(CurrencyUtil.formatInput(10), '10');
    expect(CurrencyUtil.formatInput(1.25), '1.25');
    expect(CurrencyUtil.formatInput(1e-8), display('0.00000001'));
    for (final n in [
      1234567.89123456,
      -0.0000000000123456,
      1e24,
      1.2345678901234567,
    ]) {
      final raw = CurrencyUtil.formatInput(n);
      expect(raw, matches(RegExp(r'^-?\d+(?:\.\d+)?$')));
      expect(CurrencyUtil.parseInput(raw), n);
    }
  });
  test('各语言金额统一每三位分组，输入、价格、Decimal 精度和币种符号不变', () {
    addTearDown(() => L10n.applyLanguage('zh'));

    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      final formatted = display('1,234,567.89');
      final usd = CurrencyUtil.formatMoney(1234567.89, 'USD');
      expect(usd.replaceFirst(r'$', '').trim(), formatted);
      expect(CurrencyUtil.formatPrice(1234567.89), formatted);
      expect(CurrencyUtil.formatDecimal(1234567.89, grouped: true), formatted);
      expect(
        CurrencyUtil.moneyFromNumericText('-1234567.89000001', 'USD'),
        '-${usd.replaceFirst(formatted, "${formatted}000001")}',
      );
      expect(CurrencyUtil.formatInput(1234567.89), '1234567.89');
    }
    L10n.applyLanguage('zh');
    expect(
      CurrencyUtil.formatMoney(139227.69, 'USD', compact: true),
      r'$139,227.69',
    );
    expect(CurrencyUtil.formatRate(1234.5), '1234.50');
    expect(
      CurrencyUtil.moneyFromNumericText('12345678901234567890.00000001', 'USD'),
      r'$12,345,678,901,234,567,890.00000001',
    );
  });
}
