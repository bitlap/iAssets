import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/utils/currency_util.dart';
import 'package:assets/utils/profit_util.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUpAll(() async => dir = await initializeTestStorage());
  tearDownAll(() => dir.deleteSync(recursive: true));
  setUp(() {
    L10n.applyLanguage(L10n.langEn);
    AppColors.applyBrightness(Brightness.light);
    AppColors.applyMarketColorPreference(true);
  });

  test('currency conversion uses USD as bridge in both directions', () {
    expect(CurrencyUtil.convertCurrency(700, 'CNY', 'USD'), 100);
    expect(CurrencyUtil.convertCurrency(700, 'CNY', 'HKD'), 800);
    expect(CurrencyUtil.convertCurrency(800, 'HKD', 'CNY'), 700);
    expect(CurrencyUtil.convertCurrency(-100, 'USD', 'CNY'), -700);
    expect(CurrencyUtil.convertCurrency(0, 'USD', 'HKD'), 0);
    expect(CurrencyUtil.convertCurrency(123.456, 'EUR', 'EUR'), 123.456);
  });
  test('conversion round trip preserves fractional amounts', () {
    final converted = CurrencyUtil.convertCurrency(.12345678, 'EUR', 'HKD');
    expect(converted, closeTo(1.97530848, 1e-12));
    expect(
      CurrencyUtil.convertCurrency(converted, 'HKD', 'EUR'),
      closeTo(.12345678, 1e-12),
    );
  });
  test('money signs precede symbols without changing bare numbers', () {
    for (final currency in ['USD', 'HKD', 'CNY', 'EUR', 'GBP', 'JPY']) {
      final symbol = CurrencyUtil.getSymbol(currency);
      expect(CurrencyUtil.formatMoney(-339.36, currency), '-${symbol}339.36');
      expect(
        CurrencyUtil.formatMoney(339.36, currency, showPositiveSign: true),
        '+${symbol}339.36',
      );
      expect(CurrencyUtil.formatMoney(339.36, currency), '${symbol}339.36');
      expect(
        CurrencyUtil.formatMoney(0, currency, showPositiveSign: true),
        '${symbol}0.00',
      );
      expect(CurrencyUtil.formatMoney(double.nan, currency), '—');
    }
    expect(CurrencyUtil.formatMoney(-1500000, 'USD', compact: true), r'-$1.5M');
    expect(CurrencyUtil.formatMoney(-1.23456, 'USD', digits: 4), r'-$1.2346');
    expect(CurrencyUtil.formatMoney(-0.0, 'USD'), r'-$0.00');
    expect(
      CurrencyUtil.moneyFromNumericText('-0.00000001', 'USD'),
      r'-$0.00000001',
    );
    expect(
      CurrencyUtil.moneyFromNumericText('+1856.41924497', 'HKD'),
      r'+HK$1,856.41924497',
    );
    expect(CurrencyUtil.moneyFromNumericText('-1e-18', 'EUR'), '-€1e-18');
    expect(CurrencyUtil.formatDecimal(-339.36), '-339.36');
    expect(ProfitUtil.amount(-339.36), '-339.36');
    expect(ProfitUtil.percent(-3.39), '-3.39%');
  });
  test('money uses fixed digits and only two sets of compact units', () {
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      expect(
        CurrencyUtil.formatMoney(-339.36, 'USD'),
        CurrencyUtil.moneyFromNumericText('-339.36', 'USD'),
        reason: lang,
      );
      expect(
        CurrencyUtil.formatMoney(-1500000, 'USD', compact: true),
        lang == L10n.langZh
            ? r'-$150万'
            : CurrencyUtil.formatMoney(-1.5, 'USD').replaceFirst(
                CurrencyUtil.formatDecimal(1.5),
                "${CurrencyUtil.formatQuantity(1.5)}M",
              ),
        reason: lang,
      );
    }
  });
  test(
    'exact decimal display localizes separators without losing precision',
    () {
      L10n.applyLanguage('fr');
      expect(
        CurrencyUtil.localizeNumericText('1856.41924497'),
        '1856,41924497',
      );
      expect(
        CurrencyUtil.moneyFromNumericText('-0.00000001', 'USD'),
        '-0,00000001\u00a0\$',
      );
      expect(
        CurrencyUtil.localizeNumericText('9999999999999999.12345678'),
        '9999999999999999,12345678',
      );
      L10n.applyLanguage('ar');
      expect(CurrencyUtil.localizeNumericText('12.34'), '12.34');
      expect(CurrencyUtil.formatInput(12.34), '12.34');
      expect(CurrencyUtil.localizeNumericText('--'), '--');
    },
  );
  test('currency symbols and unknown currency labels', () {
    expect(
      [
        for (final c in ['USD', 'CNY', 'CNH', 'HKD', 'EUR', 'GBP', 'JPY'])
          CurrencyUtil.getSymbol(c),
      ],
      [r'$', '¥', '¥', r'HK$', '€', '£', 'JPY'],
    );
  });
  for (final entry in <double, String>{
    99999: '99,999.00',
    100000: '100K',
    150000: '150K',
    1000000: '1M',
    1500000: '1.5M',
    1000000000: '1B',
    -1500000: '-1.5M',
  }.entries) {
    test(
      'English compact amount ${entry.key}',
      () => expect(CurrencyUtil.formatCompact(entry.key), entry.value),
    );
  }
  test('simplified Chinese switches to 万 and 亿 at configured thresholds', () {
    L10n.applyLanguage(L10n.langZh);
    expect(CurrencyUtil.formatCompact(999999), '999,999.00');
    expect(CurrencyUtil.formatCompact(1000000), '100万');
    expect(CurrencyUtil.formatCompact(1500000), '150万');
    expect(CurrencyUtil.formatCompact(100000000), '1亿');
    expect(CurrencyUtil.formatCompact(-150000000), '-1.5亿');
  });
  test('custom formatting applies to base and abbreviated amounts', () {
    expect(
      CurrencyUtil.formatCompact(
        123.456,
        formatBase: (v) => v.toStringAsFixed(1),
      ),
      '123.5',
    );
    expect(
      CurrencyUtil.formatCompact(
        123456,
        formatBase: (v) => v.toStringAsFixed(1),
      ),
      '123.5K',
    );
    expect(CurrencyUtil.formatRate(1.23456), '1.2346');
  });
  test(
    'profit threshold suppresses signs for tiny positive and negative values',
    () {
      for (final v in [0.0, .000099, -.000099]) {
        expect(ProfitUtil.isZero(v), isTrue);
        expect(ProfitUtil.signOf(v), '');
        expect(ProfitUtil.colorOf(v), AppColors.textTertiary);
      }
      expect(ProfitUtil.isZero(.0001), isFalse);
      expect(ProfitUtil.signOf(.0001), '+');
      expect(ProfitUtil.signOf(-.0001), '-');
    },
  );
  test('profit display has a single sign and configurable percent digits', () {
    expect(ProfitUtil.amount(-123.45), '-123.45');
    expect(ProfitUtil.amount(123.45), '+123.45');
    expect(ProfitUtil.amount(-.000001), '0.00');
    expect(ProfitUtil.percent(-1.234), '-1.23%');
    expect(ProfitUtil.percent(1.234, digits: 3), '+1.234%');
  });
  test('profit colors follow market preference in both themes', () {
    for (final brightness in Brightness.values) {
      AppColors.applyBrightness(brightness);
      AppColors.applyMarketColorPreference(true);
      expect(ProfitUtil.colorOf(1), AppColors.danger);
      expect(ProfitUtil.colorOf(-1), AppColors.success);
      AppColors.applyMarketColorPreference(false);
      expect(ProfitUtil.colorOf(1), AppColors.success);
      expect(ProfitUtil.colorOf(-1), AppColors.danger);
      expect(ProfitUtil.colorOf(0), AppColors.textTertiary);
    }
  });
}
