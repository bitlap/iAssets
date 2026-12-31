import 'dart:math';

import '../../config/portfolio_region.dart';

import '../../config/stock_config.dart';
import '../../l10n/l10n.dart';
import '../../models/corporate_action.dart';
import '../../models/dividend_announcement.dart';
import '../../models/stock_model.dart';
import '../../utils/market_util.dart';
import '../../utils/stock_calculator.dart';
import '../dividend_announcement_service.dart';
import '../serde/closed_position.dart';
import '../serde/stock_snapshot.dart';

/// 代码和名称用于展示市场与图标。行情、交易、公告均为会话内的模拟数据。
typedef _Listing = (String, String, String, double);

class DemoStocks {
  final DateTime now;
  final Random random;
  final announcements = <String, List<DividendAnnouncement>>{};
  final actions = <String, List<CorporateAction>>{};
  late final StockSnapshot snapshot;

  DemoStocks(this.now, this.random) {
    final holdings = <StockModel>[];
    final trades = <String, List<OperationRecord>>{};
    final receipts = <String, List<DividendRecord>>{};
    final closed = <ClosedPosition>[];

    // 每个市场保留多个持仓和已平仓周期，随机选择不能抽空整个市场。
    void market(
      String exchange,
      String prefix,
      List<_Listing> listings, {
      String? currency,
    }) {
      final pool = List.of(listings)..shuffle(random);
      for (final (i, listing) in pool.indexed) {
        final (symbol, original, english, price) = listing;
        final custom = exchange == MarketUtil.customMarket;
        final stock = StockModel(
          symbol: symbol,
          currency: currency,
          institutionId: PortfolioRegion.regionalDemo
              ? (i.isEven ? 'IBKR' : null)
              : switch (exchange) {
                  MarketUtil.exchangeNASDAQ ||
                  MarketUtil.exchangeNYSE => i.isEven ? 'IBKR' : 'FUTU',
                  MarketUtil.exchangeHK => i.isEven ? 'FUTU' : 'USMART',
                  MarketUtil.customMarket => i.isEven ? 'ALIPAY' : null,
                  _ => i.isEven ? 'CMB' : null,
                },
          companyName:
              (PortfolioRegion.regionalDemo || custom) &&
                  L10n.currentLang != L10n.langZh
              ? english
              : original,
          englishName: english,
          currentPrice: _price(price),
          shares: 0,
          totalValue: 0,
          profitLossPercent: 0,
          profitLossAmount: 0,
          isPositive: true,
          marketType: exchange,
          isCustom: custom,
          secid: '$prefix.$symbol',
          changePercent: (random.nextInt(701) - 350) / 100,
        );
        final held = i < 2;
        final index = held ? holdings.length : closed.length;
        final end = held ? 0 : 3 + index * 12 + random.nextInt(8);
        final rows = _operations(stock, index, end);
        final dividends = _receipts(stock, rows, end, index);
        if (held) {
          holdings.add(stock);
          trades[stock.positionKey] = rows;
          receipts[stock.positionKey] = dividends;
          if (!custom) _events(stock, index);
        } else {
          closed.add(
            ClosedPosition(
              stock: stock,
              operations: rows,
              dividends: dividends,
            ),
          );
        }
      }
    }

    market(MarketUtil.exchangeNASDAQ, MarketUtil.secidUS, [
      ('AAPL', '苹果', 'Apple', 225),
      ('NVDA', '英伟达', 'NVIDIA', 138),
      ('MSFT', '微软', 'Microsoft', 425),
      ('PEP', '百事公司', 'PepsiCo', 165),
    ]);
    market(MarketUtil.exchangeNYSE, MarketUtil.secidUSAlt, [
      ('KO', '可口可乐', 'Coca-Cola', 68),
      ('JPM', '摩根大通', 'JPMorgan Chase', 235),
      ('V', '维萨', 'Visa', 310),
      ('DIS', '迪士尼', 'Disney', 106),
    ]);
    if (PortfolioRegion.regionalDemo) {
      final local = PortfolioRegion.currency;
      market(MarketUtil.exchangeAMEX, MarketUtil.secidUS107, [
        ('VOO', 'VOO', 'Vanguard S&P 500 ETF', 546),
        ('SCHD', 'SCHD', 'Schwab US Dividend Equity ETF', 28),
      ]);
      // Demo-only listings never enter the quote or order services.
      final pair = switch (local) {
        'GBP' => [
          ('VUSA', 'Vanguard S&P 500 UCITS ETF', 93.0),
          ('VWRL', 'Vanguard FTSE All-World UCITS ETF', 113.0),
        ],
        'EUR' => [
          ('VWRL', 'Vanguard FTSE All-World UCITS ETF', 129.0),
          ('VUSA', 'Vanguard S&P 500 UCITS ETF', 109.0),
        ],
        'CAD' => [
          ('RY', 'Royal Bank of Canada', 158.0),
          ('TD', 'Toronto-Dominion Bank', 85.0),
        ],
        'AUD' => [
          ('CBA', 'Commonwealth Bank', 154.0),
          ('BHP', 'BHP Group', 42.0),
        ],
        _ => [('HD', 'Home Depot', 390.0), ('PG', 'Procter & Gamble', 168.0)],
      };
      market(
        switch (local) {
          'GBP' => MarketUtil.exchangeLSE,
          'USD' => MarketUtil.exchangeNYSE,
          _ => MarketUtil.customMarket,
        },
        'demo-local',
        [for (final (ticker, name, price) in pair) (ticker, name, name, price)],
        currency: local,
      );
      market(MarketUtil.exchangeNYSE, MarketUtil.secidUSAlt, [
        ('JNJ', 'Johnson & Johnson', 'Johnson & Johnson', 155),
        ('MCD', 'McDonald’s', 'McDonald’s', 291),
      ]);
    } else {
      market(MarketUtil.exchangeHK, MarketUtil.secidHK, [
        ('00700', '腾讯控股', 'Tencent', 425),
        ('00941', '中国移动', 'China Mobile', 72),
        ('00005', '汇丰控股', 'HSBC', 85),
        ('01299', '友邦保险', 'AIA', 62),
      ]);
      market(MarketUtil.exchangeSH, MarketUtil.secidSH, [
        ('600036', '招商银行', 'China Merchants Bank', 41),
        ('600900', '长江电力', 'China Yangtze Power', 28),
        ('601318', '中国平安', 'Ping An', 55),
        ('601088', '中国神华', 'China Shenhua', 39),
      ]);
      market(MarketUtil.exchangeSZ, MarketUtil.secidSZ, [
        ('000333', '美的集团', 'Midea', 74),
        ('000651', '格力电器', 'Gree Electric', 44),
        ('000858', '五粮液', 'Wuliangye', 125),
        ('000001', '平安银行', 'Ping An Bank', 12),
      ]);
    }
    market(MarketUtil.customMarket, 'demo', [
      ('DEMO-A', '星河科技', 'Stellar Labs', 36),
      ('DEMO-B', '远峰能源', 'Summit Energy', 51),
      ('DEMO-C', '蓝湾制造', 'Bay Works', 62),
      ('DEMO-D', '森屿设计', 'Forest Design', 49),
    ]);
    // Keep one security in two independent accounts.
    final second = PortfolioRegion.regionalDemo
        ? holdings.first.openIn(null, separate: true)
        : holdings
              .firstWhere((s) => s.marketType == MarketUtil.exchangeHK)
              .openIn('USMART');
    final index = holdings.length;
    final rows = _operations(second, index, 0);
    holdings.add(second);
    trades[second.positionKey] = rows;
    receipts[second.positionKey] = _receipts(second, rows, 0, index);
    snapshot = StockSnapshot(
      holdings,
      trades,
      receipts,
      closed: closed,
    ).recalculated;
  }

