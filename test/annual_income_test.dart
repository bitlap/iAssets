import 'dart:io';

import 'package:assets/utils/annual_income.dart';

import 'support/core_fixtures.dart';

import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storage;
  setUpAll(() async {
    storage = await initializeTestStorage();
  });
  tearDownAll(() async {
    await storage.delete(recursive: true);
  });
  test('当年按自然日比较，含本月和无收入月份，忽略未来及去年同期以后的到账', () {
    final stats =
        AnnualIncome(year: 2028, today: DateTime(2028, 2, 29), currency: 'USD')
          ..add(DateTime(2028, 2, 29, 23), 50, 'USD', isInterest: false)
          ..add(DateTime(2028, 2, 1), 10, 'USD', isInterest: true)
          ..add(DateTime(2028, 3, 1), 900, 'USD', isInterest: true)
          ..add(DateTime(2027, 2, 28), 40, 'USD', isInterest: true)
          ..add(DateTime(2027, 3, 1), 100, 'USD', isInterest: false);
    expect(stats.months, 2);
    expect(stats.average.amount, 30);
    expect(stats.monthly.first.amount, 0);
    expect(stats.monthly[1].amount, 60);
    expect(stats.interestByMonth[1].amount, 10);
    expect(stats.history[2027]?.amount, 40);
    expect(stats.changePercent, 50);
  });

  test('往年使用完整年度和12个月，统计不混入所选年份以后的记录', () {
    final stats =
        AnnualIncome(year: 2027, today: DateTime(2028, 1, 1), currency: 'USD')
          ..add(DateTime(2028), 999, 'USD', isInterest: false)
          ..add(DateTime(2027, 12, 31), 120, 'USD', isInterest: true)
          ..add(DateTime(2026, 12, 31), 240, 'USD', isInterest: false);
    expect(stats.average.amount, 10);
    expect(stats.history, hasLength(2));
    expect(stats.changePercent, -50);
  });

  test('缺少同期、分母为零、任一侧缺汇率时不显示同比', () {
    for (final year in [2026, 2027]) {
      final stats = AnnualIncome(
        year: 2027,
        today: DateTime(2027, 3),
        currency: 'USD',
      )..add(DateTime(2027), 20, 'USD', isInterest: false);
      expect(stats.changePercent, isNull);
      stats.add(DateTime(2026), 0, 'USD', isInterest: true);
      expect(stats.changePercent, isNull);
      stats.add(DateTime(2026), 10, 'USD', isInterest: true);
      expect(stats.changePercent, 100);
      stats.add(DateTime(year), 10, 'ZZZ', isInterest: true);
      expect(stats.changePercent, isNull);
      expect(stats.history[year]!.missing, 1);
      expect(stats.total.amount, 20);
    }
  });
}
