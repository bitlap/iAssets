import '../services/corporate_action_service.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:workmanager/workmanager.dart';

import '../config/app_config.dart';
import '../services/settings_service.dart';
import '../services/stock_data_manager.dart';
import '../services/icloud_storage.dart';
import '../services/stock_quote_service.dart';
import '../services/exchange_rate_service.dart';
import '../utils/stock_calculator.dart';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      await updateBackgroundProfit();
    } catch (e) {
      debugPrint(
        '[${DateTime.now().toString().substring(11, 19)}][WorkManager] ===> 后台任务失败: $e',
      );
    }
    return Future.value(true);
  });
}

/// 前后台共用行情币种换算和持仓校正口径；校正差额不得成为后台收益。
Future<void> updateBackgroundProfit({
  StockQuoteService? quoteService,
  CorporateActionService? corporateActionService,
}) async {
  final startedAt = DateTime.now();
  final data = await IcloudStorage.loadStockSnapshot();
  final records = data.operations;
  final dividendRecords = data.dividends;
  var stocks = data.stocks
      .map((s) => StockDataManager.recalculateStock(s, records[s.positionKey]))
      .toList();
  if (!stocks.any((s) => s.shares > 0)) return;
  final actions = corporateActionService ?? CorporateActionService();
  try {
    if (!await actions.canRecordPerformance(stocks, records)) {
      debugPrint('[WorkManager] 公司行动待核对或资料不可验证，保留已有收益记录');
      return;
    }
  } finally {
    if (corporateActionService == null) actions.dispose();
  }
  await ExchangeRateService().fetchRates();
  if (stocks.isNotEmpty) {
    final quotes = await StockDataManager.fetchQuotes(
      quoteService ?? StockQuoteService(),
      stocks,
    );
    if (!StockDataManager.canSample(stocks, quotes)) return;
    stocks = StockDataManager.applyQuotes(stocks, quotes, records);
  }
  final currency = await _readCurrency();
  final summary = StockCalculator.calculateAssetSummary(
    stocks,
    records,
    dividendRecords,
    currency,
  );
  await IcloudStorage.recordProfitIfNeeded(
    summary.totalProfit -
        StockCalculator.performanceAdjustment(stocks, records, currency),
    currency,
    backgroundSource: data,
    startedAt: startedAt,
  );
  debugPrint(
    '[${DateTime.now().toString().substring(11, 19)}][WorkManager] ===> 后台任务执行成功 totalProfit: ${summary.totalProfit} ($currency)',
  );
}

Future<String> _readCurrency() async {
  try {
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/settings.json');
    if (await file.exists()) {
      final json = jsonDecode(await file.readAsString());
      return json[SettingsService.keyDefaultCurrency] as String? ??
          AppConfig.defaultCurrency;
    }
  } catch (_) {}
  return AppConfig.defaultCurrency;
}
