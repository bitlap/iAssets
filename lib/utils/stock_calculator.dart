import '../config/app_config.dart';
import '../models/stock_model.dart';
import '../models/calculator_models.dart';
import '../services/exchange_rate_service.dart';
import 'currency_util.dart';

/// 持仓计算工具类 - 所有与操作记录相关的计算逻辑
class StockCalculator {
  /// 从操作记录计算完整统计信息
  static RecordStats calculateRecordStats(List<OperationRecord> records) {
    if (records.isEmpty) return const RecordStats();

    double currentShares = 0;
    double totalBuyAmount = 0.0;
    double totalSellAmount = 0.0;
    double maxBuyPrice = 0.0;
    double minBuyPrice = double.infinity;
    int buyCount = 0;
    int sellCount = 0;

    double netCost = 0, profitAdjustment = 0;
    // 新记录通常倒序保存；校正按创建时刻、公司行动按市场生效日回放，编辑时间不改变顺序。
    var ordered = records;
    if (records.any((r) => r.changesPosition || r.corporateAction != null)) {
      final indexed = records.indexed.toList()
        ..sort((a, b) {
          final date = a.$2.date.compareTo(b.$2.date);
          if (date != 0) return date;
          if ((a.$2.corporateAction != null) !=
              (b.$2.corporateAction != null)) {
            return a.$2.corporateAction != null ? -1 : 1;
          }
          return b.$1.compareTo(a.$1);
        });
      ordered = indexed.map((e) => e.$2).toList();
    }
    final appliedEvents = <String>{};
    for (final record in ordered) {
      if (record.corporateAction case final resolution?) {
        if (!appliedEvents.add(resolution.event.id)) continue;
        if (resolution.applied) currentShares *= resolution.event.factor;
        if (!currentShares.isFinite) {
          throw const FormatException('Invalid split shares');
        }
        continue;
      }
      if (record.adjustment case final correction?) {
        if (!correction.isValid) {
          throw const FormatException('Invalid position adjustment');
        }
        // 只修改归属的记录不能覆盖并发交易或之后补录的拆股。
        if (correction.accountOnly) continue;
        netCost = correction.cost;
        currentShares = correction.shares;
        profitAdjustment += correction.profitChange;
        continue;
      }
      if (record.type == StockConfig.opBuyType) {
        currentShares += record.shares;
        totalBuyAmount += record.amount * record.shares + record.fee;
        netCost += record.amount * record.shares + record.fee;
        buyCount++;
        if (record.amount > maxBuyPrice) maxBuyPrice = record.amount;
        if (record.amount < minBuyPrice) minBuyPrice = record.amount;
      } else if (record.type == StockConfig.opSellType) {
        currentShares -= record.shares;
        totalSellAmount += record.amount * record.shares - record.fee;
        netCost -= record.amount * record.shares - record.fee;
        sellCount++;
      }
    }

    final hasShareDeficit = currentShares < -1e-8;
    // 展示兼容浮点误差；持久化和合并必须检查 hasShareDeficit。
    if (currentShares < 0) currentShares = 0;
    if (minBuyPrice == double.infinity) minBuyPrice = 0.0;

    // 每股净投入 = 有效净投入 ÷ 当前持股数；校正替换净投入，之后继续累计真实买卖。
    final avgBuyPrice = currentShares > 0 ? netCost / currentShares : 0.0;

    return RecordStats(
      netCost: netCost,
      profitAdjustment: profitAdjustment,
      currentShares: currentShares,
      hasShareDeficit: hasShareDeficit,
      totalBuyAmount: totalBuyAmount,
      totalSellAmount: totalSellAmount,
      buyCount: buyCount,
      sellCount: sellCount,
      maxBuyPrice: maxBuyPrice,
      minBuyPrice: minBuyPrice,
      avgBuyPrice: avgBuyPrice,
    );
  }

  /// 从操作记录计算每股净投入；扣除卖出净额，不是买入成交均价。
  static double calculateAvgBuyPrice(List<OperationRecord> records) {
    return calculateRecordStats(records).avgBuyPrice;
  }

