import 'package:assets/services/stock_quote_service.dart';
import 'dart:convert';
import 'package:assets/services/backup_service.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/utils/stock_calculator.dart';
import 'package:assets/task/profit_task.dart';
import 'package:assets/services/corporate_action_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'corporate_action_test.dart' as fixture;
import 'support/core_fixtures.dart';
import 'support/pro_fixtures.dart';

class _NoQuote implements StockQuoteService {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError(
    'Quote request must be skipped while an action is pending',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'full backup restores split and handled events into an empty portfolio atomically',
    () async {
      final dir = await initializeTestStorage();
      addTearDown(() => dir.delete(recursive: true));
      await setTestPro();
      await SettingsService.setSyncSettings(false);
      await IcloudStorage.saveStocks(
        [stock()],
        {
          'TEST': [trade()],
        },
        {
          'TEST': [dividend()],
        },
      );
      final base = await IcloudStorage.loadStockSnapshot();
      await IcloudStorage.saveOperationRecords({
        'TEST': [fixture.apply(fixture.event()), ...base.operations['TEST']!],
      }, base: base);
      final withSplit = await IcloudStorage.loadStockSnapshot();
      await IcloudStorage.saveOperationRecords({
        'TEST': [
          fixture.apply(fixture.event(day: '2026-07-01'), applied: false),
          ...withSplit.operations['TEST']!,
        ],
      }, base: withSplit);
      final backup = await BackupService.exportAll();
      await IcloudStorage.saveStocks([], {}, {});
      expect(await BackupService.importAll(backup, throwOnError: true), isTrue);
      final restored = await IcloudStorage.loadStockSnapshot();
      expect(restored.stocks.single.shares, 20);
      expect(
        StockCalculator.calculateRecordStats(
          restored.operations['TEST']!,
        ).netCost,
        100,
      );
      expect(restored.dividends['TEST']!.single.shares, 10);
      expect(
        restored.operations['TEST']!.where((r) => r.corporateAction != null),
        hasLength(2),
      );
      final beforeProfits = await IcloudStorage.exportProfitHistory();
      final pending = CorporateActionService(
        client: MockClient(
          (request) async => http.Response(
            jsonEncode(
              request.url.host == 'api.nasdaq.com'
                  ? {
                      'data': {
                        'rows': [
                          {
                            'symbol': 'TEST',
                            'ratio': '2:1',
                            'executionDate': '08/01/2026',
                          },
                        ],
                      },
                    }
                  : {
                      'chart': {
                        'result': [
                          {
                            'meta': {
                              'symbol': 'TEST',
                              'exchangeTimezoneName': 'America/New_York',
                            },
                          },
                        ],
                        'error': null,
                      },
                    },
            ),
            200,
          ),
        ),
      );
      addTearDown(pending.dispose);
      await updateBackgroundProfit(
        quoteService: _NoQuote(),
        corporateActionService: pending,
      );
      expect(await IcloudStorage.exportProfitHistory(), beforeProfits);
      final unavailable = CorporateActionService(
        client: MockClient((_) async => http.Response('unavailable', 503)),
      );
      addTearDown(unavailable.dispose);
      await updateBackgroundProfit(
        quoteService: _NoQuote(),
        corporateActionService: unavailable,
      );
      expect(await IcloudStorage.exportProfitHistory(), beforeProfits);
      final invalid = jsonDecode(jsonEncode(backup)) as Map<String, dynamic>;
      invalid['operationRecords'][0]['records'][0]['corporateAction']['event']['security'] =
          'broken';
      expect(
        BackupService.importAll(invalid, throwOnError: true),
        throwsFormatException,
      );
      expect(
        (await IcloudStorage.loadStockSnapshot()).stocks.single.shares,
        20,
      );
    },
  );
}
