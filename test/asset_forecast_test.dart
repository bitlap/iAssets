import 'package:assets/utils/asset_forecast.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<Observation> history(int n) => [
    for (int i = 0; i < n; i++) (day: i, value: 100 + i * 2.0),
  ];
  ForecastResult? run(
    int n, {
    int months = 3,
    List<CashEvent> flows = const [],
  }) => calculateForecast((history: history(n), flows: flows, months: months));
  test('insufficient span, missing days and repeated snapshots', () {
    expect(run(14), isNull);
    expect(
      calculateForecast((
        history: [...history(6), ...history(6), (day: 40, value: 30.0)],
        flows: [],
        months: 3,
      ))!.trials,
      isEmpty,
    );
  });
  test(
    'calendar horizons, stable slope, cash flows and deterministic simulation',
    () {
      for (final term in [3, 6, 12, 36, 60]) {
        final d = run(
          60,
          months: term,
          flows: [
            for (final day in [12, 42]) (day: day, value: 30.0, stream: 'in'),
          ],
        )!;
        final n = d.dates.last - d.dates.first;
        expect(d.paths.length, 5);
        for (final line in d.paths) {
          expect(line.first, closeTo(218, .00001));
        }
        for (final i in [1, 2, 4]) {
          expect(d.paths[i].last, closeTo(218 + 2 * n, .00001));
        }
        expect(d.paths[3].last, 218 + n);
        expect(d.low, d.high);
        expect(d.paths[4], run(60, months: term)!.paths[4]);
      }
    },
  );
  test(
    'backtests never see future cash or balances, zero denominators excluded',
    () {
      final past = run(190)!;
      final later = calculateForecast((
        history: [
          ...history(190),
          for (int i = 190; i < 242; i++) (day: i, value: i * 99.0),
        ],
        flows: [
          for (int i = 180; i < 241; i += 10)
            (day: i, value: 500.0, stream: 'in'),
        ],
        months: 3,
      ))!;
      expect(past.trials, isNotEmpty);
      for (final trial in past.trials) {
        expect(
          trial.predictions,
          later.trials.firstWhere((e) => e.day == trial.day).predictions,
        );
      }
      expect(forecastError(past.trials, 1), 0);
      expect(
        forecastError([
          (day: 10, actual: 0.0, predictions: [4.0]),
        ], 0),
        isNull,
      );
    },
  );
  test('outliers, noise and end of month', () {
    final start = forecastDay(DateTime(2026, 1, 31));
    final data = calculateForecast((
      history: [
        for (int i = 0; i < 90; i++)
          (day: start - i, value: i == 50 ? 9999.0 : 500 - i * 1.0 + i % 3),
      ],
      flows: [],
      months: 3,
    ))!;
    expect(forecastDate(data.dates.last), DateTime.utc(2026, 4, 30));
    expect(data.paths[1].last, closeTo(589, 3));
    expect(data.low.last, lessThan(data.high.last));
  });
}
