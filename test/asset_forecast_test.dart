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
  }) => calculateForecast((
    scheduled: [],
    inactive: {},
    history: history(n),
    flows: flows,
    months: months,
  ));
  test('scheduled amounts replace estimates only for live projections', () {
    final flows = [
      for (int d = 9; d <= 99; d += 30)
        (day: d, value: 30.0, stream: 'deposit'),
    ];
    final result = calculateForecast((
      history: history(100),
      flows: flows,
      months: 3,
      inactive: {},
      scheduled: [(day: 129, value: 50.0, stream: 'deposit')],
    ))!;
    expect(result.paths[3].first, 298);
    expect(result.paths[3].last, 298 + 50 + result.dates.last - 129);
    expect(
      result.trials.map((t) => t.predictions[3]),
      run(100, flows: flows)!.trials.map((t) => t.predictions[3]),
    );
    final closed = calculateForecast((
      history: history(100),
      flows: flows,
      months: 3,
      inactive: {'deposit'},
      scheduled: [],
    ))!;
    expect(closed.paths[3], isEmpty);
  });
  test('insufficient span, missing days and repeated snapshots', () {
    expect(run(14), isNull);
    expect(run(15), isNotNull);
    expect(run(44)!.trials, isEmpty);
    expect(run(45)!.trials, hasLength(1));
    expect(
      calculateForecast((
        scheduled: [],
        inactive: {},
        history: [...history(5), ...history(5), (day: 30, value: 1.0)],
        flows: [],
        months: 3,
      )),
      isNull,
    );
    expect(
      calculateForecast((
        scheduled: [],
        inactive: {},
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
        scheduled: [],
        inactive: {},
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
          (day: 10, actual: 0.0, hasCash: false, predictions: [4.0]),
        ], 0),
        isNull,
      );
    },
  );
  test('cash requires eligible flows and does not bias other models', () {
    final noCash = run(60)!;
    expect(noCash.paths[cashModel], isEmpty);
    expect(noCash.paths.first.last, closeTo(noCash.paths[1].last, .00001));
    expect(forecastError(noCash.trials, cashModel), isNull);
    CashEvent event(int day, [double value = 10]) =>
        (day: day, value: value, stream: 'a');
    expect(run(60, flows: [event(54), event(58)])!.paths[cashModel], isEmpty);
    expect(
      run(60, flows: [event(54), event(59)])!.paths[cashModel],
      isNotEmpty,
    );
    for (final e in [event(70), event(70, 0), event(200)]) {
      final r = calculateForecast((
        history: history(60),
        flows: [],
        scheduled: [e],
        inactive: {},
        months: 3,
      ))!;
      expect(r.paths[cashModel].isNotEmpty, e.day == 70 && e.value != 0);
      expect(r.trials.any((t) => t.hasCash), isFalse);
    }
  });
  test('outliers, noise and end of month', () {
    final start = forecastDay(DateTime(2026, 1, 31));
    final data = calculateForecast((
      scheduled: [],
      inactive: {},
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
