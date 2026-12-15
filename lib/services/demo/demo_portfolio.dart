import 'dart:math' as math;
import '../../utils/currency_util.dart';
import '../../utils/trading_day_util.dart';
import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../../models/asset_account.dart';
import '../../models/asset_activity.dart';
import '../../models/deposit_term.dart';
import '../../models/asset_category.dart';
import '../../models/dividend_announcement.dart';
import '../../models/stock_model.dart';
import '../serde/closed_position.dart';
import '../serde/stock_snapshot.dart';
import 'demo_sources.dart';

/// Owned by one route. No static session switch: callbacks from a popped route
/// can only reach this object, never the user's files or sync services.
class DemoPortfolio {
  final DateTime now;
  final estimates = <String, DividendEstimateOverride>{};
  late StockSnapshot _stocks;
  late final crypto = DemoExchange.create(now);
  final List<AssetActivity> _activity = [];
  List<AssetBase> _assets = [];
  List<AssetCategory> _categories = AssetCategory.builtIns;
  late List<String> _order = _categories.map((c) => c.id).toList();

  DemoPortfolio(this.now) {
    StockModel stock(
      String code,
      String name,
      String english,
      double price,
      double change,
    ) => StockModel(
      symbol: code,
      companyName: name,
      englishName: english,
      currentPrice: price,
      shares: 0,
      totalValue: 0,
      profitLossPercent: 0,
      profitLossAmount: 0,
      isPositive: true,
      marketType: 'NASDAQ',
      secid: '105.$code',
      changePercent: change,
    );
    OperationRecord trade(int days, double price, {bool sell = false}) =>
        OperationRecord(
          date: now.subtract(Duration(days: days)),
          type: sell ? StockConfig.opSellType : StockConfig.opBuyType,
          action: sell ? TradeAction.close : TradeAction.open,
          description: '',
          amount: price,
          shares: 20,
        );
    DividendRecord receipt(int days, double amount) => DividendRecord(
      date: now.subtract(Duration(days: days)),
      amount: amount,
      shares: 20,
      taxRate: .1,
      currency: 'USD',
    );
    _stocks = StockSnapshot(
      [
        stock('AAPL', '苹果', 'Apple', 225, 1.2),
        stock('NVDA', '英伟达', 'NVIDIA', 138, -.8),
      ],
      {
        'AAPL': [trade(430, 190)],
        'NVDA': [trade(260, 148)],
      },
      {
        'AAPL': [
          for (final d in [89, 180, 271, 361]) receipt(d, .25),
        ],
        'NVDA': [receipt(35, .01), receipt(125, .01)],
      },
      closed: [
        ClosedPosition(
          stock: stock('MSFT', '微软', 'Microsoft', 410, 0),
          operations: [trade(24, 410, sell: true), trade(160, 380)],
          dividends: [receipt(55, .83)],
        ),
      ],
    ).recalculated;
    _replaceAssets([
      CashAccount(
        id: 'cash',
        name: L10n.t('cash'),
        balance: 3200,
        createdAt: now,
      ),
      TimeDeposit(
        id: 'deposit',
        name: L10n.t('timeDeposit'),
        principal: 12500,
        annualRate: 3.2,
        startDate: DateTime(now.year, now.month - 2, 1),
        durationMonths: 12,
        createdAt: now,
      ),
      WealthProduct(
        id: 'fund',
        name: L10n.t('wealthProduct'),
        shares: 1500,
        nav: 1.12,
        createdAt: now,
      ),
    ]);
  }

  static const _baseline = 470.0;

  Future<(String, double)?> loadTodayBaseline() async =>
      (TradingDayUtil.tradingDayKey(now), _baseline);

  Future<List<ProfitSnapshot>> loadIntradayProfitHistory({
    String targetCurrency = 'USD',
  }) async {
    const values = [470, 474, 483, 481, 491, 495, 487, 498, 500];
    return [
      for (final (index, value) in values.indexed)
        ProfitSnapshot(
          time: now.subtract(
            Duration(minutes: (values.length - index - 1) * 10),
          ),
          totalProfit: CurrencyUtil.convertCurrency(
            value.toDouble(),
            'USD',
            targetCurrency,
          ),
        ),
    ];
  }

  Future<List<ProfitSnapshot>> loadDailyProfitHistory({
    String targetCurrency = 'USD',
  }) async => [
    for (var i = 360; i > 0; i--)
      ProfitSnapshot(
        time: now.subtract(Duration(days: i)),
        totalProfit: CurrencyUtil.convertCurrency(
          _baseline * (1 - i / 365) + math.sin(i / 10) * 32,
          'USD',
          targetCurrency,
        ),
      ),
  ];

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
