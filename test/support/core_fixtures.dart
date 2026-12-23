import 'package:assets/widgets/common/data_load_status.dart';
import 'package:material_ui/material_ui.dart';
import 'package:assets/services/icloud_storage.dart';

import 'dart:convert';
import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/exchange_rate_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 隔离所有持久化数据，并在离线状态下固定美元、人民币和港币的汇率。
Future<Directory> initializeTestStorage() async {
  final dir = Directory.systemTemp.createTempSync('iassets-core-tests-');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (_) async => dir.path,
  );
  messenger.setMockMethodCallHandler(
    const MethodChannel('org.bitlap.assets/icloud'),
    (_) async => null,
  );
  File('${dir.path}/exchange_rates.json').writeAsStringSync(
    jsonEncode({'USD': 1, 'CNY': 7, 'CNH': 7, 'HKD': 8, 'EUR': .5}),
  );
  final rates = ExchangeRateService();
  // 同步换算前，先等待平台路径查询完成。
  await Future<void>.delayed(Duration.zero);
  expect(rates.effectiveRates['CNY'], 7);
  return dir;
}

StockModel stock({
  String symbol = 'TEST',
  String currency = 'USD',
  double price = 12,
  double shares = 10,
  double? value,
  double profit = 20,
  bool custom = false,
}) => StockModel(
  symbol: symbol,
  companyName: '$symbol company',
  currentPrice: price,
  shares: shares,
  totalValue: value ?? price * shares,
  profitLossPercent: 20,
  profitLossAmount: profit,
  isPositive: profit >= 0,
  currency: currency,
  secid: '105.$symbol',
  isCustom: custom,
);

OperationRecord trade({
  String type = StockConfig.opBuyType,
  double price = 10,
  double shares = 10,
  double fee = 0,
}) => OperationRecord(
  date: DateTime.utc(2026, 1, 2),
  operationTime: DateTime.utc(2026, 1, 2, 14, 30),
  type: type,
  description: 'test trade',
  amount: price,
  shares: shares,
  fee: fee,
);

DividendRecord dividend({
  DateTime? date,
  double amount = 1,
  double shares = 10,
  double tax = .1,
  String currency = 'USD',
}) => DividendRecord(
  date: date ?? DateTime(2026, 1, 2),
  operationTime: DateTime.utc(2026, 1, 3, 12),
  amount: amount,
  shares: shares,
  taxRate: tax,
  currency: currency,
);

/// 文件 I/O 与锁等待必须在当前测试区域排空，不能遗留给下一用例的 FakeAsync。
Future<void> drainTestStorage(
  WidgetTester tester, {
  bool waitForSpinner = false,
}) async {
  var idle = 0;
  for (var attempt = 0; attempt < 1000 && idle < 5; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 10));
    final pending =
        IcloudStorage.hasPendingStorageWork ||
        (waitForSpinner &&
            (find.byType(CircularProgressIndicator).evaluate().isNotEmpty ||
                find.byType(DataLoadStatus).evaluate().isNotEmpty));
    idle = pending ? 0 : idle + 1;
  }
  expect(IcloudStorage.hasPendingStorageWork, isFalse);
  if (waitForSpinner) {
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(DataLoadStatus), findsNothing);
  }
}

/// 同时推进真实 I/O 和测试时钟，按实际就绪条件等待，避免固定短延时在 CI 上误判。
Future<void> waitForTestCondition(
  WidgetTester tester,
  bool Function() ready, {
  required String description,
  Duration timeout = const Duration(seconds: 10),
  Duration ioStep = const Duration(milliseconds: 10),
  Duration pumpStep = const Duration(milliseconds: 10),
}) async {
  final elapsed = Stopwatch()..start();
  while (!ready()) {
    if (elapsed.elapsed >= timeout) {
      throw TestFailure('等待超时：$description（$timeout）');
    }
    await tester.runAsync(() => Future<void>.delayed(ioStep));
    await tester.pump(pumpStep);
  }
}
