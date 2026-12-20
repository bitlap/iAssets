import 'dart:convert';
import 'dart:math';

import 'package:decimal/decimal.dart';

import '../../l10n/l10n.dart';
import '../../models/crypto/crypto_models.dart';
import '../../models/dividend_announcement.dart';
import '../../models/stock_model.dart';
import '../corporate_action_service.dart';
import '../crypto/crypto_store.dart';
import '../crypto/exchange_client.dart';
import '../dividend_announcement_service.dart';
import 'demo_stocks.dart';

/// 股票卡片和日历读取同一批公告，沿用正式的资格判断和到账去重。
class DemoDividends extends DividendAnnouncementService {
  final DemoStocks data;
  DemoDividends(this.data);
  @override
  Future<DividendAnnouncementResult> fetch(
    StockModel stock, {
    bool force = false,
  }) async {
    final events =
        data.announcements[DividendAnnouncementService.securityKey(stock)] ??
        const <DividendAnnouncement>[];
    return DividendAnnouncementResult(
      events,
      events.isEmpty
          ? DividendSourceStatus.empty
          : DividendSourceStatus.available,
      requestedAt: data.now,
    );
  }
}

class DemoActions extends CorporateActionService {
  final DemoStocks data;
  DemoActions(this.data);
  @override
  Future<CorporateActionResult> fetch(
    StockModel stock, {
    bool force = false,
  }) async => CorporateActionResult(
    data.actions[DividendAnnouncementService.securityKey(stock)] ?? const [],
    requestedAt: data.now,
  );
}

/// 不访问交易所或钥匙串。同一会话多次刷新返回相同估值，移除连接只改内存。
class DemoExchange implements CryptoPersistence, ExchangeReader {
  final _snapshots = <String, CryptoSnapshot>{};
  late String _data;

  DemoExchange._(DateTime now, Random random) {
    final connections = <ExchangeConnection>[];
    final btc = amount(55000 + random.nextInt(20000));
    final eth = amount(2200 + random.nextInt(1100));
    for (var i = 0; i < 8; i++) {
      final lead = i >= 4;
      final spotLead = i >= 6;
      final id = 'demo-$i';
      final label = !lead
          ? 'cryptoRegularAccount'
          : spotLead
          ? 'cryptoSpotLead'
          : 'cryptoFuturesLead';
      final number = lead ? i % 2 + 1 : i + 1;
      connections.add(
        ExchangeConnection(
          id: id,
          accountId: id,
          exchange: CryptoExchange.binance,
          name: '${L10n.t(label)} 0$number',
          apiKey: '',
          secret: '',
          role: lead ? CryptoAccountRole.lead : CryptoAccountRole.regular,
          leadMarket: spotLead
              ? CryptoLeadMarket.spot
              : CryptoLeadMarket.futures,
        ),
      );
      final spotWallet = lead ? 'Binance · Spot Lead' : 'Spot';
      final contractWallet = lead ? 'Binance · Lead' : 'USDⓈ-M';
      final balances = <CryptoBalance>[
        if (!lead || spotLead)
          for (final (asset, price, quantity) in [
            ('BTC', btc, '0.0${1 + random.nextInt(8)}'),
            ('ETH', eth, '0.${1 + random.nextInt(9)}'),
            ('USDT', amount(1), '${320 + random.nextInt(2400)}'),
            ('USDC', amount(1), '0.35'),
          ])
            CryptoBalance(
              asset: asset,
              wallet: spotWallet,
              quantity: amount(quantity),
              available:
                  amount(quantity) -
                  (asset == 'USDT' ? amount(100) : Decimal.zero),
              frozen: asset == 'USDT' ? amount(100) : Decimal.zero,
              priceUsd: price,
            ),
      ];
      final positions = <CryptoPosition>[
        if (!spotLead)
          for (final (symbol, price, long) in [
            ('BTC', btc, true),
            ('ETH', eth, false),
          ])
            CryptoPosition(
              symbol: '${symbol}USDT',
              wallet: contractWallet,
              isLong: long,
              quantity: amount(long ? '0.01' : '0.2'),
              unit: symbol,
              settlement: 'USDT',
              markPrice: price,
              liquidationPrice: price * amount(long ? '0.72' : '1.32'),
              unrealizedPnl: amount((long ? 1 : -1) * (8 + random.nextInt(50))),
              leverage: amount(2 + i % 3),
            ),
      ];
      final margin = amount(1500 + random.nextInt(4200));
      final pnl = positions.fold<Decimal>(
        Decimal.zero,
        (v, p) => v + p.unrealizedPnl!,
      );
      // 币本位仓位以合约张数展示，盈亏先计入结算币余额，再折成美元权益。
      final coinMargin = amount('0.0${2 + random.nextInt(4)}');
      final coinPnl = amount(i.isEven ? '0.001' : '-0.0005');
      if (!lead) {
        positions.add(
          CryptoPosition(
            symbol: 'BTCUSD_PERP',
            wallet: 'COIN-M',
            isLong: i.isEven,
            quantity: amount(2 + i),
            unit: 'contracts',
            settlement: 'BTC',
            markPrice: btc,
            unrealizedPnl: coinPnl,
            leverage: amount(3),
            liquidationPrice: btc * amount(i.isEven ? '0.67' : '1.33'),
          ),
        );
      }
      _snapshots[id] = CryptoSnapshot(
        accountId: id,
        updatedAt: now,
        balances: [
          ...balances,
          if (lead && !spotLead)
            CryptoBalance(
              asset: 'USDT',
              wallet: contractWallet,
              quantity: margin,
              available: margin - amount(500),
              priceUsd: Decimal.one,
            ),
        ],
        positions: positions,
        wallets: [
          if (balances.isNotEmpty)
            CryptoWallet(
              name: spotWallet,
              kind: lead ? CryptoWalletKind.lead : CryptoWalletKind.spot,
              equityUsd: balances.fold<Decimal>(
                Decimal.zero,
                (v, b) => v + b.valueUsd!,
              ),
            ),
          if (!lead)
            CryptoWallet(
              name: 'COIN-M',
              kind: CryptoWalletKind.futures,
              equityUsd: (coinMargin + coinPnl) * btc,
            ),
          if (positions.isNotEmpty)
            CryptoWallet(
              name: contractWallet,
              kind: lead ? CryptoWalletKind.lead : CryptoWalletKind.futures,
              equityUsd: margin + pnl,
              walletBalance: margin,
              unrealizedPnl: pnl,
              settlement: 'USDT',
            ),
        ],
      );
    }
    _data = jsonEncode(connections.map((c) => c.toSecureJson()).toList());
  }

  static CryptoStore create(DateTime now, int seed) {
    final source = DemoExchange._(now, Random(seed));
    return CryptoStore(
      persistence: source,
      reader: source,
      canAccess: () => true,
      clock: () => now,
    );
  }

  @override
  Future<String?> readConnections() async => _data;
  @override
  Future<void> saveConnection(String id, String value) async {
    final rows = jsonDecode(_data) as List;
    rows.removeWhere((row) => row['id'] == id);
    rows.add(jsonDecode(value));
    _data = jsonEncode(rows);
  }

  @override
  Future<void> removeConnections(List<String> ids) async {
    final rows = jsonDecode(_data) as List;
    rows.removeWhere((row) => ids.contains(row['id']));
    _data = jsonEncode(rows);
  }

  @override
  Future<void> clearLegacyCache() async {}
  @override
  Future<CryptoSnapshot> read(ExchangeConnection connection) async =>
      _snapshots[connection.id]!;
}
