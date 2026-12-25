import 'dart:math' as math;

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
        expect(d.paths.length, forecastKeys.length);
        for (final line in d.paths.where((line) => line.isNotEmpty)) {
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
          (day: 10, actual: 0.0, predictions: [4.0]),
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
      expect(r.trials.any((t) => t.predictions[cashModel] != null), isFalse);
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
  ForecastResult project(List<Observation> points, {int months = 12}) =>
      calculateForecast((
        history: points,
        months: months,
        scheduled: [],
        inactive: {},
        flows: [],
      ))!;
  test('irregular dates use elapsed time for slope, damping and recovery', () {
    final result = project([
      for (final day in [0, 2, 3, 6, 10, 13, 19])
        (day: day, value: 100.0 + day * 2),
    ]);
    final days = result.dates.last - 19;
    expect(result.paths[5].last, closeTo(138 + days * 2, 1e-8));
    final fade = math.pow(.5, days / 90);
    expect(
      result.paths[6].last,
      closeTo(138 + 2 * (1 - fade) / (1 - math.pow(.5, 1 / 90)), 1e-8),
    );
    expect(result.paths[7].last, closeTo(112 + 26 * fade, 1e-8));
    expect(result.paths[compoundModel], isEmpty);
    expect(result.paths[seasonalModel], isEmpty);
    for (final path in result.paths.where((p) => p.isNotEmpty)) {
      expect(path.first, 138);
      expect(path.length, result.dates.length);
    }
  });
  test('compound growth needs positive history, sufficient span and count', () {
    final points = [...history(11), (day: 365, value: 110.0)];
    expect(project(points.sublist(1)).paths[compoundModel], isEmpty);
    expect(
      project([...history(11), (day: 364, value: 110.0)]).paths[compoundModel],
      isEmpty,
    );
    expect(
      project([...points, (day: 8, value: 0.0)]).paths[compoundModel],
      isEmpty,
    );
    expect(project(points).paths[compoundModel].last, closeTo(121, 1e-8));
    expect(
      project([
        ...history(11),
        (day: 365, value: 1e300),
      ], months: 60).paths[compoundModel],
      isEmpty,
    );
  });
  test('annual pattern uses 13 completed months, including leap day, and actual month lengths', () {
    final closes = [
      for (int i = 0; i < 13; i++)
        (
          day: forecastDay(DateTime.utc(2023, i + 2, 0)),
          value: i == 1 ? 150.0 : 100.0,
        ),
    ];
    final origin = (day: forecastDay(DateTime.utc(2024, 2, 15)), value: 400.0);
    final points = [...closes, origin];
    final result = project(points, months: 3);
    final path = result.paths[seasonalModel];
    expect(path.first, 400);
    expect(path.last, closeTo(400 + 50 * 14 / 29 - 50, 1e-7));
    expect(project([...points]..removeAt(5)).paths[seasonalModel], isEmpty);
    expect(
      project([
        ...points,
        (day: origin.day - 1, value: 900.0),
      ], months: 3).paths[seasonalModel],
      path,
    );
  });
  test(
    'extra models use only observations available at each backtest origin',
    () {
      final old = project(history(510));
      final longer = project([...history(510), (day: 511, value: -35.0)]);
      for (final model in [compoundModel, seasonalModel]) {
        expect(old.trials.first.predictions[model], isNull);
        expect(old.trials.last.predictions[model], isNotNull);
        expect(forecastError(old.trials, model), isNotNull);
        for (final trial in old.trials) {
          expect(
            longer.trials
                .firstWhere((x) => x.day == trial.day)
                .predictions[model],
            trial.predictions[model],
          );
        }
      }
      expect(longer.paths[compoundModel], isEmpty);
    },
  );
}
