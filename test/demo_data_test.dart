import 'package:assets/config/institution.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/crypto/crypto_models.dart';
import 'package:assets/models/deposit_term.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/demo/demo_portfolio.dart';
import 'package:assets/services/demo/demo_sources.dart';
import 'package:assets/services/serde/closed_position.dart';
import 'package:assets/utils/corporate_action_policy.dart';
import 'package:assets/utils/stock_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart' show initializeTestStorage;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('A capture seed replays each portfolio without sharing edits', () async {
    final now = DateTime.now();
    Future<List<Object>> values(DemoPortfolio demo) async {
      final snapshot = await demo.loadStockSnapshot();
      await demo.crypto.refresh();
      addTearDown(demo.crypto.dispose);
      return [
        for (final s in snapshot.stocks) (s.symbol, s.currentPrice, s.shares),
        for (final a in (await demo.loadAssets()).whereType<CashAccount>())
          (a.id, a.balance),
        demo.crypto.totalUsd,
      ];
    }

    final first = DemoPortfolio(now);
    final expected = await values(first);
    expect(await values(DemoPortfolio(now, seed: first.seed)), expected);
    expect(
      await values(DemoPortfolio(now, seed: first.seed ^ 1)),
      isNot(expected),
    );
  });

  test('Demo charts match initial ledger after conversion and remain stable after practice trades', () async {
    final storage = await initializeTestStorage();
    addTearDown(() => storage.deleteSync(recursive: true));
    for (final seed in [15, 16]) {
      final demo = DemoPortfolio(DateTime(2028, 2, 29, 16), seed: seed);
      final snapshot = await demo.loadStockSnapshot();
      final summary = StockCalculator.calculateAssetSummary(
        snapshot.stocks,
        snapshot.operations,
        snapshot.dividends,
      );
      final expected =
          summary.totalProfit -
          StockCalculator.performanceAdjustment(
            snapshot.stocks,
            snapshot.operations,
            'USD',
          );
      final curve = await demo.loadIntradayProfitHistory(targetCurrency: 'CNY');
      expect(curve.last.totalProfit, closeTo(expected * 7, .001));
      expect(curve.first.totalProfit, closeTo(demo.todayBaseline * 7, .001));
      final daily = await demo.loadDailyProfitHistory();
      expect(daily, hasLength(360));
      expect(
        daily.any((p) => p.holdingAmount(true) > p.holdingAmount(false)),
        isTrue,
      );
      final cny = await demo.loadDailyProfitHistory(targetCurrency: 'CNY');
      final days = await demo.portfolioDays();
      for (final index in [0, 180, 359]) {
        final date = daily[index].time.toIso8601String().substring(0, 10);
        final rate = days.singleWhere((day) => day.day == date).rates['CNY']!;
        expect(
          cny[index].totalProfit,
          closeTo(daily[index].totalProfit * rate, .00001),
        );
      }
      expect(daily.every((point) => point.totalProfit.isFinite), isTrue);
      await demo.commitStocks([], {}, {}, base: snapshot);
      expect(
        (await demo.loadIntradayProfitHistory()).last.totalProfit,
        closeTo(expected, .001),
      );
    }
  });
  test(
    'Every market has reconciled trades, closed lots, receipts and events',
    () async {
      for (var seed = 0; seed < 8; seed++) {
        final demo = DemoPortfolio(DateTime(2028, 2, 29), seed: seed);
        final snapshot = await demo.loadStockSnapshot();
        final held = snapshot.stocks;
        final markets = held
            .where((s) => !s.isCustom)
            .map((s) => s.marketType)
            .toSet();
        expect(markets, hasLength(5));
        expect(held.where((s) => s.isCustom).length, greaterThanOrEqualTo(2));
        expect(
          snapshot.closed.where((s) => s.stock.isCustom).length,
          greaterThanOrEqualTo(2),
        );
        for (final market in markets) {
          expect(
            held.where((s) => s.marketType == market).length,
            greaterThanOrEqualTo(2),
          );
          expect(
            snapshot.closed.where((c) => c.stock.marketType == market).length,
            greaterThanOrEqualTo(2),
          );
        }
        for (final closed in snapshot.closed) {
          final copy = ClosedPosition.fromJson(closed.toJson());
          expect(copy.stats.currentShares, 0);
          expect(copy.dividends.length, greaterThan(1));
        }
        final actions = DemoActions(demo.market);
        final dividends = DemoDividends(demo.market);
        addTearDown(actions.dispose);
        addTearDown(dividends.dispose);
        final splits = <(bool, bool)>{};
        final second = held.singleWhere((s) => s.positionId != null);
        final pair = held.where((s) => s.symbol == second.symbol);
        expect(
          pair.map((s) => s.institutionId),
          unorderedEquals(['FUTU', 'USMART']),
        );
        expect(pair.map((s) => s.positionKey).toSet(), hasLength(2));
        final events = (await dividends.fetch(second)).announcements;
        expect(events.any((e) => e.paymentDate!.isBefore(demo.now)), isTrue);
        for (final stock in held) {
          final trades = snapshot.operations[stock.positionKey]!;
          final stats = StockCalculator.calculateRecordStats(trades);
          expect(stats.hasShareDeficit, isFalse);
          expect(stats.currentShares, stock.shares);
          expect(
            trades.map((t) => t.action),
            containsAll([
              TradeAction.open,
              TradeAction.add,
              TradeAction.reduce,
            ]),
          );
          final receipts = snapshot.dividends[stock.positionKey]!;
          expect(receipts.length, greaterThan(1));
          for (final d in receipts) {
            expect(
              d.shares,
              StockCalculator.calculateRecordStats(
                trades.where((r) => !r.date.isAfter(d.date)).toList(),
              ).currentShares,
            );
            expect(d.afterTaxAmount, greaterThan(0));
          }
          final events = (await actions.fetch(stock)).events;
          expect(CorporateActionPolicy.pending(stock, trades, events), events);
          for (final event in events) {
            expect(event.isValid, isTrue);
            splits.add((event.isReverse, event.isDue(demo.now)));
          }
          final announcements = (await dividends.fetch(stock)).announcements;
          expect(announcements.isEmpty, stock.isCustom);
          expect(
            announcements.every(
              (e) => e.hasCashAmount && e.currency == stock.currency,
            ),
            isTrue,
          );
        }
        expect(splits, hasLength(4));
      }
    },
  );

  test(
    'All asset categories have examples and a usable ledger at month ends',
    () async {
      for (var month = 1; month <= 12; month++) {
        final demo = DemoPortfolio(DateTime(2028, month + 1, 0), seed: month);
        final (assets, categories, order) = await demo.loadCategoryState(
          renewDeposits: false,
        );
        expect(assets.map((a) => a.id).toSet(), hasLength(assets.length));
        expect(order, categories.map((c) => c.id));
        final ids = assets.map((a) => a.institutionId).whereType<String>();
        expect(
          ids,
          containsAll(['IBKR', 'FUTU', 'USMART', 'WECHATPAY', 'ALIPAYHK']),
        );
        for (final id in ids) {
          expect(Institution.find(id), isNotNull, reason: id);
        }
        expect(
          assets
              .where((a) => a.categoryKey == 'cash')
              .take(3)
              .map((a) => a.institutionId),
          ['CHASE', 'WECHATPAY', 'FUTU'],
        );
        for (final category in categories) {
          expect(
            assets.where((a) => a.categoryKey == category.id).length,
            greaterThanOrEqualTo(2),
          );
        }
        final history = await demo.loadAssetActivity();
        for (final action in [
          'create',
          'edit',
          'move',
          'renew',
          'interest',
          'delete',
        ]) {
          expect(
            history.where((a) => a.action == action).length,
            greaterThanOrEqualTo(2),
            reason: action,
          );
        }
        final terms = DepositTerm.collect(assets, history);
        expect(terms.where((t) => t.paid && t.renewed), hasLength(2));
        expect(
          terms.where((t) => !t.paid && !t.date.isAfter(demo.now)).length,
          greaterThanOrEqualTo(2),
        );
        expect(
          terms.where((t) => !t.paid && t.date.isAfter(demo.now)).length,
          greaterThanOrEqualTo(5),
        );
        expect(
          terms.where((t) => !t.paid && t.current),
          hasLength(assets.whereType<TimeDeposit>().length),
        );
      }
    },
  );

  test(
    'Regular and both lead account types refresh from the same mock balances',
    () async {
      final store = DemoPortfolio(DateTime.now(), seed: 17).crypto;
      addTearDown(store.dispose);
      await store.refresh();
      final total = store.totalUsd;
      expect(store.errors, isEmpty);
      expect(store.incomplete, isFalse);
      final accounts = store.connections;
      for (final market in CryptoLeadMarket.values) {
        expect(
          accounts
              .where(
                (c) =>
                    c.role == CryptoAccountRole.lead && c.leadMarket == market,
              )
              .length,
          greaterThanOrEqualTo(2),
        );
      }
      final regular = accounts.where(
        (c) => c.role == CryptoAccountRole.regular,
      );
      expect(regular.length, greaterThanOrEqualTo(2));
      for (final c in regular) {
        final data = store.snapshot(c.id)!;
        expect(data.balances.length, greaterThan(1));
        for (final balance in data.balances) {
          expect(balance.available! + balance.frozen!, balance.quantity);
        }
        expect(
          data.positions.map((p) => p.wallet),
          containsAll(['USDⓈ-M', 'COIN-M']),
        );
        expect(data.positions.map((p) => p.isLong), containsAll([true, false]));
        expect(
          data.subtotal(CryptoWalletKind.spot),
          data.balances.map((b) => b.valueUsd!).reduce((a, b) => a + b),
        );
      }
      await store.refresh();
      expect(store.totalUsd, total);
    },
  );
}
