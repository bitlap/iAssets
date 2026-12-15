import 'package:assets/l10n/l10n.dart';
import 'package:assets/utils/currency_util.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('各语言金额统一每三位分组，输入、价格、Decimal 精度和币种符号不变', () {
    addTearDown(() => L10n.applyLanguage('zh'));
    const formatted = '1,234,567.89';
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      expect(CurrencyUtil.formatMoney(1234567.89, 'USD'), '\$$formatted');
      expect(CurrencyUtil.formatPrice(1234567.89), '${formatted}00');
      expect(CurrencyUtil.formatDecimal(1234567.89, grouped: true), formatted);
      expect(
        CurrencyUtil.moneyFromNumericText('-1234567.89000001', 'USD'),
        '-\$${formatted}000001',
      );
      expect(CurrencyUtil.formatInput(1234567.89, digits: 2), '1234567.89');
    }
    L10n.applyLanguage('zh');
    expect(
      CurrencyUtil.formatMoney(139227.69, 'USD', compact: true),
      r'$139,227.69',
    );
    expect(CurrencyUtil.formatRate(1234.5), '1234.5000');
    expect(
      CurrencyUtil.moneyFromNumericText('12345678901234567890.00000001', 'USD'),
      r'$12,345,678,901,234,567,890.00000001',
    );
  });
}
