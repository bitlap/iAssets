import 'dart:math' as math;

/// Local calendar days, independent of daylight saving transitions.
int forecastDay(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/
    Duration.millisecondsPerDay;
DateTime forecastDate(int day) => DateTime.fromMillisecondsSinceEpoch(
  day * Duration.millisecondsPerDay,
  isUtc: true,
);

typedef Observation = ({int day, double value});
typedef CashEvent = ({int day, double value, String stream});
typedef ForecastInput = ({
  List<Observation> history,
  List<CashEvent> flows,
  int months,
  List<CashEvent> scheduled,
  Set<String> inactive,
});
const forecastMinDays = 14;
const forecastMinCount = 7;
// Stable indices are shared by the chart, model picker and backtests.
const forecastKeys = [
  'forecastSmart',
  'forecastStable',
  'forecastRecent',
  'forecastCash',
  'forecastSimulation',
  'forecastLinear',
  'forecastDamped',
  'forecastReversion',
  'forecastCompound',
  'forecastSeasonal',
];
const cashModel = 3;
const simulationModel = 4;
const compoundModel = 8;
const seasonalModel = 9;

typedef Trial = ({int day, double actual, List<double?> predictions});
typedef ForecastResult = ({
  List<Observation> history,
  List<Trial> trials,
  List<int> dates,
  List<List<double>> paths,
  List<double> low,
  List<double> high,
});

double _median(List<double> v) {
  if (v.isEmpty) return 0;
  v.sort();
  return v[v.length ~/ 2] / 2 + v[(v.length - 1) ~/ 2] / 2;
}

/// Mean absolute percentage error. Zero actuals remain visible on the
/// chart but have no defined percentage.
double? forecastError(List<Trial> trials, int model) {
  final errors = [
    for (final t in trials)
      if (t.actual != 0 && t.predictions[model] != null)
        (t.predictions[model]! - t.actual).abs() / t.actual.abs(),
  ];
  return errors.isEmpty ? null : errors.reduce((a, b) => a + b) / errors.length;
}

/// Accept repeated flows only. The series for each account and direction
/// is separate. Transfers and portfolio appreciation are not contributions.
Map<String, double> _cashRates(List<CashEvent> events, int end) {
  final groups = <String, List<CashEvent>>{};
  for (final e in events) {
    if (e.day <= end && e.day > end - 730 && e.value.isFinite) {
      (groups[e.stream] ??= []).add(e);
    }
  }
  final rates = <String, double>{};
  for (final list in groups.values) {
    list.sort((a, b) => a.day.compareTo(b.day));
    if (list.length < 2) continue;
    final gaps = [
      for (int i = 1; i < list.length; i++)
        (list[i].day - list[i - 1].day).toDouble(),
    ];
    final period = _median(gaps);
    if (period < 5 ||
        end - list.last.day > period * 1.5 ||
        gaps.where((g) => (g - period).abs() <= period * .25).length <
            gaps.length * .7) {
      continue;
    }
    rates[list.first.stream] =
        _median(list.map((e) => e.value).toList()) / period;
  }
  return rates;
}

// Use the most recent recorded balance in each completed calendar month.
// Require all 13 closes: never infer a missing monthly change from zero.
List<double>? _seasonalChanges(List<Observation> data) {
  final today = forecastDate(data.last.day);
  final month = today.year * 12 + today.month;
  final closes = <int, double>{};
  for (final point in data.reversed) {
    final date = forecastDate(point.day);
    final key = date.year * 12 + date.month;
    if (key < month - 13) break;
    if (key < month) closes.putIfAbsent(key, () => point.value);
  }
  if (closes.length != 13) return null;
  final changes = List.filled(12, 0.0);
  for (int i = month - 12; i < month; i++) {
    changes[(i - 1) % 12] = closes[i]! - closes[i - 1]!;
  }
  return changes;
}

// Allocate the historical change over the actual number of days in the
// target month. Only the remaining days count in a partial first month.
double _seasonalNet(int origin, int days, List<double> changes) {
  var net = 0.0;
  for (int first = origin + 1; first <= origin + days;) {
    final date = forecastDate(first);
    final last = DateTime.utc(date.year, date.month + 1, 0);
    final through = math.min(forecastDay(last), origin + days);
    net += changes[date.month - 1] * ((through - first + 1) / last.day);
    first = through + 1;
  }
  return net;
}

class _Scenarios {
  final double slope, center;
  final double? logRate;
  final List<double>? changes;
  const _Scenarios(this.slope, this.center, this.logRate, this.changes);

  factory _Scenarios.train(List<Observation> data, List<Observation> window) {
    // Center the time axis for numerical stability and respect irregular gaps.
    final last = data.last;
    final meanDay =
        window.fold<double>(0, (s, p) => s + (p.day - last.day)) /
        window.length;
    double xx = 0, xy = 0;
    for (final p in window) {
      final x = p.day - last.day - meanDay;
      xx += x * x;
      xy += x * (p.value - last.value);
    }
    final center = _median([for (final p in window) p.value]);
    // Growth describes the balance, including deposits and withdrawals.
    // Use the full positive history so short runs are never annualized.
    final span = last.day - data.first.day;
    final rate =
        span >= 365 && data.length >= 12 && data.every((p) => p.value > 0)
        ? (math.log(last.value) - math.log(data.first.value)) / span
        : null;
    return _Scenarios(xy / xx, center, rate, _seasonalChanges(data));
  }

  List<double?> project(int origin, double base, double recent, int days) {
    // The first daily increment is the recent trend. Subsequent increments
    // decay geometrically with a 90-day half-life.
    final decay = math.pow(.5, days / 90).toDouble();
    final gain = (1 - decay) / (1 - math.pow(.5, 1 / 90));
    final growth = logRate == null
        ? null
        : days == 0
        ? base
        : math.exp(math.log(base) + logRate! * days);
    return [
      base + slope * days,
      base + recent * gain,
      base + (center - base) * (1 - decay),
      growth != null && growth.isFinite && growth > 0 ? growth : null,
      changes == null ? null : base + _seasonalNet(origin, days, changes!),
    ];
  }
}

class _Fit {
  final double base, stable, recent;
  final Map<String, double> cash;
  final List<double> residuals;
  final int seed;
  final _Scenarios scenarios;
  _Fit(
    this.base,
    this.stable,
    this.recent,
    this.cash,
    this.residuals,
    this.seed,
    this.scenarios,
  );
  factory _Fit.train(List<Observation> data, List<CashEvent> flows) {
    final last = data.last;
    final window = data.where((x) => x.day >= last.day - 365).toList();
    final p = window.length >= forecastMinCount
        ? window
        : data.sublist(data.length - forecastMinCount);
    // Bound the cost of Theil–Sen for long histories.
    final sample = p.length <= 60
        ? p
        : [for (int i = 0; i < 60; i++) p[(i * (p.length - 1) / 59).round()]];
    final stable = _median([
      for (int i = 1; i < sample.length; i++)
        for (int j = 0; j < i; j++)
          (sample[i].value - sample[j].value) / (sample[i].day - sample[j].day),
    ]);
    double weighted = 0, weights = 0;
    final noise = <double>[];
    for (int i = 1; i < p.length; i++) {
      final gap = p[i].day - p[i - 1].day;
      final change = p[i].value - p[i - 1].value;
      final w = math.pow(.5, (last.day - p[i].day) / 30).toDouble();
      weighted += change * w;
      weights += gap * w;
      noise.add((change - stable * gap) / math.sqrt(gap));
    }
    final center = _median([...noise]);
    return _Fit(
      last.value,
      stable,
      weighted / weights,
      _cashRates(flows, last.day),
      [for (final n in noise) n - center],
      last.day,
      _Scenarios.train(data, p),
    );
  }
  // Fixed seed and independent paths ensure reproducible quantiles.
  List<List<double>> simulate(List<int> horizons) {
    final random = math.Random(seed);
    final paths = List.filled(201, base);
    int elapsed = 0;
    final result = <List<double>>[];
    for (final h in horizons) {
      while (elapsed < h) {
        for (int i = 0; i < paths.length; i++) {
          paths[i] += stable + residuals[random.nextInt(residuals.length)];
        }
        elapsed++;
      }
      final sorted = [...paths]..sort();
      result.add([sorted[20], sorted[100], sorted[180]]);
    }
    return result;
  }

  // Zero-valued maturity markers suppress duplicate interest. They are
  // not evidence of a cash flow. A confirmed payment can stand on its own.
  bool canProjectCash(
    int horizon,
    List<CashEvent> scheduled,
    Set<String> inactive,
  ) {
    final blocked = <String>{};
    for (final e in scheduled) {
      if (e.day <= seed || !e.value.isFinite || inactive.contains(e.stream)) {
        continue;
      }
      if (e.day <= seed + horizon && e.value != 0) return true;
      if (e.day >= seed + horizon) blocked.add(e.stream);
    }
    return cash.keys.any(
      (key) => !inactive.contains(key) && !blocked.contains(key),
    );
  }

  List<double?> predict(
    int horizon,
    double simulated,
    List<Trial> completed, {
    required bool hasCash,
    List<CashEvent> scheduled = const [],
    Set<String> inactive = const {},
  }) {
    // A confirmed payment supersedes the extrapolated flow until its date.
    // Neither today's schedule nor today's closed positions enter past trials.
    final bookedThrough = <String, int>{};
    var net = 0.0;
    for (final e in scheduled) {
      if (e.day <= seed || !e.value.isFinite || inactive.contains(e.stream)) {
        continue;
      }
      bookedThrough[e.stream] = math.max(
        bookedThrough[e.stream] ?? 0,
        e.day - seed,
      );
      if (e.day <= seed + horizon) net += e.value;
    }
    for (final entry in cash.entries) {
      if (!inactive.contains(entry.key)) {
        net +=
            entry.value *
            math.max(0, horizon - (bookedThrough[entry.key] ?? 0));
      }
    }
    final values = [
      for (final rate in [stable, recent]) base + rate * horizon,
      base + net,
      simulated,
    ];
    double sum = 0, weights = 0;
    for (int i = 0; i < values.length; i++) {
      if (i + 1 == cashModel && !hasCash) continue;
      final error = forecastError(completed, i + 1);
      final w = error == null ? 1.0 : 1 / (.01 + error);
      sum += values[i] * w;
      weights += w;
    }
    // Stress scenarios are alternatives, not independent votes in the
    // original blend. Keep the default forecast comparable with past runs.
    return [
      sum / weights,
      values[0],
      values[1],
      hasCash ? values[2] : null,
      values[3],
      ...scenarios.project(seed, base, recent, horizon),
    ];
  }
}

ForecastResult? calculateForecast(ForecastInput input) {
  final byDay = {
    for (final p in input.history)
      if (p.value.isFinite) p.day: p,
  };
  final data = byDay.values.toList()..sort((a, b) => a.day.compareTo(b.day));
  if (data.length < forecastMinCount ||
      data.last.day - data.first.day < forecastMinDays) {
    return null;
  }
  final end = data.last.day;
  final trials = <Trial>[];
  // Evaluate only actual observed endpoints. Every fit (including ensemble
  // weights) is frozen at the origin, with no interpolation across the split.
  int previous = end - 731;
  for (int i = forecastMinCount; i < data.length; i++) {
    final target = data[i];
    if (target.day < previous + 7) continue;
    int j = i - 1;
    while (j >= 0 && data[j].day > target.day - 30) {
      j--;
    }
    if (j < forecastMinCount - 1 ||
        data[j].day - data.first.day < forecastMinDays ||
        target.day - data[j].day > 33) {
      continue;
    }
    final origin = data[j].day;
    final fit = _Fit.train(data.sublist(0, j + 1), input.flows);
    final h = target.day - origin;
    final hasCash = fit.cash.isNotEmpty;
    final prediction = fit.predict(
      h,
      fit.simulate([h]).single[1],
      trials.where((t) => t.day <= origin && t.day > origin - 365).toList(),
      hasCash: hasCash,
    );
    trials.add((
      day: target.day,
      actual: target.value,
      predictions: prediction,
    ));
    previous = target.day;
  }
  final fit = _Fit.train(data, input.flows);
  final date = forecastDate(end);
  final last = DateTime.utc(date.year, date.month + input.months + 1, 0);
  final horizon =
      forecastDay(
        DateTime.utc(last.year, last.month, math.min(date.day, last.day)),
      ) -
      end;
  final offsets = [for (int i = 0; i <= 60; i++) (horizon * i / 60).round()];
  final bands = fit.simulate(offsets);
  final completed = trials.where((t) => t.day > end - 365).toList();
  final hasCash = fit.canProjectCash(horizon, input.scheduled, input.inactive);
  final rows = [
    for (int i = 0; i < offsets.length; i++)
      fit.predict(
        offsets[i],
        bands[i][1],
        completed,
        hasCash: hasCash,
        scheduled: input.scheduled,
        inactive: input.inactive,
      ),
  ];
  return (
    history: data,
    trials: trials,
    dates: [for (final h in offsets) end + h],
    paths: [
      for (int i = 0; i < forecastKeys.length; i++)
        if (rows.any((row) => row[i]?.isFinite != true))
          <double>[]
        else
          [for (final row in rows) row[i]!],
    ],
    low: [for (final b in bands) b.first],
    high: [for (final b in bands) b.last],
  );
}
