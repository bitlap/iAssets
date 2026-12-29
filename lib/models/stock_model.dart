import 'corporate_action.dart';
import '../services/serde/replicated_document.dart' show newStorageId;
import 'trade_action.dart';
export 'trade_action.dart';

import 'package:assets/utils/currency_util.dart';

import '../utils/market_util.dart';
import '../utils/stock_name.dart';

/// 股票数据模型
class StockModel {
  final String symbol;
  // 旧持仓继续使用代码作为账本键。新建分账户持仓后，修改归属不改变账本键。
  final String? positionId;
  final String? institutionId;
  String get positionKey => positionId ?? symbol;

  /// 公开行情与公司行动按证券共享。保留历史事件的标识格式，不含账户或持仓周期。
  String get securityKey => '$marketType/$symbol/$secid';

  static Iterable<List<StockModel>> actionGroups(Iterable<StockModel> stocks) {
    final groups = <String, List<StockModel>>{};
    for (final stock in stocks) {
      if (!stock.isCustom && stock.shares > 0) {
        (groups[stock.securityKey] ??= []).add(stock);
      }
    }
    return groups.values;
  }

  bool get hasValidPositionIdentity =>
      (positionId == null ||
          (positionId != symbol && matchesSymbol(positionKey, symbol))) &&
      (institutionId == null ||
          (institutionId!.isNotEmpty &&
              institutionId!.trim() == institutionId));
  static String newPositionId(String symbol) => '$symbol::${newStorageId()}';
  static bool matchesSymbol(String key, String symbol) =>
      key == symbol ||
      (key.startsWith('$symbol::') &&
          RegExp(r'^[0-9a-f]{32}$').hasMatch(key.substring(symbol.length + 2)));

  StockModel openIn(String? account, {bool separate = false}) => copyWith(
    institutionId: account ?? '',
    positionId: account != null || separate ? newPositionId(symbol) : '',
  );
  final String originalCompanyName;
  final String? englishName;
  String get companyName => isCustom
      ? originalCompanyName
      : localizedStockName(originalCompanyName, englishName);
  final double currentPrice; // 股票自身币种价格
  final double shares;
  final double totalValue; // 股票自身币种总值
  final double profitLossPercent;
  final double profitLossAmount; // 股票自身币种盈亏
  final bool isPositive;
  final bool customLogoSpecified; // 区分旧数据未迁移与明确未设置图片
  final String? customLogo; // 自定义图片：有尺寸上限的 PNG Base64，随股票资料同步/备份
  final String? logoUrl; // 图标地址
  final String marketType; // 接口原始市场名称，展示时本地化，筛选时精确匹配
  final double changePercent; // 日涨跌幅（%）
  final String? _currency; // 股票币种
  String get currency =>
      _currency ?? CurrencyUtil.currencyForMarket(marketType);
  final String secid; // 东方财富 secid（用于获取行情）
  final bool hasTradeConflict;
  final bool isCustom; // 自定义股票不参与在线行情刷新

  StockModel({
    required this.symbol,
    this.positionId,
    this.institutionId,
    required String companyName,
    this.englishName,
    required this.currentPrice,
    required this.shares,
    required this.totalValue,
    required this.profitLossPercent,
    required this.profitLossAmount,
    required this.isPositive,
    this.logoUrl,
    this.customLogo,
    this.customLogoSpecified = false,
    String marketType = MarketUtil.searchMarketUS,
    this.changePercent = 0.0,
    this._currency,
    required this.secid,
    this.isCustom = false,
    this.hasTradeConflict = false,
  }) : originalCompanyName = companyName,
       marketType = isCustom
           ? marketType
           : MarketUtil.marketFromProvider(marketType, secid: secid);

