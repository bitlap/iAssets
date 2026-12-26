import 'dart:convert';

import 'package:assets/models/corporate_action.dart';
import 'package:assets/services/historical_stock_closes.dart';
import 'package:assets/services/serde/stock_snapshot.dart';
import 'package:assets/services/stock_close_backfill.dart';
import 'package:assets/utils/market_util.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/core_fixtures.dart' show stock, trade;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('same instant at US early close and after HK half day', (
    tester,
  ) async {
    final us = stock(symbol: 'ABC');
    final hk = stock(
      symbol: '00700',
      currency: 'HKD',
    ).copyWith(marketType: MarketUtil.exchangeHK, secid: '116.00700');
    final at = DateTime.utc(2026, 12, 24, 18);
    final ledger = StockSnapshot(
      [us, hk],
      {
        for (final s in [us, hk])
          s.positionKey: [
            trade().copyWith(date: at.add(const Duration(seconds: 1))),
            trade().copyWith(date: at),
            trade().copyWith(date: DateTime.utc(2026, 12, 24, 4)),
          ],
      },
      {},
    );
    final rows = await StockCloseBackfill.reconstruct(
      source: ledger,
      dates: [
        for (final d in [24, 25, 28]) DateTime.utc(2026, 12, d, 22),
      ],
      savedRates: [],
      loadRates: () async => {
        for (final d in [24, 25, 28]) '2026-12-$d': {'HKD': 8},
      },
      loadCloses: (s, days) async => (
        prices: {
          for (final d in [24, 28])
            '2026-12-$d': (price: s == us ? 12.0 : 18.0, currency: s.currency),
        },
        splits: <CorporateAction>[],
        suspensions: <String>{},
      ),
    );
    expect(rows.map((r) => r.holdingProfit), [50, 50, 90]);
    expect(rows.every((r) => r.marketCloseCutoff), isTrue);
  });
  testWidgets('cross-market close, suspended share and missing session retry', (
    tester,
  ) async {
    final us = stock(symbol: 'ABC')
        .copyWith(marketType: MarketUtil.exchangeNASDAQ);
    final hk = stock(
      symbol: '00700',
      currency: 'HKD',
    ).copyWith(marketType: MarketUtil.exchangeHK, secid: '116.00700');
    final book = StockSnapshot(
      [us, hk],
      {
        us.positionKey: [trade()],
        hk.positionKey: [trade()],
      },
      {},
    );
    final day = DateTime.utc(2026, 11, 26, 22);
    final next = day.add(const Duration(days: 1));
    var retry = false;
    Future<List<double>> replay() async {
      final rows = await StockCloseBackfill.reconstruct(
        source: book,
        dates: [day, next],
        savedRates: [],
        loadRates: () async => {
          '2026-11-26': {'HKD': 8},
          '2026-11-27': {'HKD': 8},
        },
        loadCloses: (s, days) async => (
          prices: s == us
              ? {
                  '2026-11-25': (price: 12.0, currency: 'USD'),
                  if (retry) '2026-11-27': (price: 13.0, currency: 'USD'),
                }
              : {'2026-11-26': (price: 18.0, currency: 'HKD')},
          splits: <CorporateAction>[],
          suspensions: s == hk ? {'2026-11-27'} : <String>{},
        ),
      );
      return rows.map((r) => r.holdingProfit!).toList();
    }

    expect(await replay(), [30]);
    retry = true;
    expect(await replay(), [30, 40]);
    final provider = HistoricalStockCloses(
      MockClient((request) async {
        if (request.url.host != 'web.ifzq.gtimg.cn') {
          return http.Response('', 503);
        }
        return http.Response(
          jsonEncode({
            'data': {
              'hk00700': {
                'day': [
                  ['2026-11-26', 17, 18],
                ],
              },
            },
          }),
          200,
        );
      }),
    );
    final got = await provider.load(
      hk,
      from: day,
      now: next,
      days: {'2026-11-26'},
    );
    expect(got.prices['2026-11-26']?.price, 18);
  });
}