  /// 计算资产汇总（所有金额转换为目标币种）
  static AssetSummary calculateAssetSummary(
    List<StockModel> stocks,
    Map<String, List<OperationRecord>> operationRecords, [
    Map<String, List<DividendRecord>>? dividendRecords,
    String targetCurrency = AppConfig.defaultCurrency,
  ]) {
    double totalMarketValue = 0.0;
    double openPositionPL = 0.0;
    double closedPositionPL = 0.0;
    double totalBuyAmount = 0.0;
    double totalSellAmount = 0.0;
    double totalCost = 0.0;
    final now = DateTime.now();
    var totalAfterTaxDividends = 0.0;
    final holdingItems = <HoldingDividendItem>[];
    var dividendUsesRates = false;

    for (final stock in stocks) {
      // 全部卖出时原周期的派息随持仓归档。这里仅读取当前记录，不合并同代码的归档。
      var received = 0.0;
      final payments = <String, DividendAmounts>{};
      for (final record
          in dividendRecords?[stock.positionKey] ?? const <DividendRecord>[]) {
        if (record.date.isAfter(now)) continue;
        final amount = record.afterTaxAmount;
        final converted = CurrencyUtil.convertCurrency(
          amount,
          record.currency,
          targetCurrency,
        );
        received += converted;
        if (stock.shares <= 0) continue;
        final previous = payments[record.currency];
        payments[record.currency] = (
          original: (previous?.original ?? 0) + amount,
          converted: (previous?.converted ?? 0) + converted,
        );
        if (amount != 0) {
          dividendUsesRates |= ExchangeRateService.requiresExchangeRate(
            record.currency,
            targetCurrency,
          );
        }
      }
      totalAfterTaxDividends += received;
      final mv = CurrencyUtil.convertCurrency(
        stock.totalValue,
        stock.currency,
        targetCurrency,
      );
      if (stock.shares > 0) {
        if (payments.isNotEmpty) {
          holdingItems.add(
            HoldingDividendItem(
              stock: stock,
              byCurrency: Map.unmodifiable(payments),
            ),
          );
        }
        totalMarketValue += mv;
        final pl = CurrencyUtil.convertCurrency(
          stock.profitLossAmount,
          stock.currency,
          targetCurrency,
        );
        openPositionPL += pl;
      } else {
        final pl = CurrencyUtil.convertCurrency(
          stock.profitLossAmount,
          stock.currency,
          targetCurrency,
        );
        closedPositionPL += pl;
      }

      final records = operationRecords[stock.positionKey] ?? [];
      final stats = calculateRecordStats(records);
      totalSellAmount += CurrencyUtil.convertCurrency(
        stats.totalSellAmount,
        stock.currency,
        targetCurrency,
      );
      if (stock.shares > 0) {
        totalBuyAmount += CurrencyUtil.convertCurrency(
          stats.netCost + stats.totalSellAmount,
          stock.currency,
          targetCurrency,
        );
        totalCost += CurrencyUtil.convertCurrency(
          stats.netCost,
          stock.currency,
          targetCurrency,
        );
      }
    }

    // 持仓盈亏仅统计仍有持股的股票，包含这些股票部分卖出的盈亏。
    final totalProfit = openPositionPL;

    // 股票当前资产只包含仍持有的股票。累计卖出是历史流水，所得现金由资产页单独记录。
    final totalAssets = totalMarketValue;

    // 持仓盈亏率以仍有持仓股票的有效投入基数为分母；校正修正成本，不增加真实买入流水。
    final double totalProfitPercent;
    if (totalBuyAmount > 0) {
      totalProfitPercent = totalProfit / totalBuyAmount * 100;
    } else {
      totalProfitPercent = 0.0;
    }

    return AssetSummary(
      totalAssets: totalAssets,
      totalMarketValue: totalMarketValue,
      totalCost: totalCost,
      totalProfit: totalProfit,
      totalRealizedPL: closedPositionPL,
      totalProfitPercent: totalProfitPercent,
      totalSellAmount: totalSellAmount,
      totalAfterTaxDividends: totalAfterTaxDividends,
      holdingDividends: HoldingDividends(
        items: List.unmodifiable(holdingItems),
        usesExchangeRates: dividendUsesRates,
      ),
    );
  }

