import 'dart:io';

import 'package:assets/utils/annual_income.dart';
import 'package:assets/utils/annual_dividend_contribution.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  AnnualIncome stats() =>
      AnnualIncome(year: 2028, today: DateTime(2028, 2, 29), currency: 'USD');
  test('多账户与已平仓同股合并，使用实际税后到账和统一币种计算占比', () {
    final a = stock(currency: 'HKD').openIn('FUTU');
    final b = stock(currency: 'HKD', shares: 0).openIn('IBKR');
    final current = stats();
    final entries = [
      (
        a,
        dividend(
          date: DateTime(2028, 2, 1),
          currency: 'HKD',
        ).copyWith(receivedAmount: 80),
      ),
      (
        b,
        dividend(
          date: DateTime(2028, 2, 2),
          currency: 'HKD',
        ).copyWith(receivedAmount: 160),
      ),
      (
        a,
        dividend(
          date: DateTime(2027, 2, 1),
          currency: 'HKD',
        ).copyWith(receivedAmount: 160),
      ),
      (
        a,
        dividend(
          date: DateTime(2027, 3, 1),
          currency: 'HKD',
        ).copyWith(receivedAmount: 8000),
      ),
      (
        a,
        dividend(
          date: DateTime(2028, 3, 1),
          currency: 'HKD',
        ).copyWith(receivedAmount: 8000),
      ),
    ];
    final item = AnnualDividendContribution.from(
      records: entries,
      stats: current,
      month: null,
      denominator: (amount: 60, missing: 0, counted: 3),
    ).single;
    expect(item.recordCount, 2);
    expect(item.total.amount, 30);
    expect(item.previous.amount, 20);
    expect(item.changePercent, 50);
    expect(item.share, .5);
    expect(item.months, [2]);
    expect(item.stock.institutionId, isNull);
    final dividendOnly = AnnualDividendContribution.from(
      records: entries,
      stats: current,
      month: null,
      denominator: (amount: 30, missing: 0, counted: 2),
    ).single;
    expect(dividendOnly.share, 1);
  });
  test('月份筛选同比仅比较同月，闰年同期截止上年2月28日', () {
    final a = stock();
    final item = AnnualDividendContribution.from(
      records: [
        (a, dividend(date: DateTime(2028, 1, 1)).copyWith(receivedAmount: 900)),
        (a, dividend(date: DateTime(2028, 2, 29)).copyWith(receivedAmount: 30)),
        (a, dividend(date: DateTime(2027, 1, 1)).copyWith(receivedAmount: 900)),
        (a, dividend(date: DateTime(2027, 2, 28)).copyWith(receivedAmount: 15)),
      ],
      stats: stats(),
      month: 1,
      denominator: (amount: 30, missing: 0, counted: 1),
    ).single;
    expect(item.total.amount, 30);
    expect(item.previous.amount, 15);
    expect(item.changePercent, 100);
    expect(item.recordCount, 1);
  });
  test('缺少去年、零基数及缺汇率不能伪造同比或贡献比例；零实收记录仍保留', () {
    final a = stock();
    final rows = [
      (a, dividend(date: DateTime(2028, 2)).copyWith(receivedAmount: 0)),
    ];
    final noPrior = AnnualDividendContribution.from(
      records: rows,
      stats: stats(),
      month: null,
      denominator: (amount: 0, missing: 0, counted: 1),
    ).single;
    expect(noPrior.recordCount, 1);
    expect(noPrior.share, isNull);
    expect(noPrior.changePercent, isNull);
    rows.add((
      a,
      dividend(date: DateTime(2027, 2)).copyWith(receivedAmount: 0),
    ));
    final zero = AnnualDividendContribution.from(
      records: rows,
      stats: stats(),
      month: null,
      denominator: (amount: 100, missing: 0, counted: 2),
    ).single;
    expect(zero.share, 0);
    expect(zero.changePercent, isNull);
    rows.add((a, dividend(date: DateTime(2027, 2), currency: 'ZZZ')));
    final missing = AnnualDividendContribution.from(
      records: rows,
      stats: stats(),
      month: null,
      denominator: (amount: 100, missing: 1, counted: 2),
    ).single;
    expect(missing.share, isNull);
    expect(missing.changePercent, isNull);
    expect(missing.previous.missing, 1);
  });
}
