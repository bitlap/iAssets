import '../config/app_config.dart';
import '../models/stock_model.dart';
import 'asset_history.dart';
import 'exchange_rate_service.dart';

/// Use the current rate for today and for legacy samples without a daily rate.
/// Display conversion never rewrites existing history.
Future<List<ProfitSnapshot>> convertProfitHistory(
  List<ProfitSnapshot> samples,
  String currency, {
  required DateTime now,
  required Future<List<PortfolioDay>> Function() readDays,
  double baseline = 0,
}) async {
  const usd = AppConfig.defaultCurrency;
  if (samples.isEmpty || (currency == usd && baseline == 0)) return samples;
  // Daily points still use the record's display date. All points measured
  // against one intraday baseline share the card's current display rate.
  String date(DateTime time) =>
      time.toLocal().toIso8601String().substring(0, 10);
  final today = date(now);
  final factors = <String, double?>{};
  if (currency != usd) {
    if (samples.any((s) => !s.verifiedIntraday && date(s.time) != today)) {
      try {
        for (final day in await readDays()) {
          factors[day.day] = ExchangeRateService.conversionRateFrom(
            day.rates,
            usd,
            currency,
          );
        }
      } on Exception {
        // An unavailable history must not prevent today's live chart.
      }
    }
    factors[today] = ExchangeRateService.conversionRateFrom(
      ExchangeRateService().effectiveRates,
      usd,
      currency,
    );
  }
  final fallback = currency == usd ? 1.0 : factors[today] ?? double.nan;
  return samples.map((s) {
    final stored = s.closingRates;
    final factor = s.verifiedIntraday
        ? fallback
        : stored == null
        ? factors[date(s.time)] ?? fallback
        : ExchangeRateService.conversionRateFrom(stored, usd, currency) ??
              fallback;
    return ProfitSnapshot(
      time: s.time,
      totalProfit: (s.totalProfit - baseline) * factor,
      holdingProfit: s.holdingProfit == null ? null : s.holdingProfit! * factor,
      holdingDividends: s.holdingDividends == null
          ? null
          : s.holdingDividends! * factor,
      finalClose: s.finalClose,
      closingRates: stored,
      marketCloseCutoff: s.marketCloseCutoff,
      cycleProfits: s.cycleProfits?.map(
        (key, value) => MapEntry(key, value * factor),
      ),
      regularSessionSample: s.regularSessionSample,
      localDaySample: s.localDaySample,
      chartHidden: s.chartHidden,
    );
  }).toList();
}