  static double performanceAdjustment(
    List<StockModel> stocks,
    Map<String, List<OperationRecord>> records,
    String currency,
  ) => stocks
      .where((stock) => stock.shares > 0)
      .fold(
        0.0,
        (sum, stock) =>
            sum +
            CurrencyUtil.convertCurrency(
              calculateRecordStats(
                records[stock.positionKey] ?? [],
              ).profitAdjustment,
              stock.currency,
              currency,
            ),
      );

  /// 排序股票列表
  /// [sortColumn] 'name' = 按代码, 'holdings' = 按持仓价值, 'profit' = 按盈亏
  static List<StockModel> sortStocks(
    List<StockModel> source,
    String sortColumn,
    bool ascending,
    String targetCurrency,
  ) {
    final sorted = List<StockModel>.from(source);
    sorted.sort((a, b) {
      int cmp;
      switch (sortColumn) {
        case 'name':
          cmp = a.symbol.compareTo(b.symbol);
          break;
        case 'holdings':
          final valueA = CurrencyUtil.convertCurrency(
            a.currentPrice * a.shares,
            a.currency,
            targetCurrency,
          );
          final valueB = CurrencyUtil.convertCurrency(
            b.currentPrice * b.shares,
            b.currency,
            targetCurrency,
          );
          cmp = valueA.compareTo(valueB);
          if (cmp == 0) cmp = a.shares.compareTo(b.shares);
          break;
        case 'profit':
          final plA = CurrencyUtil.convertCurrency(
            a.profitLossAmount,
            a.currency,
            targetCurrency,
          );
          final plB = CurrencyUtil.convertCurrency(
            b.profitLossAmount,
            b.currency,
            targetCurrency,
          );
          cmp = plA.compareTo(plB);
          if (cmp == 0) {
            final valA = CurrencyUtil.convertCurrency(
              a.totalValue,
              a.currency,
              targetCurrency,
            );
            final valB = CurrencyUtil.convertCurrency(
              b.totalValue,
              b.currency,
              targetCurrency,
            );
            cmp = valA.compareTo(valB);
          }
          break;
        default:
          cmp = 0;
      }
      return ascending ? cmp : -cmp;
    });
    return sorted;
  }

  /// 根据操作记录重算股票的持仓数据
  /// 返回更新后的 StockModel，如果无记录则返回原股票
  static StockModel recalculateFromRecords(
    StockModel stock,
    List<OperationRecord> records,
  ) {
    if (records.isEmpty) return stock;

    final stats = calculateRecordStats(records);

    // 当前总持仓金额 = 当前价格 × 当前数量
    final totalValue = stock.currentPrice * stats.currentShares;

    // 如果当前没有持股，已实现盈亏 = 总卖出 - 总买入
    if (stats.currentShares == 0) {
      final realizedPL = -stats.netCost;
      return stock.copyWith(
        shares: 0,
        totalValue: 0,
        profitLossAmount: realizedPL,
        profitLossPercent: 0,
        isPositive: realizedPL >= 0,
      );
    }

    // 每股净投入包含历史卖出净额，与买入成交均价不同。
    final avgCost = stats.avgBuyPrice;

    // 盈亏 = 当前总价值 −（每股净投入 × 当前持股数）。
    final profitLossAmount = totalValue - avgCost * stats.currentShares;

    // 单只股票盈亏率以正的每股净投入为分母；非正时显示 0。
    final profitLossPercent = avgCost > 0
        ? ((stock.currentPrice - avgCost) / avgCost * 100.0)
        : 0.0;
    // 盈亏方向：每股净投入 <= 当前价时视为盈利。
    final isPositive = avgCost <= stock.currentPrice;

    return stock.copyWith(
      shares: stats.currentShares,
      totalValue: totalValue,
      profitLossAmount: profitLossAmount,
      profitLossPercent: profitLossPercent,
      isPositive: isPositive,
    );
  }