  DateTime _day(int offset) => DateTime(now.year, now.month, now.day + offset);
  double _price(double base) =>
      (base * (90 + random.nextInt(21))).round() / 100;

  List<OperationRecord> _operations(StockModel stock, int index, int end) {
    final code = stock.positionKey;
    final price = stock.currentPrice;
    final lot = switch (stock.currency) {
      'CNY' => 100.0,
      'HKD' => 50.0,
      _ => 5.0,
    };
    final units = 4 + random.nextInt(6);
    final basis = price * (index.isEven ? .78 : 1.19);
    OperationRecord trade(
      TradeAction action,
      int age,
      int lots,
      double unitPrice,
    ) {
      final sell = action == TradeAction.close || action == TradeAction.reduce;
      final date = _day(-end - age);
      return OperationRecord(
        id: 'demo-$code-${action.name}',
        date: date,
        operationTime: date,
        action: action,
        type: sell ? StockConfig.opSellType : StockConfig.opBuyType,
        description: '',
        amount: unitPrice,
        shares: lots * lot,
        fee: (10 + random.nextInt(290)) / 100,
      );
    }

    final rows = [
      if (end > 0) trade(TradeAction.close, 0, units + 1, price),
      trade(TradeAction.reduce, 50 + random.nextInt(40), 1, _price(price)),
      trade(TradeAction.add, 190 + random.nextInt(40), 2, _price(basis)),
      trade(TradeAction.open, 510 + random.nextInt(60), units, _price(basis)),
    ];
    if (end == 0 && stock.isCustom) {
      final stats = StockCalculator.calculateRecordStats(rows);
      final date = _day(-20);
      rows.insert(
        0,
        OperationRecord(
          id: 'demo-$code-adjust',
          type: 'positionAdjustment',
          date: date,
          operationTime: date,
          description: '',
          action: TradeAction.adjust,
          amount: 0,
          shares: 0,
          adjustment: PositionAdjustment(
            beforeShares: stats.currentShares,
            beforeCost: stats.netCost,
            shares: stats.currentShares,
            cost: stats.netCost + 5,
            referencePrice: price,
          ),
        ),
      );
    }
    return rows;
  }

