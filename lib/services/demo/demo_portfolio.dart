import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../models/asset_account.dart';
import '../../models/asset_activity.dart';
import '../../models/asset_movement.dart';
import '../../models/asset_category.dart';
import '../../models/deposit_term.dart';
import '../../models/dividend_announcement.dart';
import '../../models/stock_model.dart';
import '../asset_history.dart';
import '../profit_history_fx.dart';
import '../../utils/stock_calculator.dart';
import '../../utils/currency_util.dart';
import '../serde/closed_position.dart';
import '../serde/stock_snapshot.dart';
import 'demo_assets.dart';
import 'demo_sources.dart';
import 'demo_stocks.dart';

/// Owned by one route. No static session switch: callbacks from a popped route
/// can only reach this object, never the user's files or sync services.
class DemoPortfolio {
  final DateTime now;
  final dividendEstimatesRevision = ValueNotifier<int>(0);
  final estimates = <String, DividendEstimateOverride>{};
  late StockSnapshot _stocks;
  final int seed;
  // 各部分使用独立随机序列，增减某类样例不会改变其他页的金额。
  late final market = DemoStocks(now, math.Random(seed));
  late final crypto = DemoExchange.create(now, seed ^ 0x43aa);

  late final List<AssetActivity> _activity;
  late List<AssetBase> _assets;
  late List<AssetCategory> _categories;
  late List<String> _order = _categories.map((c) => c.id).toList();

  DemoPortfolio(this.now, {int? seed})
    : seed = seed ?? math.Random.secure().nextInt(1 << 31) {
    _stocks = market.snapshot;
    final data = DemoAssets(now, math.Random(this.seed ^ 0x26bc));
    _categories = data.categories;
    _assets = data.assets;
    _activity = data.activity;
  }

  // 以会话初始账本为曲线终点，后续练习交易不回写历史。
  double get _openingProfit {
    final initial = market.snapshot;
    return StockCalculator.calculateAssetSummary(
          initial.stocks,
          initial.operations,
          initial.dividends,
        ).totalProfit -
        StockCalculator.performanceAdjustment(
          initial.stocks,
          initial.operations,
          'USD',
        );
  }

  double get _change => (seed.isEven ? -1.0 : 1.0) * (40 + seed % 230);

  // 首次进入时汇率可能还在加载，按当前汇率重算初始组合，避免缓存无效金额。
  double get todayBaseline => _openingProfit - _change;

  Future<(String, double)?> loadTodayBaseline() async =>
      (localPortfolioDay(now), todayBaseline);

  // Use the same synthetic FX series as the demo overview, never user files.
  Future<List<PortfolioDay>> portfolioDays() async =>
      PortfolioDay.current(const [], const [], const [], 0, now: now)?.demo() ??
      [];

  Future<List<ProfitSnapshot>> loadIntradayProfitHistory({
    String targetCurrency = 'USD',
  }) async {
    final local = now.toLocal();
    final midnight = DateTime(local.year, local.month, local.day);
    final span = math.min(
      const Duration(hours: 3).inMicroseconds,
      now.difference(midnight).inMicroseconds,
    );
    final count = math.min(18, span);
    final random = math.Random(seed);
    final start = todayBaseline;
    return convertProfitHistory(
      [
        for (var i = 0; i <= count; i++)
          ProfitSnapshot(
            time: count == 0
                ? now
                : now.subtract(
                    Duration(microseconds: span * (count - i) ~/ count),
                  ),
            totalProfit:
                start +
                (count == 0 ? _change : _change * i / count) +
                (i == 0 || i == count ? 0 : random.nextDouble() * 70 - 35),
          ),
      ],
      targetCurrency,
      now: now,
      readDays: portfolioDays,
    );
  }

