import 'dart:convert';
import '../../l10n/l10n.dart';
import '../../models/corporate_action.dart';
import '../../models/crypto/crypto_models.dart';
import '../../models/dividend_announcement.dart';
import '../../models/stock_model.dart';
import '../corporate_action_service.dart';
import '../crypto/crypto_store.dart';
import '../crypto/exchange_client.dart';
import '../dividend_announcement_service.dart';

/// Supply events, not presentations. Both entry points apply their usual
/// eligibility, date, receipt matching and duplicate checks.
class DemoDividends extends DividendAnnouncementService {
  final DateTime now;
  DemoDividends(this.now);
  @override
  Future<DividendAnnouncementResult> fetch(
    StockModel stock, {
    bool force = false,
  }) async {
    DateTime day(int offset) => DateTime(now.year, now.month, now.day + offset);
    final events = [
      if (stock.symbol == 'AAPL' || stock.symbol == 'NVDA')
        DividendAnnouncement(
          symbol: stock.symbol,
          source: L10n.t('demoTitle'),
          sourceUrl: '',
          fetchedAt: now,
          declaredDate: day(-21),
          exDate: day(-7),
          paymentDate: day(stock.symbol == 'AAPL' ? 0 : 5),
          amount: stock.symbol == 'AAPL' ? 0.25 : 0.01,
          currency: 'USD',
        ),
    ];
    return DividendAnnouncementResult(
      events,
      events.isEmpty
          ? DividendSourceStatus.empty
          : DividendSourceStatus.available,
      requestedAt: now,
    );
  }
}

class DemoActions extends CorporateActionService {
  final DateTime now;
  DemoActions(this.now);
  @override
  Future<CorporateActionResult> fetch(
    StockModel stock, {
    bool force = false,
  }) async => CorporateActionResult([
    if (stock.symbol == 'NVDA')
      CorporateAction(
        security: '${stock.marketType}/${stock.symbol}/${stock.secid}',
        day: now
            .subtract(const Duration(days: 3))
            .toIso8601String()
            .split('T')
            .first,
        zone: 'America/New_York',
        numerator: 2,
        denominator: 1,
        source: L10n.t('demoTitle'),
        sourceUrl: 'https://example.invalid/demo',
      ),
  ], requestedAt: now);
}

/// The sample reader has no exchange client or Keychain channel.
class DemoExchange implements CryptoPersistence, ExchangeReader {
  final DateTime now;
  DemoExchange._(this.now);
  static CryptoStore create(DateTime now) {
    final source = DemoExchange._(now);
    return CryptoStore(
      persistence: source,
      reader: source,
      canAccess: () => true,
    );
  }

  late String _data = jsonEncode([
    for (final role in [CryptoAccountRole.regular, CryptoAccountRole.lead])
      ExchangeConnection(
        id: role.name,
        accountId: role.name,
        exchange: CryptoExchange.binance,
        name: L10n.t(
          role == CryptoAccountRole.lead
              ? 'cryptoLeadEquity'
              : 'cryptoRegularAccount',
        ),
        apiKey: '',
        secret: '',
        role: role,
      ).toSecureJson(),
  ]);
  @override
  Future<String?> readConnections() async => _data;
  @override
  Future<void> writeConnections(String value) async {
    _data = value;
  }

  @override
  Future<void> clearLegacyCache() async {}
  @override
  Future<CryptoSnapshot> read(ExchangeConnection connection) async {
    final lead = connection.role == CryptoAccountRole.lead;
    return CryptoSnapshot(
      accountId: connection.accountId,
      updatedAt: now,
      wallets: [
        if (!lead)
          CryptoWallet(
            name: 'Spot',
            kind: CryptoWalletKind.spot,
            equityUsd: amount(900),
          ),
        CryptoWallet(
          name: lead ? 'Binance · Lead' : 'USDⓈ-M',
          kind: lead ? CryptoWalletKind.lead : CryptoWalletKind.futures,
          equityUsd: amount(lead ? 1024 : 612),
          walletBalance: amount(lead ? 1000 : 600),
          unrealizedPnl: amount(lead ? 24 : 12),
          settlement: 'USDT',
        ),
      ],
      balances: lead
          ? []
          : [
              CryptoBalance(
                asset: 'BTC',
                wallet: 'Spot',
                quantity: amount('0.01'),
                available: amount('0.01'),
                priceUsd: amount(60000),
              ),
              CryptoBalance(
                asset: 'USDT',
                wallet: 'Spot',
                quantity: amount(300),
                available: amount(300),
                priceUsd: amount(1),
              ),
            ],
      positions: [
        CryptoPosition(
          symbol: 'BTCUSDT',
          wallet: lead ? 'Binance · Lead' : 'USDⓈ-M',
          isLong: true,
          quantity: amount(lead ? '0.02' : '0.01'),
          unit: 'BTC',
          settlement: 'USDT',
          markPrice: amount(60000),
          unrealizedPnl: amount(lead ? 24 : 12),
          leverage: amount(2),
        ),
      ],
    );
  }
}