  List<DividendRecord> _receipts(
    StockModel stock,
    List<OperationRecord> rows,
    int end,
    int index,
  ) {
    final tax = [0.0, .1, .15][index % 3];
    return List.generate(5, (i) {
      // 按到账当时的持仓回放，不能用当前股数倒填历史。
      final age = stock.isCustom && i == 0 ? 0 : 1 + index * 7 + 90 * i;
      final date = _day(-end - age);
      final shares = StockCalculator.calculateRecordStats(
        rows.where((r) => !r.date.isAfter(date)).toList(),
      ).currentShares;
      final amount = _coupon(stock);
      return DividendRecord(
        id: 'demo-${stock.positionKey}-receipt-$i',
        date: date,
        operationTime: date,
        amount: amount,
        shares: shares,
        taxRate: tax,
        currency: stock.currency,
        receivedAmount: i.isEven
            ? (amount * shares * (1 - tax) * 100).round() / 100
            : null,
      );
    });
  }

  double _coupon(StockModel stock) =>
      max(1, (stock.currentPrice * (2 + random.nextInt(6)) / 10).round()) / 100;

  void _events(StockModel stock, int index) {
    final key = DividendAnnouncementService.securityKey(stock);
    final offset = [0, 0, 2, 4, 6, 9, 14, 22, 38, 62][index];
    announcements[key] = [
      for (final days in [
        offset,
        if (index % 3 == 1) offset + 90,
        if (index == 4 || index == 6) -index,
        if (index == 7) -90,
        if (index == 8) -270,
      ])
        DividendAnnouncement(
          symbol: stock.symbol,
          fetchedAt: now,
          source: L10n.t('demoTitle'),
          sourceUrl: '',
          declaredDate: _day(min(-15, days - 15)),
          exDate: _day(days - 7),
          paymentDate: _day(days),
          amount: _coupon(stock),
          currency: stock.currency,
        ),
    ];
    if (index >= 4) return;
    actions[key] = [
      CorporateAction(
        security: key,
        day: _day(index.isEven ? -2 : 8).toIso8601String().split('T').first,
        zone: 'America/New_York',
        numerator: index < 2 ? 2 : 1,
        denominator: index < 2 ? 1 : 2,
        source: L10n.t('demoTitle'),
        sourceUrl: 'https://example.invalid/demo',
      ),
    ];
  }
}