  /// 计算单只股票的全局股息聚合项
  static GlobalDividendStockItem calculateDividendItem(
    StockModel stock,
    List<OperationRecord> operationRecords,
    List<DividendRecord> dividendRecords, {
    int? year,
  }) {
    final stats = calculateRecordStats(operationRecords);
    final shares = stock.shares;
    final avgCost = stats.avgBuyPrice;
    final currentCost = avgCost * shares;
    final currentMarketValue = stock.currentPrice * shares;
    final now = DateTime.now();
    final trailingCutoff = DateTime(now.year - 1, now.month, now.day);
    double totalAfterTax = 0;
    double trailingAfterTax = 0;
    DateTime? latestDate;
    final receipts = <DividendRecord>[];
    for (final r in dividendRecords) {
      if (r.date.isAfter(now)) continue;
      final amount = CurrencyUtil.convertCurrency(
        r.afterTaxAmount,
        r.currency,
        stock.currency,
      );
      if (!r.date.isBefore(trailingCutoff)) {
        trailingAfterTax += amount;
      }
      // 年份筛选仅限制到账记录，股息率始终使用截至今天的近 12 个月股息。
      if (year != null && r.date.year != year) continue;
      receipts.add(r);
      totalAfterTax += amount;
      if (latestDate == null || r.date.isAfter(latestDate)) latestDate = r.date;
    }
    return GlobalDividendStockItem(
      stock: stock,
      currentCost: currentCost,
      currentMarketValue: currentMarketValue,
      totalAfterTaxDividends: totalAfterTax,
      trailingAfterTaxDividends: trailingAfterTax,
      costDividendYield: currentCost > 0
          ? trailingAfterTax / currentCost * 100
          : 0,
      marketDividendYield: currentMarketValue > 0
          ? trailingAfterTax / currentMarketValue * 100
          : 0,
      latestDividendDate: latestDate,
      records: receipts,
    );
  }

  /// 计算全局股息汇总
  static GlobalDividendOverview calculateGlobalDividendOverview(
    List<StockModel> stocks,
    Map<String, List<OperationRecord>> operationRecords,
    Map<String, List<DividendRecord>> dividendRecords,
    String targetCurrency, {
    Iterable<(StockModel, List<DividendRecord>)> archived = const [],
    int? year,
  }) {
    final items = <GlobalDividendStockItem>[];
    double totalAfterTax = 0;
    double trailingAfterTax = 0;
    double totalCost = 0;
    double totalMarketValue = 0;
    for (final stock in stocks) {
      final divs = dividendRecords[stock.positionKey] ?? [];
      if (divs.isEmpty) continue;
      final item = calculateDividendItem(
        stock,
        operationRecords[stock.positionKey] ?? [],
        divs,
        year: year,
      );
      if (item.records.isEmpty) continue;
      items.add(item);
      totalAfterTax += CurrencyUtil.convertCurrency(
        item.totalAfterTaxDividends,
        item.currency,
        targetCurrency,
      );
      trailingAfterTax += CurrencyUtil.convertCurrency(
        item.trailingAfterTaxDividends,
        item.currency,
        targetCurrency,
      );
      totalCost += CurrencyUtil.convertCurrency(
        item.currentCost,
        item.currency,
        targetCurrency,
      );
      totalMarketValue += CurrencyUtil.convertCurrency(
        item.currentMarketValue,
        item.currency,
        targetCurrency,
      );
    }
    // 历史到账计入总额与近十二个月，不能用新持仓的成本作历史股息率分母。
    final holdingTrailing = trailingAfterTax;
    for (final (stock, rows) in archived) {
      final item = calculateDividendItem(stock, const [], rows, year: year);
      if (item.records.isEmpty) continue;
      items.add(item);
      totalAfterTax += CurrencyUtil.convertCurrency(
        item.totalAfterTaxDividends,
        item.currency,
        targetCurrency,
      );
      trailingAfterTax += CurrencyUtil.convertCurrency(
        item.trailingAfterTaxDividends,
        item.currency,
        targetCurrency,
      );
    }
    return GlobalDividendOverview(
      items: items,
      totalAfterTaxDividends: totalAfterTax,
      trailingAfterTaxDividends: trailingAfterTax,
      totalCurrentCost: totalCost,
      totalCurrentMarketValue: totalMarketValue,
      costDividendYield: totalCost > 0 ? holdingTrailing / totalCost * 100 : 0,
      marketDividendYield: totalMarketValue > 0
          ? holdingTrailing / totalMarketValue * 100
          : 0,
    );
  }
}
