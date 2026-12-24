import '../models/calculator_models.dart';
import '../models/stock_model.dart';

typedef DividendSecurity = (String, String);

/// 筛选后再按证券与计价币种汇总。保留当前和已平仓的独立入口，
/// 日历仍能定位原记录，不用新持仓的成本或股数解释历史到账。
class DividendGroup {
  final List<GlobalDividendStockItem> items;
  DividendGroup(this.items);

  static DividendSecurity keyOf(StockModel s) => (s.securityKey, s.currency);
  static List<DividendGroup> from(GlobalDividendOverview overview) {
    final groups = <DividendSecurity, List<GlobalDividendStockItem>>{};
    for (final item in overview.items) {
      (groups[keyOf(item.stock)] ??= []).add(item);
    }
    return groups.values.map(DividendGroup.new).toList();
  }

  StockModel get stock => items.first.stock;

  /// 合并多账户后只借用证券名称与图标，不在标题或副标题显示首个账户。
  late final StockModel labelStock = accountCount > 1
      ? items.first.stock.copyWith(institutionId: '')
      : items.first.stock;
  DividendSecurity get key => keyOf(stock);
  String get symbol => stock.symbol;
  String get companyName => stock.companyName;
  String get currency => stock.currency;
  bool get hasHoldings => items.any((i) => i.currentShares > 0);
  int get accountCount =>
      items.map((i) => i.stock.institutionId).toSet().length;
  int get recordCount => items.fold(0, (sum, i) => sum + i.recordCount);
  double get totalAfterTaxDividends =>
      items.fold(0.0, (sum, i) => sum + i.totalAfterTaxDividends);
  List<DividendRecord> get records => [
    for (final item in items) ...item.records,
  ];
}
