import 'package:assets/services/serde/replicated_document.dart';
import 'dart:io';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/asset_activity.dart';
import 'package:assets/services/serde/reliable_stock_store.dart';
import 'package:assets/services/serde/reliable_asset_store.dart';
import 'package:assets/services/serde/converters.dart';
import 'package:assets/services/backup_service.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/config/app_config.dart';
import 'package:assets/utils/stock_calculator.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/core_fixtures.dart';
import '../support/pro_fixtures.dart';

// Regression coverage for business-level merge and import guarantees.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'regression: two offline devices renew once with one activity',
    () async {
      final root = await Directory.systemTemp.createTemp('renew-dedup-audit-');
      addTearDown(() => root.delete(recursive: true));
      for (final name in ['a', 'b', 'cloud']) {
        await Directory('${root.path}/$name').create();
      }
      final a = ReliableAssetStore(
        '${root.path}/a',
        legacyCategoryNames: () async => {},
        cloudDirectory: '${root.path}/cloud',
      );
      final b = ReliableAssetStore(
        '${root.path}/b',
        legacyCategoryNames: () async => {},
        cloudDirectory: '${root.path}/cloud',
      );
      final deposit = TimeDeposit(
        id: 'deposit',
        name: 'Savings',
        currency: 'USD',
        principal: 1000,
        annualRate: 6,
        durationMonths: 3,
        startDate: DateTime(2100, 1, 15),
        autoRenew: true,
        createdAt: DateTime(2020),
        updatedAt: DateTime(2021),
      );
      await a.save(AssetSnapshot([deposit], [], {}));
      final beforeA = await a.read(), beforeB = await b.read();
      a.cloudDirectory = b.cloudDirectory = null;
      final timeA = DateTime(2100, 4, 16, 8), timeB = DateTime(2100, 4, 16, 9);
      final afterA = (beforeA.assets.single as TimeDeposit).renewedThrough(
        timeA,
      );
      final afterB = (beforeB.assets.single as TimeDeposit).renewedThrough(
        timeB,
      );
      final activityA = AssetActivity.changes(beforeA.assets, [
        afterA,
      ], time: timeA);
      final activityB = AssetActivity.changes(beforeB.assets, [
        afterB,
      ], time: timeB);
      await a.save(AssetSnapshot([afterA], activityA, {}), base: beforeA);
      await b.save(AssetSnapshot([afterB], activityB, {}), base: beforeB);
      a.cloudDirectory = b.cloudDirectory = '${root.path}/cloud';
      await a.read();
      await b.read();
      final merged = await a.read();
      expect(merged.assets, hasLength(1));
      expect((merged.assets.single as TimeDeposit).principal, 1015);
      expect(merged.activity.where((r) => r.action == 'renew'), hasLength(1));
      expect(await a.conflicts(unresolvedOnly: true), isEmpty);
    },
  );

  test(
    'regression: concurrent sales pause, preserve originals and require valid choices',
    () async {
      final root = await Directory.systemTemp.createTemp('oversell-audit-');
      addTearDown(() => root.delete(recursive: true));
      for (final name in ['a', 'b', 'cloud']) {
        await Directory('${root.path}/$name').create();
      }
      final a = ReliableStockStore(
        '${root.path}/a',
        cloudDirectory: '${root.path}/cloud',
      );
      final b = ReliableStockStore(
        '${root.path}/b',
        cloudDirectory: '${root.path}/cloud',
      );
      await a.save(
        [stock()],
        {
          'TEST': [trade(shares: 10)],
        },
        {},
      );
      final beforeA = await a.read(), beforeB = await b.read();
      a.cloudDirectory = b.cloudDirectory = null;
      final aRows = [
        ...beforeA.operations['TEST']!,
        trade(type: StockConfig.opSellType, shares: 8, price: 12),
      ];
      final bRows = [
        ...beforeB.operations['TEST']!,
        trade(type: StockConfig.opSellType, shares: 8, price: 12),
      ];
      expect(StockCalculator.calculateRecordStats(aRows).currentShares, 2);
      expect(StockCalculator.calculateRecordStats(bRows).currentShares, 2);
      await a.save(
        [StockCalculator.recalculateFromRecords(beforeA.stocks.single, aRows)],
        {'TEST': aRows},
        null,
        base: beforeA,
      );
      await b.save(
        [StockCalculator.recalculateFromRecords(beforeB.stocks.single, bRows)],
        {'TEST': bRows},
        null,
        base: beforeB,
      );
      a.cloudDirectory = b.cloudDirectory = '${root.path}/cloud';
      await a.read();
      await b.read();
      final merged = await a.read();
      final sold = merged.operations['TEST']!
          .where((r) => r.type == StockConfig.opSellType)
          .fold(0.0, (sum, r) => sum + r.shares);
      expect(sold, 0);
      expect(merged.stocks.single.shares, 10);
      expect(merged.stocks.single.hasTradeConflict, isTrue);
      final conflicts = await a.conflicts(unresolvedOnly: true);
      final trades = conflicts.entries
          .where((e) => e.key.startsWith('operation/'))
          .toList();
      expect(trades, hasLength(2));
      final keep = trades.first.value.firstWhere((v) => v['deleted'] != true);
      await a.resolve(trades.first.key, storageFingerprint(keep));
      final other = trades.last.value.firstWhere((v) => v['deleted'] != true);
      await expectLater(
        a.resolve(trades.last.key, storageFingerprint(other)),
        throwsA(isA<StockTradeConflictException>()),
      );
      final reject = trades.last.value.firstWhere((v) => v['deleted'] == true);
      await a.resolve(trades.last.key, storageFingerprint(reject));
      await b.read();
      final confirmed = await a.read();
      expect(confirmed.stocks.single.shares, 2);
      expect(confirmed.stocks.single.hasTradeConflict, isFalse);
      expect(await a.conflicts(unresolvedOnly: true), isEmpty);
      expect(await b.conflicts(unresolvedOnly: true), isEmpty);
      // Repeated exchanges do not recreate resolved semantic conflicts.
      await b.read();
      await a.read();
      expect(await a.conflicts(unresolvedOnly: true), isEmpty);
    },
  );

  test('regression: malformed assets fail before any stock changes', () async {
    final dir = await initializeTestStorage();
    addTearDown(() => dir.delete(recursive: true));
    await setTestPro();
    await SettingsService.reload();
    await SettingsService.setSyncSettings(false);
    await IcloudStorage.saveStocks([stock(symbol: 'BEFORE')], {}, {});
    final result = await BackupService.importAll({
      'version': 2,
      'stocks': stocksToJson([stock(symbol: 'AFTER')]),
      'assets': 'invalid',
    });
    expect(result, isFalse);
    expect((await IcloudStorage.loadStocks()).$1.single.symbol, 'BEFORE');
    expect(await File('${dir.path}/backup.bak').exists(), isFalse);
  });
}
