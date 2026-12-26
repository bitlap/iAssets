import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/utils/asset_calculator.dart';
import 'package:assets/utils/stock_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUpAll(() async => dir = await initializeTestStorage());
  tearDownAll(() => dir.deleteSync(recursive: true));

  group('trade accounting', () {
    test('empty history has finite zero statistics', () {
      final stats = StockCalculator.calculateRecordStats([]);
      expect(stats.currentShares, 0);
      expect(stats.totalBuyAmount, 0);
      expect(stats.totalSellAmount, 0);
      expect(stats.minTradePrice, isNull);
      expect(stats.maxTradePrice, isNull);
      expect(stats.avgBuyPrice, 0);
      expect(stats.buyCount, 0);
      expect(stats.sellCount, 0);
      expect(StockCalculator.calculateAvgBuyPrice([]), 0);
    });

    test('multiple buys and partial sale include fees in net cost', () {
      final records = [
        trade(price: 10, shares: 10, fee: 2),
        trade(price: 20, shares: 5, fee: 1),
        trade(type: StockConfig.opSellType, price: 30, shares: 4, fee: 3),
      ];
      final stats = StockCalculator.calculateRecordStats(records);
      expect(stats.currentShares, 11);
      expect(stats.totalBuyAmount, 203);
      expect(stats.totalSellAmount, 117);
      expect(stats.avgBuyPrice, closeTo(86 / 11, 1e-10));
      expect(
        StockCalculator.calculateAvgBuyPrice(records),
        closeTo(86 / 11, 1e-10),
      );
      expect(stats.buyCount, 2);
      expect(stats.sellCount, 1);
      expect(stats.minTradePrice, 10);
      expect(stats.maxTradePrice, 30);
    });

    test('unrecognized operations do not change holdings or cost', () {
      final stats = StockCalculator.calculateRecordStats([
        trade(),
        trade(type: 'note', price: 999, shares: 999),
      ]);
      expect(stats.currentShares, 10);
      expect(stats.totalBuyAmount, 100);
      expect(stats.buyCount, 1);
      expect(stats.sellCount, 0);
    });

    test(
      'fractional shares preserve value within floating point tolerance',
      () {
        final result = StockCalculator.recalculateFromRecords(
          stock(price: 100),
          [
            trade(price: 80, shares: .3),
            trade(type: StockConfig.opSellType, price: 90, shares: .1),
          ],
        );
        expect(result.shares, closeTo(.2, 1e-12));
        expect(result.totalValue, closeTo(20, 1e-12));
        expect(result.profitLossAmount, closeTo(5, 1e-12));
      },
    );

    test('negative rounding residue after full sale clamps shares to zero', () {
      final stats = StockCalculator.calculateRecordStats([
        trade(shares: .3),
        trade(type: StockConfig.opSellType, shares: .1),
        trade(type: StockConfig.opSellType, shares: .2),
      ]);
      expect(stats.currentShares, 0);
      expect(stats.avgBuyPrice, 0);
    });

    test('recalculation returns a copy and includes buy and sell fees', () {
      final original = stock(price: 15);
      final result = StockCalculator.recalculateFromRecords(original, [
        trade(fee: 2),
        trade(type: StockConfig.opSellType, price: 12, shares: 4, fee: 1),
      ]);
      expect(result.shares, 6);
      expect(result.totalValue, 90);
      expect(result.profitLossAmount, 35);
      expect(result.profitLossPercent, closeTo(35 / 55 * 100, 1e-10));
      expect(result.isPositive, isTrue);
      expect(original.shares, 10);
      expect(original.currentPrice, result.currentPrice);
      expect(original.symbol, result.symbol);
    });

    for (final proceeds in [8.0, 12.0]) {
      test('closing at $proceeds records realized profit after fees', () {
        final result = StockCalculator.recalculateFromRecords(stock(), [
          trade(fee: 2),
          trade(type: StockConfig.opSellType, price: proceeds, fee: 1),
        ]);
        final expected = proceeds == 8 ? -23 : 17;
        expect(result.shares, 0);
        expect(result.totalValue, 0);
        expect(result.profitLossAmount, expected);
        expect(result.profitLossPercent, 0);
        expect(result.isPositive, expected >= 0);
      });
    }

    test(
      'sale exceeding cost leaves negative net cost without infinite returns',
      () {
        final result = StockCalculator.recalculateFromRecords(
          stock(price: 20),
          [trade(), trade(type: StockConfig.opSellType, price: 30, shares: 5)],
        );
        expect(result.totalValue, 100);
        expect(result.profitLossAmount, 150);
        expect(result.profitLossPercent, 0);
        expect(result.isPositive, isTrue);
      },
    );

    test('no records leaves existing calculated model untouched', () {
      final original = stock();
      expect(
        identical(
          StockCalculator.recalculateFromRecords(original, []),
          original,
        ),
        isTrue,
      );
    });
  });

  group('portfolio totals', () {
    test('empty portfolio returns zero totals without division by zero', () {
      final result = StockCalculator.calculateAssetSummary([], {}, {}, 'USD');
      expect(result.totalAssets, 0);
      expect(result.totalMarketValue, 0);
      expect(result.totalCost, 0);
      expect(result.totalProfit, 0);
      expect(result.totalRealizedPL, 0);
      expect(result.totalProfitPercent, 0);
      expect(result.totalSellAmount, 0);
      expect(result.totalAfterTaxDividends, 0);
    });

    test('holding profit excludes closed positions while keeping historical statistics separate', () {
      final result = StockCalculator.calculateAssetSummary(
        [
          stock(symbol: 'OPEN'),
          stock(symbol: 'CLOSED', currency: 'HKD', shares: 0, profit: 80),
        ],
        {
          'OPEN': [trade()],
          'CLOSED': [
            trade(price: 80),
            trade(type: StockConfig.opSellType, price: 88),
          ],
        },
        {
          'OPEN': [dividend()],
          'CLOSED': [dividend(amount: 8, currency: 'HKD')],
        },
        'USD',
      );
      expect(result.totalMarketValue, 120);
      expect(result.totalSellAmount, 110);
      expect(result.totalAssets, 120);
      expect(result.totalCost, 100);
      expect(result.totalRealizedPL, 10);
      expect(result.totalProfit, 20);
      expect(result.totalProfitPercent, 20);
      expect(result.totalAfterTaxDividends, 18);
      expect(result.holdingDividends.items.single.stock.symbol, 'OPEN');
      expect(result.holdingDividends.total, 9);
      expect(result.holdingDividends.percentOf(result.totalMarketValue), 7.5);
    });

    test('部分减仓后，弹窗个股按净投入计算，顶部汇总沿用有效投入', () {
      final result = StockCalculator.calculateAssetSummary(
        [stock(shares: 5, price: 12, profit: 20)],
        {
          'TEST': [
            trade(),
            trade(type: StockConfig.opSellType, price: 12, shares: 5),
          ],
        },
        {
          'TEST': [dividend()],
        },
        'USD',
      );
      final item = result.holdingProfits.single.values;
      expect(item.amount(false), 20);
      expect(item.percent(false), 50);
      expect(item.amount(true), 29);
      expect(item.percent(true), 72.5);
      expect(result.holdingInvestment, 100);
      expect(result.totalProfitPercent, 20);
    });

    test('市值股息率按本轮近12个月税后到账计算，组合分母包含无股息的持仓', () {
      final now = DateTime.now();
      final cutoff = DateTime(now.year - 1, now.month, now.day);
      final first = stock(symbol: 'AAA', value: 200).openIn('FUTU');
      final second = stock(symbol: 'AAA', value: 300).openIn('IBKR');
      final summary = StockCalculator.calculateAssetSummary(
        [first, second, stock(symbol: 'BBB', value: 500)],
        {},
        {
          first.positionKey: [
            dividend(date: cutoff.subtract(const Duration(days: 1))),
            dividend(date: cutoff),
            dividend(date: now.add(const Duration(days: 1))),
          ],
          second.positionKey: [
            DividendRecord(
              date: now,
              amount: 1,
              shares: 100,
              currency: 'HKD',
              receivedAmount: 48,
            ),
          ],
        },
        'USD',
      );
      final income = summary.holdingDividends;
      expect(income.total, 24);
      expect(income.items.first.marketYield, 4.5);
      expect(income.items.last.marketYield, 2);
      expect(income.marketYield(summary.totalMarketValue), 1.5);
      expect(income.percentOf(summary.totalMarketValue), 2.4);
      expect(income.marketYield(0), 0);
      expect(income.marketYield(double.nan), isNaN);
    });

    test('持仓股息按派息币种换算，优先用实收额，排除未来派息和清仓记录', () {
      final result = StockCalculator.calculateAssetSummary(
        [stock(), stock(symbol: 'B'), stock(symbol: 'C', shares: 0)],
        {},
        {
          'TEST': [
            DividendRecord(
              date: DateTime(2025),
              amount: 1,
              shares: 200,
              receivedAmount: 40,
              currency: 'HKD',
            ),
            dividend(),
          ],
          'B': [dividend(date: DateTime.now().add(const Duration(days: 1)))],
          'C': [dividend(currency: 'XXX')],
        },
        'USD',
      );
      final income = result.holdingDividends;
      expect(income.items.single.amount, 14);
      expect(income.items.single.byCurrency, {
        'HKD': (original: 40.0, converted: 5.0),
        'USD': (original: 9.0, converted: 9.0),
      });
      expect(income.total, 14);
      expect(income.usesExchangeRates, isTrue);
      expect(
        income.percentOf(result.totalMarketValue),
        closeTo(14 / 240 * 100, 1e-8),
      );
      expect(result.totalAssets, 240);
      expect(result.totalProfit, 40);
    });

    test('持仓股息按派息原币归并，切换币种只影响折算值', () {
      final rows = [
        dividend(currency: 'CNY', amount: 7),
        dividend(currency: 'CNY', amount: 14),
      ];
      for (final target in ['CNY', 'USD']) {
        final income = StockCalculator.calculateAssetSummary(
          [stock()],
          {},
          {'TEST': rows},
          target,
        ).holdingDividends;
        final value = target == 'CNY' ? 189.0 : 27.0;
        expect(income.items.single.byCurrency, {
          'CNY': (original: 189.0, converted: value),
        });
        expect(income.total, value);
        expect(income.usesExchangeRates, target != 'CNY');
      }
    });

    test('缺少汇率时不展示部分股息合计，无持仓时比例为零', () {
      final income = StockCalculator.calculateAssetSummary(
        [stock(), stock(symbol: 'B')],
        {},
        {
          'TEST': [dividend()],
          'B': [dividend(currency: 'XXX')],
        },
        'USD',
      ).holdingDividends;
      expect(income.total, isNaN);
      expect(income.percentOf(240), isNaN);
      expect(income.items.first.amount, 9);
      expect(income.items.last.byCurrency['XXX']!.original, 9);
      expect(income.items.last.byCurrency['XXX']!.converted, isNaN);
      final empty = StockCalculator.calculateAssetSummary(
        [],
        {},
      ).holdingDividends;
      expect(empty.total, 0);
      expect(empty.percentOf(0), 0);
      expect(empty.percentOf(double.nan), isNaN);
    });

    test('closed-only portfolio has zero holding profit and return', () {
      final result = StockCalculator.calculateAssetSummary(
        [stock(symbol: 'CLOSED', shares: 0, profit: 25)],
        {
          'CLOSED': [trade(), trade(type: StockConfig.opSellType, price: 12.5)],
        },
      );
      expect(result.totalProfit, 0);
      expect(result.totalProfitPercent, 0);
      expect(result.totalCost, 0);
      expect(result.totalRealizedPL, 25);
    });

    test(
      'partial sale changes holdings without treating proceeds as stock assets',
      () {
        final records = [
          trade(price: 10, shares: 10),
          trade(type: StockConfig.opSellType, price: 15, shares: 4),
        ];
        final holding = StockCalculator.recalculateFromRecords(
          stock(price: 15),
          records,
        );
        final summary = StockCalculator.calculateAssetSummary(
          [holding],
          {'TEST': records},
          {},
          'USD',
        );

        expect(summary.totalMarketValue, 90);
        expect(summary.totalSellAmount, 60);
        expect(summary.totalAssets, 90);
        expect(summary.totalProfit, 50);
        expect(
          AssetCalculator.calculateTotalAssets(
            [CashAccount(id: 'sale-cash', balance: 60)],
            summary.totalAssets,
            'USD',
          ),
          150,
        );
      },
    );

    test('reinvested sale proceeds are counted only in current holdings', () {
      final records = [
        trade(price: 10, shares: 10),
        trade(type: StockConfig.opSellType, price: 15, shares: 4),
        trade(price: 20, shares: 3),
      ];
      final holding = StockCalculator.recalculateFromRecords(
        stock(price: 20),
        records,
      );
      final summary = StockCalculator.calculateAssetSummary(
        [holding],
        {'TEST': records},
        {},
        'USD',
      );

      expect(summary.totalMarketValue, 180);
      expect(summary.totalSellAmount, 60);
      expect(summary.totalAssets, 180);
      expect(summary.totalProfit, 80);
      expect(
        AssetCalculator.calculateTotalAssets([], summary.totalAssets, 'USD'),
        180,
      );
    });

    test('missing histories produce finite totals', () {
      final result = StockCalculator.calculateAssetSummary(
        [stock()],
        {},
        null,
        'USD',
      );
      expect(result.totalProfit, 20);
      expect(result.totalProfitPercent, 0);
      expect(result.totalCost, 0);
      expect(result.totalAfterTaxDividends, 0);
    });
  });

  group('dividend aggregation', () {
    test('trailing year includes cutoff and excludes older dividends', () {
      final now = DateTime.now();
      final cutoff = DateTime(now.year - 1, now.month, now.day);
      final result = StockCalculator.calculateDividendItem(
        stock(),
        [trade()],
        [
          dividend(date: cutoff.subtract(const Duration(days: 1)), amount: 2),
          dividend(date: cutoff),
          dividend(date: DateTime(now.year, now.month, now.day), amount: 3),
        ],
      );
      expect(result.totalAfterTaxDividends, 54);
      expect(result.trailingAfterTaxDividends, 36);
      expect(result.currentCost, 100);
      expect(result.currentMarketValue, 120);
      expect(result.costDividendYield, 36);
      expect(result.marketDividendYield, 30);
      expect(result.latestDividendDate, DateTime(now.year, now.month, now.day));
      expect(result.recordCount, 3);
    });

    test('closed position retains dividend history with zero yields', () {
      final result = StockCalculator.calculateDividendItem(
        stock(shares: 0),
        [],
        [dividend()],
      );
      expect(result.totalAfterTaxDividends, 9);
      expect(result.costDividendYield, 0);
      expect(result.marketDividendYield, 0);
    });

    test(
      'global overview weights yields by converted cost and market value',
      () {
        final recent = DateTime.now().subtract(const Duration(days: 1));
        final result = StockCalculator.calculateGlobalDividendOverview(
          [
            stock(symbol: 'US'),
            stock(symbol: 'HK', currency: 'HKD', price: 160),
            stock(symbol: 'NONE'),
          ],
          {
            'US': [trade()],
            'HK': [trade(price: 80)],
          },
          {
            'US': [dividend(date: recent)],
            'HK': [dividend(date: recent, amount: 16, currency: 'HKD')],
          },
          'USD',
        );
        expect(result.items.map((i) => i.symbol), ['US', 'HK']);
        expect(result.totalAfterTaxDividends, 27);
        expect(result.trailingAfterTaxDividends, 27);
        expect(result.totalCurrentCost, 200);
        expect(result.totalCurrentMarketValue, 320);
        expect(result.costDividendYield, 13.5);
        expect(result.marketDividendYield, 8.4375);
      },
    );

    test('股息记录按年排除未来日期，跨币种折算后再计算贡献', () {
      final today = DateTime.now();
      final result = StockCalculator.calculateGlobalDividendOverview(
        [
          stock(symbol: 'US'),
          stock(symbol: 'HK', currency: 'HKD'),
          stock(symbol: 'OLD'),
        ],
        const {},
        {
          'US': [
            dividend(date: today),
            dividend(date: today.add(const Duration(days: 1))),
          ],
          'HK': [dividend(date: today, amount: 16, currency: 'HKD')],
          'OLD': [dividend(date: DateTime(today.year - 1, 1))],
        },
        'USD',
        year: today.year,
      );
      expect(result.items.map((i) => i.symbol), ['US', 'HK']);
      expect(result.items.first.recordCount, 1);
      expect(result.items.first.latestDividendDate, today);
      expect(result.totalAfterTaxDividends, 27);
      expect(
        result.items.first.totalAfterTaxDividends /
            result.totalAfterTaxDividends,
        closeTo(1 / 3, .0001),
      );
    });

    test('empty global dividend overview has no NaN yields', () {
      final result = StockCalculator.calculateGlobalDividendOverview(
        [],
        {},
        {},
        'USD',
      );
      expect(result.items, isEmpty);
      expect(result.costDividendYield, 0);
      expect(result.marketDividendYield, 0);
      expect(result.totalAfterTaxDividends, 0);
    });
  });

  group('sorting', () {
    test('market value order uses converted currency and preserves input', () {
      final source = [
        stock(symbol: 'HK', currency: 'HKD', price: 80),
        stock(symbol: 'US', price: 20),
      ];
      expect(
        StockCalculator.sortStocks(
          source,
          'holdings',
          false,
          'USD',
        ).map((s) => s.symbol),
        ['US', 'HK'],
      );
      expect(source.map((s) => s.symbol), ['HK', 'US']);
      expect(
        StockCalculator.sortStocks(
          source,
          'holdings',
          true,
          'USD',
        ).map((s) => s.symbol),
        ['HK', 'US'],
      );
    });
    test('equal market values use share count to break ties', () {
      final source = [
        stock(symbol: 'A', price: 20, shares: 5),
        stock(symbol: 'B', price: 10, shares: 10),
      ];
      expect(
        StockCalculator.sortStocks(
          source,
          'holdings',
          false,
          'USD',
        ).first.symbol,
        'B',
      );
    });
    test('legacy profit sorting falls back to converted market value', () {
      final source = [
        stock(symbol: 'HK', currency: 'HKD', profit: 160, price: 80),
        stock(symbol: 'US', profit: 10, price: 20),
      ];
      expect(
        StockCalculator.sortStocks(
          source,
          'profit',
          false,
          'USD',
        ).map((s) => s.symbol),
        ['US', 'HK'],
      );
    });
    test('name sorting supports both directions', () {
      final source = [stock(symbol: 'B'), stock(symbol: 'A')];
      expect(
        StockCalculator.sortStocks(source, 'name', true, 'USD').first.symbol,
        'A',
      );
      expect(
        StockCalculator.sortStocks(source, 'name', false, 'USD').first.symbol,
        'B',
      );
    });
  });
}
