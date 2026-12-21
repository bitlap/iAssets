import 'package:assets/models/stock_search_models.dart';
import 'package:assets/services/circuit_breaker.dart';
import 'package:assets/services/stock_quote_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'manual refresh bypasses valid cache without discarding it on failure',
    () async {
      const symbol = 'MANUAL_REFRESH';
      final stock = StockSearchResult(
        code: symbol,
        name: symbol,
        market: 'NASDAQ',
        secid: '105.$symbol',
      );
      var price = 12.0;
      var requests = 0;
      var fail = false;
      CircuitBreaker.tencent.onSuccess();
      await http.runWithClient(
        () async {
          final service = StockQuoteService();
          expect(
            (await service.getStockQuotesBatch([
              stock,
            ]))[stock.secid]!.currentPrice,
            12,
          );
          final firstTime = service.requestedAt(stock.secid);
          price = 13;
          expect(
            (await service.getStockQuotesBatch([
              stock,
            ]))[stock.secid]!.currentPrice,
            12,
          );
          expect(requests, 1);
          expect(
            (await service.getStockQuotesBatch([
              stock,
            ], force: true))[stock.secid]!.currentPrice,
            13,
          );
          expect(requests, 2);
          final refreshedAt = service.requestedAt(stock.secid);
          expect(refreshedAt!.isBefore(firstTime!), isFalse);
          fail = true;
          expect(
            await service.getStockQuotesBatch([stock], force: true),
            isEmpty,
          );
          expect(service.requestedAt(stock.secid), refreshedAt);
          expect(service.getCachedQuote(stock.secid)!.currentPrice, 13);
        },
        () => MockClient((request) async {
          if (request.url.host != 'qt.gtimg.cn' || fail) {
            return http.Response('{}', 404);
          }
          requests++;
          final fields = List.filled(33, '0')..[3] = '$price';
          return http.Response('v_us$symbol="${fields.join('~')}";', 200);
        }),
      );
    },
  );
}