  Future<List<ProfitSnapshot>> loadDailyProfitHistory({
    String targetCurrency = 'USD',
  }) async {
    final initial = market.snapshot;
    // Give demo positions their own synthetic paths. The displayed portfolio
    // is their sum; no real account or historical quote cache is consulted.
    final paths = [
      for (final s in initial.stocks)
        (
          profitCycleKey(s, initial.operations[s.positionKey]!),
          CurrencyUtil.convertCurrency(s.profitLossAmount, s.currency, 'USD'),
          null as DateTime?,
        ),
      for (final p in initial.closed)
        (
          profitCycleKey(p.stock, p.operations),
          CurrencyUtil.convertCurrency(p.profit ?? 0, p.stock.currency, 'USD'),
          p.sale.date,
        ),
    ];
    final payments = [
      for (final stock in initial.stocks)
        if (stock.shares > 0)
          ...initial.dividends[stock.positionKey] ?? const <DividendRecord>[],
    ];
    ProfitSnapshot sample(int i) {
      final time = DateTime(
        now.year,
        now.month,
        now.day - i,
        now.hour,
        now.minute,
        now.second,
      );
      final parts = {
        for (final (j, path) in paths.indexed)
          if (path.$3 == null || time.isBefore(path.$3!))
            path.$1: path.$2 * (1 - i / 365) + math.sin(i / (10 + j) + j) * 32,
      };
      final amount = parts.values.fold(0.0, (a, b) => a + b);
      return ProfitSnapshot(
        time: time,
        totalProfit: amount,
        holdingProfit: amount,
        cycleProfits: parts,
        holdingDividends: payments
            .where((d) => !d.date.isAfter(time))
            .fold<double>(
              0,
              (sum, d) =>
                  sum +
                  CurrencyUtil.convertCurrency(
                    d.afterTaxAmount,
                    d.currency,
                    'USD',
                  ),
            ),
      );
    }

    return convertProfitHistory(
      [for (var i = 360; i > 0; i--) sample(i)],
      targetCurrency,
      now: now,
      readDays: portfolioDays,
    );
  }

  Future<StockSnapshot> loadStockSnapshot() async => _stocks;

  Future<StockSnapshot> commitStocks(
    List<StockModel> stocks,
    Map<String, List<OperationRecord>>? operations,
    Map<String, List<DividendRecord>>? receipts, {
    StockSnapshot? base,
    List<ClosedPosition>? closed,
  }) async {
    if (base != null && !identical(base, _stocks)) {
      throw StateError('Position changed');
    }
    // The page updates its maps in place when it accepts a committed snapshot.
    return _stocks = StockSnapshot(
      List.of(stocks),
      Map.of(operations ?? _stocks.operations),
      Map.of(receipts ?? _stocks.dividends),
      closed: closed ?? _stocks.closed,
    ).recalculated;
  }

  Future<StockSnapshot> saveOperationRecords(
    Map<String, List<OperationRecord>> rows, {
    StockSnapshot? base,
  }) => commitStocks(_stocks.stocks, rows, null, base: base);
  Future<StockSnapshot> saveDividendRecords(
    Map<String, List<DividendRecord>> rows, {
    StockSnapshot? base,
  }) => commitStocks(_stocks.stocks, null, rows, base: base);

  Map<String, String> get _names => {
    for (final c in _categories)
      if (c.customName != null) c.id: c.customName!,
  };
  static List<AssetBase> _copy(List<AssetBase> assets) => [
    for (final a in assets) AssetBase.fromJson(a.toJson()),
  ];

  void _replaceAssets(List<AssetBase> next, {Map<String, String>? previous}) {
    _activity.addAll(
      AssetActivity.changes(
        _assets,
        next,
        beforeCategoryNames: previous ?? _names,
        afterCategoryNames: _names,
      ),
    );
    _assets = _copy(next);
  }

  Future<List<AssetBase>> loadAssets({bool renewDeposits = true}) async {
    if (renewDeposits) {
      final time = DateTime.now();
      _replaceAssets([
        for (final a in _assets) a is TimeDeposit ? a.renewedThrough(time) : a,
      ]);
    }
    return _copy(_assets);
  }

  Future<(List<AssetBase>, List<AssetCategory>, List<String>)>
  loadCategoryState({bool renewDeposits = true}) async => (
    await loadAssets(renewDeposits: renewDeposits),
    List.of(_categories),
    List.of(_order),
  );
  Future<void> saveAssets(List<AssetBase> assets) async =>
      _replaceAssets(assets);
  Future<List<AssetBase>> recordAssetMovement(AssetMovement movement) async {
    final now = DateTime.now();
    final result = movement.apply(_assets, time: now);
    final activity = result.activity(movement, now, _names);
    _assets = result.replaceIn(_assets);
    _activity.add(activity);
    return _copy(_assets);
  }

  Future<void> saveCategoryState(
    List<AssetCategory> categories,
    List<String> order,
  ) async {
    final previous = _names;
    _categories = List.of(categories);
    _order = List.of(order);
    _replaceAssets(_assets, previous: previous);
  }

  Future<List<DepositTerm>> loadDepositTerms() async =>
      DepositTerm.collect(await loadAssets(), _activity);
  Future<void> recordInterest(
    DepositTerm term,
    double amount,
    DateTime date,
    bool capitalized,
  ) async {
    final row = term.record(amount, date, capitalized, DateTime.now());
    _activity.removeWhere((item) => item.id == row.id);
    _activity.add(row);
  }

  Future<List<AssetActivity>> loadAssetActivity() async => List.of(_activity);
  Future<void> annotateAssetActivity(String id, String note) async {
    final i = _activity.indexWhere((a) => a.id == id);
    _activity[i] = _activity[i].withNote(note.trim());
  }
}
