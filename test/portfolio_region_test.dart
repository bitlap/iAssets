import 'package:assets/config/portfolio_region.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/demo/demo_portfolio.dart';
import 'package:assets/services/pro_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'regional examples keep separate lots and match the display currency',
    () async {
      final old = L10n.deviceLocale;
      addTearDown(() => L10n.deviceLocale = old);
      for (final item in {
        'US': 'USD',
        'GB': 'GBP',
        'DE': 'EUR',
        'FR': 'EUR',
        'CA': 'CAD',
        'AU': 'AUD',
      }.entries) {
        L10n.deviceLocale = Locale('en', item.key);
        expect(PortfolioRegion.currency, item.value);
        final demo = DemoPortfolio(DateTime(2026, 12, 31), seed: 20261230);
        final snapshot = await demo.loadStockSnapshot();
        expect(
          snapshot.stocks.map((s) => s.positionKey).toSet(),
          hasLength(snapshot.stocks.length),
        );
        expect(snapshot.stocks.map((s) => s.currency), contains(item.value));
        expect(snapshot.stocks.map((s) => s.symbol), contains('VOO'));
        expect(snapshot.stocks.last.symbol, snapshot.stocks.first.symbol);
        expect(
          snapshot.stocks.last.institutionId,
          isNot(snapshot.stocks.first.institutionId),
        );
        demo.crypto.dispose();
      }
    },
  );
  test('annual comparison uses same-currency recurring prices only', () {
    const year = ProProduct(
      ProService.yearly,
      '19.99',
      amount: 19.99,
      currency: 'USD',
    );
    expect(
      year.savingsAgainst(
        const ProProduct(
          ProService.monthly,
          '1.99',
          amount: 1.99,
          currency: 'USD',
          trialPrice: '0',
        ),
      ),
      16,
    );
    expect(
      year.savingsAgainst(
        const ProProduct(
          ProService.monthly,
          '1.99',
          amount: 1.99,
          currency: 'EUR',
        ),
      ),
      isNull,
    );
    expect(year.savingsAgainst(null), isNull);
  });
}