  /// 复制并修改
  StockModel copyWith({
    String? symbol,
    String? institutionId,
    String? positionId,
    String? companyName,
    String? englishName,
    double? currentPrice,
    double? shares,
    double? totalValue,
    double? profitLossPercent,
    double? profitLossAmount,
    bool? isPositive,
    String? logoUrl,
    String? customLogo,
    bool? customLogoSpecified,
    String? marketType,
    double? changePercent,
    String? currency,
    String? secid,
    bool? isCustom,
    bool? hasTradeConflict,
  }) {
    return StockModel(
      symbol: symbol ?? this.symbol,
      institutionId: institutionId == ''
          ? null
          : institutionId ?? this.institutionId,
      positionId: positionId == '' ? null : positionId ?? this.positionId,
      companyName: companyName ?? originalCompanyName,
      englishName: englishName ?? this.englishName,
      currentPrice: currentPrice ?? this.currentPrice,
      shares: shares ?? this.shares,
      totalValue: totalValue ?? this.totalValue,
      profitLossPercent: profitLossPercent ?? this.profitLossPercent,
      profitLossAmount: profitLossAmount ?? this.profitLossAmount,
      isPositive: isPositive ?? this.isPositive,
      logoUrl: logoUrl ?? this.logoUrl,
      customLogo: customLogo ?? this.customLogo,
      customLogoSpecified:
          customLogoSpecified ??
          (customLogo != null || this.customLogoSpecified),
      marketType: marketType ?? this.marketType,
      changePercent: changePercent ?? this.changePercent,
      currency: currency ?? this.currency,
      secid: secid ?? this.secid,
      isCustom: isCustom ?? this.isCustom,
      hasTradeConflict: hasTradeConflict ?? this.hasTradeConflict,
    );
  }
}

/// 操作记录模型
class OperationRecord {
  final String id;
  final DateTime date; // 创建时间
  final DateTime operationTime; // 操作时间（含时分秒，编辑时更新）
  final DateTime? executedAt; // 用户填写的成交时刻，独立于账本的记账时间
  final String type;
  final String description;
  final TradeAction? action;
  final double amount;
  final double shares;
  final double fee; // 交易手续费（可选，默认0）
  final PositionAdjustment? adjustment;
  final CorporateActionResolution? corporateAction;
  bool get isAdjustment => adjustment != null;
  bool get changesPosition => adjustment != null && !adjustment!.accountOnly;

  OperationRecord({
    String? id,
    required this.date,
    DateTime? operationTime,
    this.executedAt,
    required this.type,
    required this.description,
    this.action,
    required this.amount,
    required this.shares,
    this.fee = 0.0,
    this.adjustment,
    this.corporateAction,
  }) : id = id ?? newStorageId(),
       operationTime = operationTime ?? DateTime.now();

  /// 复制并修改
  OperationRecord copyWith({
    DateTime? date,
    DateTime? operationTime,
    String? type,
    String? description,
    TradeAction? action,
    double? amount,
    double? shares,
    double? fee,
    PositionAdjustment? adjustment,
    CorporateActionResolution? corporateAction,
  }) {
    return OperationRecord(
      id: id,
      date: date ?? this.date,
      operationTime: operationTime ?? DateTime.now(),
      executedAt: executedAt,
      type: type ?? this.type,
      description: description ?? this.description,
      action: action ?? this.action,
      amount: amount ?? this.amount,
      shares: shares ?? this.shares,
      fee: fee ?? this.fee,
      adjustment: adjustment ?? this.adjustment,
      corporateAction: corporateAction ?? this.corporateAction,
    );
  }
}

/// 持仓校正是绝对快照，独立于买卖现金流；原始成交记录保持不变。
class PositionAdjustment {
  final String? beforeInstitution, afterInstitution;
  bool get accountChanged => beforeInstitution != afterInstitution;
  bool get accountOnly =>
      accountChanged && beforeShares == shares && beforeCost == cost;
  final double beforeShares, beforeCost, shares, cost, referencePrice;
  const PositionAdjustment({
    this.beforeInstitution,
    this.afterInstitution,
    required this.beforeShares,
    required this.beforeCost,
    required this.shares,
    required this.cost,
    required this.referencePrice,
  });

  /// 以校正时行情计算账面变化，收益快照排除此差额。
  double get profitChange =>
      referencePrice * (shares - beforeShares) - (cost - beforeCost);

