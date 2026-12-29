import '../utils/market_hours.dart';
import '../config/stock_config.dart';
import '../models/stock_model.dart';
import '../models/stock_search_models.dart';
import '../utils/exchange_session.dart';
import '../utils/stock_calculator.dart';
import 'exchange_rate_service.dart';
import 'serde/stock_snapshot.dart';
import 'stock_data_manager.dart';
import 'stock_quote_service.dart';

/// Calculates each holding cycle in its own currency before combining in USD.
abstract final class StockSessionProfit {
  static Future<SessionProfit?> calculate({
    required StockSnapshot ledger,
    required List<StockModel> stocks,
    required Map<String, StockQuote?> quotes,
    required StockQuoteService service,
    required DateTime now,
  }) async {
    final held = stocks.where((s) => s.shares > 0);
    // Manual prices have no exchange baseline. Preserve the local series.
    if (held.any((s) => ExchangeSession.exchangeZone(s) == null)) return null;
    if (held.isNotEmpty &&
        held.every((s) {
          final q = quotes[s.secid];
          return q != null && !q.fromProvider && q.previousClose == null;
        })) {
      return null;
    }
    final sessions = <String, StockSession>{};
    StockSession session(String zone) =>
        sessions.putIfAbsent(zone, () => StockSession.at(zone, now));
    final prices = Map.of(quotes);
    final exits = <StockModel>[];
    final cycles =
        <
          ({StockModel stock, List<OperationRecord> rows, StockSession session})
        >[];
    for (final s in held) {
      cycles.add((
        stock: s,
        rows: ledger.operations[s.positionKey] ?? [],
        session: session(ExchangeSession.exchangeZone(s)!),
      ));
    }
    for (final p in ledger.closed) {
      final sale = p.sale.executedAt ?? p.sale.date;
      if (sale.isBefore(now.subtract(const Duration(days: 30)))) continue;
      final zone = ExchangeSession.exchangeZone(p.stock);
      if (zone == null) continue;
      final window = session(zone);
      if (!sale.isAfter(window.previousClose) || sale.isAfter(now)) continue;
      if (ledger.revision?.needsResolution('closed/${p.id}') == true) {
        throw const FormatException('Conflicting sale');
      }
      cycles.add((stock: p.stock, rows: p.operations, session: window));
      if (!prices.containsKey(p.stock.secid) &&
          p.operations.any(
            (r) => !(r.executedAt ?? r.date).isAfter(
              sale.isAfter(window.close) ? window.close : window.previousClose,
            ),
          )) {
        exits.add(p.stock);
      }
    }
    if (cycles.isEmpty) return null;
    final schedule = MarketHours.signature(
      cycles.map((c) => ExchangeSession.exchangeZone(c.stock)!),
    );
    if (exits.isNotEmpty) {
      prices.addAll(
        await StockDataManager.fetchQuotes(service, exits, forSampling: true),
      );
    }
    var start = cycles.first.session.open, end = cycles.first.session.nextOpen;
    double amount = 0, capital = 0;
    for (final c in cycles) {
      final s = c.stock, w = c.session;
      if (start.isBefore(w.open)) start = w.open;
      if (end.isAfter(w.nextOpen)) end = w.nextOpen;
      final throughClose = <OperationRecord>[];
      final prior = <OperationRecord>[];
      double buys = 0;
      for (final r in c.rows) {
        final when = r.executedAt ?? r.date;
        if (when.isAfter(w.close) && r.corporateAction == null) continue;
        throughClose.add(r);
        // Confirmed splits express both quantities and the reference in current units.
        if (!when.isAfter(w.previousClose) || r.corporateAction != null) {
          prior.add(r);
        } else if (r.type == StockConfig.opBuyType && !r.isAdjustment) {
          buys += r.amount * r.shares + r.fee;
        }
      }
      final before = StockCalculator.calculateRecordStats(prior);
      final full = StockCalculator.calculateRecordStats(c.rows);
      final after = throughClose.length == c.rows.length
          ? full
          : StockCalculator.calculateRecordStats(throughClose);
      if (c.rows.isEmpty ||
          before.hasShareDeficit ||
          after.hasShareDeficit ||
          full.hasShareDeficit ||
          (full.currentShares - s.shares).abs() > 1e-6) {
        throw const FormatException('Incomplete session ledger');
      }
      double valuation = after.currentShares * s.currentPrice;
      double opening = 0;
      if (before.currentShares > 0 || after.currentShares > 0) {
        final q = prices[s.secid];
        if (q == null ||
            !q.canSampleAt(now) ||
            (q.marketTime?.isBefore(w.open) ?? false) ||
            (after.currentShares > 0 &&
                (q.marketTime?.isAfter(w.close) ?? false))) {
          throw const FormatException('Stale session price');
        }
        if (after.currentShares > 0 && s.shares == 0) {
          final conversion = ExchangeRateService().cachedConversionRate(
            q.currency,
            s.currency,
          );
          if (conversion == null || q.currentPrice <= 0) {
            throw const FormatException('Missing closing price');
          }
          valuation = after.currentShares * q.currentPrice * conversion;
        }
        if (before.currentShares > 0) {
          final price = q.previousClose;
          final rate = ExchangeRateService().cachedConversionRate(
            q.currency,
            s.currency,
          );
          if (price == null || !price.isFinite || price <= 0 || rate == null) {
            throw const FormatException('Missing previous close');
          }
          opening = before.currentShares * price * rate;
        }
      }
      final rate = ExchangeRateService().cachedConversionRate(
        s.currency,
        'USD',
      );
      if (rate == null) throw const FormatException('Missing session rate');
      final change =
          valuation -
          opening -
          (after.netCost - before.netCost) -
          (after.profitAdjustment - before.profitAdjustment);
      amount += change * rate;
      capital += (opening + buys) * rate;
    }
    if (!amount.isFinite || !capital.isFinite) {
      throw const FormatException('Invalid session value');
    }
    return SessionProfit(start, end, amount, capital, schedule: schedule);
  }
}
