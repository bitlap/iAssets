import 'dart:io';

import 'package:assets/utils/monthly_income_review.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  void add(
    MonthlyIncomeReview r,
    DateTime date,
    double value, {
    String currency = 'USD',
    String group = 'AAA',
  }) => r.add(date, value, currency, group: group, name: group);

  test('January compares December across years, grouping accounts and actual receipts', () {
    final r = MonthlyIncomeReview(
      year: 2026,
      month: 1,
      today: DateTime(2026, 3),
      currency: 'USD',
    );
    add(r, DateTime(2026, 1, 2), 60);
    add(r, DateTime(2026, 1, 3), 90);
    add(r, DateTime(2025, 12, 31), 100);
    add(r, DateTime(2025, 1, 31), 75);
    add(r, DateTime(2026, 2, 1), 999);
    expect(r.total.amount, 150);
    expect(r.monthChange, 50);
    expect(r.yearChange, 100);
    expect(r.driver, (name: 'AAA', amount: 50.0));
  });
  test(
    'Open month uses elapsed days; leap year comparisons clamp month end',
    () {
      final r = MonthlyIncomeReview(
        year: 2028,
        month: 3,
        today: DateTime(2028, 3, 10),
        currency: 'USD',
      );
      add(r, DateTime(2028, 3, 10, 23), 100);
      add(r, DateTime(2028, 3, 11), 999);
      add(r, DateTime(2028, 2, 10), 50);
      add(r, DateTime(2028, 2, 11), 999);
      add(r, DateTime(2027, 3, 10), 25);
      add(r, DateTime(2027, 3, 11), 999);
      expect(r.monthChange, 100);
      expect(r.yearChange, 300);
      final leap = MonthlyIncomeReview(
        year: 2028,
        month: 2,
        today: DateTime(2028, 2, 29),
        currency: 'USD',
      );
      add(leap, DateTime(2028, 2, 29), 80);
      add(leap, DateTime(2027, 2, 28), 40);
      expect(leap.yearChange, 100);
    },
  );
  test('Missing FX or failed source suppresses comparisons and driver', () {
    for (final complete in [true, false]) {
      final r = MonthlyIncomeReview(
        year: 2026,
        month: 5,
        today: DateTime(2026, 7),
        currency: 'USD',
        complete: complete,
      );
      add(r, DateTime(2026, 5, 1), 100);
      add(r, DateTime(2026, 4, 1), 50);
      add(r, DateTime(2025, 5, 1), 25);
      if (complete) add(r, DateTime(2026, 5, 2), 10, currency: 'ZZZ');
      expect(r.monthChange, isNull);
      expect(r.yearChange, isNull);
      expect(r.driver, isNull);
    }
  });
  test('Empty, zero baseline and future months never invent comparisons', () {
    final r = MonthlyIncomeReview(
      year: 2026,
      month: 5,
      today: DateTime(2026, 7),
      currency: 'USD',
    );
    expect(r.monthChange, isNull);
    add(r, DateTime(2026, 5, 1), 10);
    add(r, DateTime(2026, 4, 1), 0);
    expect(r.monthChange, isNull);
    expect(r.yearChange, isNull);
    final future = MonthlyIncomeReview(
      year: 2026,
      month: 8,
      today: DateTime(2026, 7),
      currency: 'USD',
    );
    add(future, DateTime(2026, 8, 1), 999);
    add(future, DateTime(2026, 7, 1), 50);
    expect(future.total.counted, 0);
    expect(future.monthChange, isNull);
  });
}