  bool get isValid =>
      [
        beforeShares,
        beforeCost,
        shares,
        cost,
        referencePrice,
        profitChange,
      ].every((v) => v.isFinite) &&
      beforeShares >= 0 &&
      shares > 0 &&
      referencePrice >= 0;

  Map<String, dynamic> toJson() => {
    if (accountChanged) ...{
      'beforeInstitution': beforeInstitution,
      'afterInstitution': afterInstitution,
    },
    'beforeShares': beforeShares,
    'beforeCost': beforeCost,
    'shares': shares,
    'cost': cost,
    'referencePrice': referencePrice,
  };

  factory PositionAdjustment.fromJson(Map<String, dynamic> json) {
    final value = PositionAdjustment(
      beforeInstitution: json['beforeInstitution'] as String?,
      afterInstitution: json['afterInstitution'] as String?,
      beforeShares: (json['beforeShares'] as num).toDouble(),
      beforeCost: (json['beforeCost'] as num).toDouble(),
      shares: (json['shares'] as num).toDouble(),
      cost: (json['cost'] as num).toDouble(),
      referencePrice: (json['referencePrice'] as num).toDouble(),
    );
    if (!value.isValid) {
      throw const FormatException('Invalid position adjustment');
    }
    return value;
  }
}

/// 股息记录模型
class DividendRecord {
  final String id;
  final String? announcementId; // 关联公告，避免同一期重复登记；旧记录可为空。
  final double? receivedAmount; // 券商实际税后到账额，为空时按股数与税率计算。
  final DateTime date; // 派息日期（仅日期）
  final DateTime operationTime; // 操作时间（含时分秒，编辑时更新）
  final double amount; // 每股派息金额
  final double shares; // 持仓股数
  final double taxRate; // 税率（0~1，如 0.1 表示 10%）
  final String currency;

  DividendRecord({
    String? id,
    this.announcementId,
    this.receivedAmount,
    required this.date,
    DateTime? operationTime,
    required this.amount,
    required this.shares,
    this.taxRate = 0.1,
    required this.currency,
  }) : id = id ?? newStorageId(),
       operationTime = operationTime ?? DateTime.now() {
    if (receivedAmount != null &&
        (!receivedAmount!.isFinite || receivedAmount! < 0)) {
      throw const FormatException('Invalid received dividend amount');
    }
  }

  /// 总派息金额（税前）
  double get totalAmount => amount * shares;

  /// 按股数和税率计算的税后股息
  double get calculatedAfterTaxAmount => totalAmount * (1 - taxRate);

  /// 税后股息
  double get afterTaxAmount => receivedAmount ?? calculatedAfterTaxAmount;

  /// 复制并修改
  DividendRecord copyWith({
    double? receivedAmount,
    bool clearReceivedAmount = false,
    DateTime? date,
    DateTime? operationTime,
    double? amount,
    double? shares,
    double? taxRate,
    String? currency,
  }) {
    return DividendRecord(
      id: id,
      announcementId: announcementId,
      receivedAmount: clearReceivedAmount
          ? null
          : receivedAmount ?? this.receivedAmount,
      date: date ?? this.date,
      operationTime: operationTime ?? DateTime.now(),
      amount: amount ?? this.amount,
      shares: shares ?? this.shares,
      taxRate: taxRate ?? this.taxRate,
      currency: currency ?? this.currency,
    );
  }
}

/// 收益快照（用于收益曲线）
/// Exchange-session result kept separately from the cumulative ledger value.
class SessionProfit {
  final DateTime start, end;
  final double amount, capital;
  final String schedule;
  const SessionProfit(
    this.start,
    this.end,
    this.amount,
    this.capital, {
    this.schedule = '',
  });
  bool contains(DateTime t) => !t.isBefore(start) && t.isBefore(end);
  Map<String, dynamic> toJson() => {
    'start': start.toUtc().toIso8601String(),
    'end': end.toUtc().toIso8601String(),
    'amount': amount,
    'capital': capital,
    if (schedule.isNotEmpty) 'schedule': schedule,
  };
  factory SessionProfit.fromJson(Map json) {
    final s = SessionProfit(
      DateTime.parse(json['start'] as String),
      DateTime.parse(json['end'] as String),
      (json['amount'] as num).toDouble(),
      (json['capital'] as num).toDouble(),
      schedule: json['schedule'] as String? ?? '',
    );
    if (!s.start.isUtc ||
        !s.end.isUtc ||
        !s.end.isAfter(s.start) ||
        !s.amount.isFinite ||
        !s.capital.isFinite ||
        s.capital < 0) {
      throw const FormatException('Invalid market session');
    }
    return s;
  }
}

