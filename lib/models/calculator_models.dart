import 'stock_model.dart';

/// 操作记录统计结果
class RecordStats {
  final bool hasShareDeficit;
  final double currentShares; // 当前持股数
  final double totalBuyAmount; // 买入总金额
  final double totalSellAmount; // 累计卖出净额
  final int buyCount; // 买入次数
  final int sellCount; // 卖出次数
  final double? maxTradePrice; // 最高交易价
  final double? minTradePrice; // 最低交易价
  final double avgBuyPrice; // 每股净投入，扣除累计卖出净额，不是买入成交均价
  final double netCost; // 校正后的净投入，独立累计以避免大额历史流水相减丢失精度
  final double profitAdjustment;

  const RecordStats({
    this.currentShares = 0,
    this.hasShareDeficit = false,
    this.totalBuyAmount = 0,
    this.totalSellAmount = 0,
    this.buyCount = 0,
    this.sellCount = 0,
    this.maxTradePrice,
    this.minTradePrice,
    this.avgBuyPrice = 0,
    this.netCost = 0,
    this.profitAdjustment = 0,
  });
}

/// 同一只股票可能以多种币种派息。每组保留原币金额和同一时点的折算值。
typedef DividendAmounts = ({double original, double converted});

class HoldingDividendItem {
  final StockModel stock;
  final Map<String, DividendAmounts> byCurrency;

  // 两者与组合市值使用同一展示币种，避免弹窗打开时再次换汇。
  final double marketValue;
  final double trailingReceived;

  const HoldingDividendItem({
    required this.stock,
    required this.byCurrency,
    required this.marketValue,
    required this.trailingReceived,
  });

  double get marketYield => _dividendPercent(trailingReceived, marketValue);

  double get amount =>
      byCurrency.values.fold(0.0, (sum, item) => sum + item.converted);
}

/// 仅含本轮持仓已到账的税后股息，排序和合计使用组合展示币种。
class HoldingDividends {
  final List<HoldingDividendItem> items;
  final bool usesExchangeRates;

  const HoldingDividends({
    this.items = const [],
    this.usesExchangeRates = false,
  });

  double get total => items.fold(0.0, (sum, item) => sum + item.amount);

  double percentOf(double marketValue) => _dividendPercent(total, marketValue);

  double marketYield(double marketValue) => _dividendPercent(
    items.fold<double>(0, (sum, item) => sum + item.trailingReceived),
    marketValue,
  );
}

double _dividendPercent(double amount, double marketValue) {
  if (!amount.isFinite || !marketValue.isFinite) return double.nan;
  return marketValue > 0 ? amount / marketValue * 100 : 0;
}

/// 已折算到同一显示币种。各账户持仓单独计算，汇总时使用全部持仓的有效投入。
class HoldingProfit {
  final double profit;
  final double investment;
  final double dividends;

  const HoldingProfit(this.profit, this.investment, this.dividends);

  double amount(bool included) => included ? profit + dividends : profit;

  double percent(bool included) {
    final value = amount(included);
    if (!value.isFinite || !investment.isFinite) return double.nan;
    return investment > 0 ? value / investment * 100 : 0;
  }
}

typedef HoldingProfitItem = ({StockModel stock, HoldingProfit values});

/// 资产汇总结果
class AssetSummary {
  final double totalAssets; // 股票当前资产 = 当前持仓市值
  final double totalMarketValue; // 总市值，仅当前持仓
  final double totalCost; // 未平仓股票有效净投入，包含持仓校正后的成本
  final double totalProfit; // 仅仍有持仓股票的累计盈亏，包含其部分减仓盈亏
  final double totalRealizedPL; // 历史已平仓股票盈亏，不含部分卖出
  final List<HoldingProfitItem> holdingProfits;
  final double holdingInvestment; // 仍持仓股票的有效投入，含校正，未扣减卖出净额
  final double totalProfitPercent; // 持仓盈亏率，仅以仍有持仓股票包含成本校正的有效投入基数为分母
  final double totalSellAmount; // 累计卖出净额，仅作为历史交易统计
  final double totalAfterTaxDividends; // 总税后股息
  final HoldingDividends holdingDividends;

  const AssetSummary({
    this.totalAssets = 0,
    this.totalMarketValue = 0,
    this.totalCost = 0,
    this.totalProfit = 0,
    this.totalRealizedPL = 0,
    this.holdingProfits = const [],
    this.holdingInvestment = 0,
    this.totalProfitPercent = 0,
    this.totalSellAmount = 0,
    this.totalAfterTaxDividends = 0,
    this.holdingDividends = const HoldingDividends(),
  });
}

/// 单只股票的全局股息聚合结果（币种为股票自身币种）
class GlobalDividendStockItem {
  final StockModel stock;
  String get symbol => stock.symbol;
  String get companyName => stock.companyName;
  String get marketType => stock.marketType;
  String get currency => stock.currency;
  double get currentShares => stock.shares;
  final double currentCost; // 持仓成本（avgCost × shares，自身币种）
  final double currentMarketValue; // 当前市值（自身币种）
  final double totalAfterTaxDividends; // 所选时段税后股息（自身币种）
  final double trailingAfterTaxDividends; // 近12月税后股息（自身币种）
  final double costDividendYield; // 成本股息率 = trailing / currentCost
  final double marketDividendYield; // 现价股息率 = trailing / currentMarketValue
  final DateTime? latestDividendDate;
  int get recordCount => records.length;
  final List<DividendRecord> records;

  const GlobalDividendStockItem({
    required this.stock,
    required this.currentCost,
    required this.currentMarketValue,
    required this.totalAfterTaxDividends,
    required this.trailingAfterTaxDividends,
    required this.costDividendYield,
    required this.marketDividendYield,
    required this.latestDividendDate,
    required this.records,
  });
}

/// 全局股息汇总结果（金额已转换为目标币种）
class GlobalDividendOverview {
  final List<GlobalDividendStockItem> items;
  final double totalAfterTaxDividends;
  final double trailingAfterTaxDividends;
  final double totalCurrentCost;
  final double totalCurrentMarketValue;
  final double costDividendYield;
  final double marketDividendYield;

  const GlobalDividendOverview({
    this.items = const [],
    this.totalAfterTaxDividends = 0,
    this.trailingAfterTaxDividends = 0,
    this.totalCurrentCost = 0,
    this.totalCurrentMarketValue = 0,
    this.costDividendYield = 0,
    this.marketDividendYield = 0,
  });
}
