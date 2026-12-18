import '../models/calculator_models.dart';
import '../models/stock_model.dart';

/// 只汇总已经算好的原币和折算值，不在界面重新换汇、舍入或跳过缺失汇率。
class HoldingDividendGroup {
  final List<HoldingDividendItem> accounts;
  final Map<String, DividendAmounts> amounts = {};
  HoldingDividendGroup._(this.accounts) {
    for (final item in accounts) {
      for (final entry in item.byCurrency.entries) {
        final previous = amounts[entry.key];
        amounts[entry.key] = (
          original: (previous?.original ?? 0) + entry.value.original,
          converted: (previous?.converted ?? 0) + entry.value.converted,
        );
      }
    }
  }

  StockModel get stock => accounts.first.stock;
  double get amount => amounts.values.fold(0.0, (s, v) => s + v.converted);

  static List<HoldingDividendGroup> from(HoldingDividends dividends) {
    final groups = <String, List<HoldingDividendItem>>{};
    for (final item in dividends.items) {
      (groups[item.stock.securityKey] ??= []).add(item);
    }
    return groups.values.map(HoldingDividendGroup._).toList()..sort((a, b) {
      if (a.amount.isFinite != b.amount.isFinite) {
        return a.amount.isFinite ? -1 : 1;
      }
      final order = b.amount.compareTo(a.amount);
      return order != 0 ? order : a.stock.symbol.compareTo(b.stock.symbol);
    });
  }
}

typedef DividendSecurity = (String, String);
typedef DividendAccount = (String?, bool);

/// 筛选后再按证券与计价币种汇总。保留当前和已平仓的独立入口，
/// 日历仍能定位原记录，不用新持仓的成本或股数解释历史到账。
class DividendGroup {
  final List<GlobalDividendStockItem> items;
  DividendGroup(this.items);

  static DividendSecurity keyOf(StockModel s) => (s.securityKey, s.currency);
  static DividendAccount accountOf(GlobalDividendStockItem i) =>
      (i.stock.institutionId, i.currentShares > 0);
  static List<DividendGroup> from(GlobalDividendOverview overview) {
    final groups = <DividendSecurity, List<GlobalDividendStockItem>>{};
    for (final item in overview.items) {
      (groups[keyOf(item.stock)] ??= []).add(item);
    }
    return groups.values.map(DividendGroup.new).toList();
  }

  StockModel get stock => items.first.stock;
  DividendSecurity get key => keyOf(stock);
  String get symbol => stock.symbol;
  String get companyName => stock.companyName;
  String get currency => stock.currency;
  bool get hasHoldings => items.any((i) => i.currentShares > 0);
  bool get expandable => items.length > 1;
  int get accountCount =>
      items.map((i) => i.stock.institutionId).toSet().length;
  int get recordCount => items.fold(0, (sum, i) => sum + i.recordCount);
  double get totalAfterTaxDividends =>
      items.fold(0.0, (sum, i) => sum + i.totalAfterTaxDividends);
  List<DividendRecord> get records => [
    for (final item in items) ...item.records,
  ];
}