class ProfitSnapshot {
  final SessionProfit? session;
  final bool awaitingClose;
  final DateTime time;
  final double totalProfit;

  // totalProfit remains the adjustment-neutral intraday series, including
  // for older clients. Legacy samples have no holding breakdown.
  final double? holdingProfit;
  final double? holdingDividends;
  final bool finalClose;
  final Map<String, double>? closingRates;

  /// Older points used a single portfolio cutoff for both holdings and sales.
  final bool marketCloseCutoff;

  /// Optional, unrounded open P&L per holding cycle in the point's currency.
  /// Only anonymous cycle keys are stored, never account names.
  final Map<String, double>? cycleProfits;
  final bool regularSessionSample;
  final bool localDaySample;
  final bool chartHidden;

  bool get verifiedIntraday => regularSessionSample || localDaySample;
  bool get closeBackfilled => closingRates != null;

  ProfitSnapshot({
    required this.time,
    required this.totalProfit,
    this.holdingProfit,
    this.holdingDividends,
    this.finalClose = false,
    this.closingRates,
    this.marketCloseCutoff = false,
    this.cycleProfits,
    this.regularSessionSample = false,
    this.localDaySample = false,
    this.chartHidden = false,
    this.session,
    this.awaitingClose = false,
  });

  double holdingAmount(bool includeDividends) {
    final amount = holdingProfit;
    if (amount == null) return totalProfit;
    return includeDividends
        ? amount + (holdingDividends ?? double.nan)
        : amount;
  }

  Map<String, dynamic> toJson() => {
    'time': time.toIso8601String(),
    'totalProfit': totalProfit,
    if (holdingProfit != null) 'holdingProfit': holdingProfit,
    if (holdingDividends != null) 'holdingDividends': holdingDividends,
    if (finalClose) 'finalClose': true,
    if (marketCloseCutoff) 'marketCloseCutoff': true,
    if (closingRates != null) 'closingRates': closingRates,
    if (cycleProfits != null) 'cycleProfits': cycleProfits,
    if (regularSessionSample) 'regularSessionSample': true,
    if (localDaySample) 'localDaySample': true,
    if (chartHidden) 'chartHidden': true,
    if (awaitingClose) 'awaitingClose': true,
    if (session != null) 'session': session!.toJson(),
  };

  factory ProfitSnapshot.fromJson(Map<String, dynamic> json) => ProfitSnapshot(
    time: DateTime.parse(json['time'] as String),
    totalProfit: (json['totalProfit'] as num).toDouble(),
    holdingProfit: (json['holdingProfit'] as num?)?.toDouble(),
    holdingDividends: (json['holdingDividends'] as num?)?.toDouble(),
    finalClose: json['finalClose'] == true,
    regularSessionSample: json['regularSessionSample'] == true,
    localDaySample: json['localDaySample'] == true,
    chartHidden: json['chartHidden'] == true,
    awaitingClose: json['awaitingClose'] == true,
    session: json['session'] == null
        ? null
        : SessionProfit.fromJson(json['session'] as Map),
    cycleProfits: json['cycleProfits'] == null
        ? null
        : Map.unmodifiable({
            for (final e in (json['cycleProfits'] as Map).entries)
              e.key as String: (e.value as num).toDouble(),
          }),
    marketCloseCutoff: json['marketCloseCutoff'] == true,
    closingRates: json['closingRates'] == null
        ? null
        : Map.unmodifiable({
            for (final e in (json['closingRates'] as Map).entries)
              e.key as String: (e.value as num).toDouble(),
          }),
  );
}
