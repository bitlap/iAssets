import 'package:assets/models/asset_account.dart';

import 'dart:io';

import 'package:assets/utils/annual_income.dart';
import 'package:assets/utils/income_comparison.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() async {
    await storage.delete(recursive: true);
  });
  final stats = AnnualIncome(
    year: 2026,
    today: DateTime(2026, 6, 15),
    currency: 'USD',
  );
  final security = stock();
  test('到期方案不重复计算本金或利息', () {
    expect(MaturityPlan.withdraw.estimate(5000, 135), (
      available: 5135.0,
      renewed: 0.0,
    ));
    expect(MaturityPlan.principal.estimate(5000, 135), (
      available: 135.0,
      renewed: 5000.0,
    ));
    expect(MaturityPlan.compound.estimate(5000, 135), (
      available: 0.0,
      renewed: 5135.0,
    ));
  });
  test('试算只调整一只股票，以已登记收入为基准', () {
    const example = DividendScenario(1000, 360, -50);
    expect(example.result, 820);
    expect(example.change, -180);
    expect(example.monthly, -15);
    expect(example.changePercent, -18);
    expect(const DividendScenario(50, 50, -100).result, 0);
    expect(const DividendScenario(50, 50, 50).result, 75);
    expect(const DividendScenario(0, 0, 50).changePercent, isNull);
  });
  test('同比按净到账拆解，原币折算，截断同期日，月度筛选保持汇总守恒', () {
    for (final m in [null, 5]) {
      final c = IncomeComparison(stats, m)
        ..addDividend(
          security,
          dividend(
            date: DateTime(2025, 6),
            shares: 100,
            amount: 7,
            tax: 0,
            currency: 'CNY',
          ),
        )
        ..addDividend(
          security,
          dividend(
            date: DateTime(2026, 6),
            shares: 120,
            amount: 1,
            tax: 0,
            currency: 'CNY',
          ).copyWith(receivedAmount: 1050),
        )
        ..addDividend(security, dividend(date: DateTime(2025, 6, 16)))
        ..addInterest(DateTime(2026, 6, 15), 90, 'USD')
        ..addInterest(DateTime(2025, 6, 15), 70, 'USD')
        ..addInterest(DateTime(2026, 3), 5, 'USD')
        ..addInterest(DateTime(2026, 7), 1000, 'USD');
      expect(c.comparable, isTrue);
      final d = c.changes.single;
      expect(d.quantity, closeTo(20, 1e-8));
      expect(d.perShare, closeTo(30, 1e-8));
      expect(d.unmatched, 0);
      expect(c.change, m == null ? 75 : 70);
      expect(
        d.quantity + d.perShare + c.interest - c.previousInterest,
        closeTo(c.change, 1e-8),
      );
    }
  });
  test('跨月、币种不同、零股数或多笔不强行匹配，缺失汇率停止拆解', () {
    final c = IncomeComparison(stats, null)
      ..addDividend(security, dividend(date: DateTime(2025, 1)))
      ..addDividend(
        security,
        dividend(date: DateTime(2026, 1), currency: 'CNY'),
      )
      ..addDividend(security, dividend(date: DateTime(2025, 2)))
      ..addDividend(security, dividend(date: DateTime(2026, 2), shares: 0))
      ..addDividend(security, dividend(date: DateTime(2025, 3)))
      ..addDividend(security, dividend(date: DateTime(2026, 3)))
      ..addDividend(security, dividend(date: DateTime(2026, 3, 2)))
      ..addDividend(security, dividend(date: DateTime(2026, 5)));
    final d = c.changes.single;
    expect(d.quantity, 0);
    expect(d.perShare, 0);
    expect(d.unmatched, closeTo(c.change, 1e-8));
    c.addInterest(DateTime(2025, 4), 9, 'ZZZ');
    expect(c.comparable, isFalse);
  });
  test('定期同比按资产ID合并转存，重名不合并，并遵循月份和同期截止日', () {
    TimeDeposit deposit(String id, String name, int year) => TimeDeposit(
      id: id,
      name: name,
      currency: 'USD',
      principal: 1000,
      annualRate: 2,
      durationMonths: 12,
      startDate: DateTime(year, 1),
    );
    for (final month in [null, 5]) {
      final c = IncomeComparison(stats, month)
        ..addInterest(
          DateTime(2025, 6, 1),
          20,
          'USD',
          deposit: deposit('a', '旧名称', 2024),
        )
        ..addInterest(
          DateTime(2026, 6, 1),
          30,
          'USD',
          deposit: deposit('a', '储备', 2025),
        )
        ..addInterest(
          DateTime(2026, 6, 2),
          40,
          'USD',
          deposit: deposit('a', '储备', 2026),
        )
        ..addInterest(
          DateTime(2026, 6, 3),
          5,
          'USD',
          deposit: deposit('b', '储备', 2026),
        )
        ..addInterest(
          DateTime(2025, 6, 16),
          999,
          'USD',
          deposit: deposit('a', '旧名称', 2024),
        )
        ..addInterest(
          DateTime(2026, 7, 1),
          999,
          'USD',
          deposit: deposit('a', '储备', 2026),
        );
      expect(c.interestChanges, hasLength(2));
      final a = c.interestChanges.first;
      expect(a.deposit.id, 'a');
      expect(a.deposit.name, '储备');
      expect(a.before, 20);
      expect(a.after, 70);
      expect(
        c.interestChanges.fold(0.0, (s, d) => s + d.after - d.before),
        c.interest - c.previousInterest,
      );
      expect(c.comparable, isTrue);
      c.addInterest(
        DateTime(2026, 6, 4),
        1,
        'ZZZ',
        deposit: deposit('a', '储备', 2026),
      );
      expect(c.comparable, isFalse);
      expect(c.interestChanges.first.after, 70);
    }
  });
}
