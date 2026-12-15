import 'package:assets/services/serde/atomic_document.dart';
import 'dart:convert';
import 'dart:io';
import 'package:assets/models/asset_account.dart';
import 'package:assets/services/serde/reliable_stock_store.dart';
import 'package:assets/services/serde/reliable_asset_store.dart';
import 'package:assets/services/serde/reliable_settings_store.dart';
import 'package:assets/services/serde/replicated_document.dart';
import 'package:assets/services/serde/converters.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/core_fixtures.dart';

void main() {
  late Directory root, cloud, aDir, bDir;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('replica-integration-');
    cloud = await Directory('${root.path}/cloud').create();
    aDir = await Directory('${root.path}/a').create();
    bDir = await Directory('${root.path}/b').create();
  });
  tearDown(() => root.delete(recursive: true));

  test('切换语言补名只写缺失名称，保留最新价格和记录，不恢复已删除持仓', () async {
    final store = ReliableStockStore(aDir.path, cloudDirectory: cloud.path);
    final original = stock(symbol: 'AAPL');
    await store.save([original, stock(symbol: 'GONE')], {}, {});
    final names = {
      '105.AAPL': 'Apple Inc.',
      '105.GONE': 'Removed',
      '105.KNOWN': 'Replacement',
      '105.LOCAL': 'Custom',
    };
    final latest = await store.save(
      [
        original.copyWith(currentPrice: 23),
        stock(symbol: 'KNOWN').copyWith(englishName: 'Saved'),
        stock(symbol: 'LOCAL', custom: true),
      ],
      {
        'AAPL': [trade(shares: 5)],
      },
      {
        'AAPL': [dividend()],
      },
    );
    final expected = latest.revision!.visible;
    final apple = expected['stock/AAPL'] as Map;
    expected['stock/AAPL'] = {
      ...apple,
      'data': {...apple['data'] as Map, 'englishName': 'Apple Inc.'},
    };
    final saved = await store.fillEnglishNames(names);
    expect(saved.revision!.visible, expected);
    final other = ReliableStockStore(bDir.path, cloudDirectory: cloud.path);
    expect((await other.read()).revision!.visible, expected);
  });

  test(
    'offline outbox survives restart and counter rollback keeps the local edit recoverable',
    () async {
      final a = ReliableStockStore(aDir.path, cloudDirectory: cloud.path);
      final row = dividend();
      await a.save(
        [stock()],
        {},
        {
          'TEST': [row],
        },
      );
      final file = AtomicDocument(aDir.path, stockStateFile);
      final initial = ReplicatedDocument.fromJson((await file.read())!);
      final id = initial.records.keys.singleWhere(
        (k) => k.startsWith('dividend/'),
      );
      final actor = initial.records[id]!.single.clock.keys.single;
      a.cloudDirectory = null;
      await a.save(null, null, {
        'TEST': [row.copyWith(amount: 99)],
      });
      expect(
        ReplicatedDocument.fromJson((await file.read())!).pending[id],
        isNotEmpty,
      );
      final advanced = ReplicatedDocument.fromJson(initial.toJson());
      final value = (advanced.winner(id)!.value as Map).cast<String, dynamic>();
      advanced.records[id] = [
        RecordVersion(
          {actor: 100},
          {
            ...value,
            'data': {
              ...(value['data'] as Map).cast<String, dynamic>(),
              'amount': 33,
            },
          },
        ),
      ];
      final payload = advanced.toJson(includePending: false);
      final replica = Directory(
        '${cloud.path}/$stockStateFile.replicas',
      ).listSync().whereType<File>().single;
      await replica.writeAsString(
        jsonEncode({
          'format': 1,
          'payload': payload,
          'checksum': storageFingerprint(payload),
        }),
      );
      Object? error;
      final restarted = ReliableStockStore(
        aDir.path,
        cloudDirectory: cloud.path,
        onCloudError: (e) => error = e,
      );
      expect((await restarted.read()).dividends['TEST']!.single.amount, 33);
      expect(error, isA<SyncConflictException>());
      final variants = (await restarted.conflicts())[id]!;
      final chosen = variants.singleWhere(
        (v) => ((v['value'] as Map)['data'] as Map)['amount'] == 99,
      );
      expect(
        ReplicatedDocument.fromJson((await file.read())!).pending[id],
        isNotEmpty,
      );
      expect(
        (jsonDecode(await replica.readAsString()) as Map)['payload'],
        isNot(contains('pending')),
      );
      final stale = await restarted.read();
      final keepRemote = variants.singleWhere(
        (v) => ((v['value'] as Map)['data'] as Map)['amount'] == 33,
      );
      await restarted.resolve(id, storageFingerprint(keepRemote));
      expect(
        ReplicatedDocument.fromJson((await file.read())!).pending,
        isEmpty,
      );
      await restarted.save(
        [stale.stocks.single.copyWith(companyName: 'Renamed')],
        null,
        null,
        base: stale,
      );
      expect(
        ReplicatedDocument.fromJson((await file.read())!).pending,
        isEmpty,
      );
      expect(error, isNull);
      await restarted.resolve(id, storageFingerprint(chosen));
      expect((await restarted.read()).dividends['TEST']!.single.amount, 99);
      expect(
        ReplicatedDocument.fromJson((await file.read())!).pending,
        isEmpty,
      );
      expect(error, isNull);
      expect(
        (await ReliableStockStore(
          bDir.path,
          cloudDirectory: cloud.path,
        ).read()).dividends['TEST']!.single.amount,
        99,
      );
    },
  );

  test(
    'prepending offline records preserves old record identities and does not create order-only conflicts',
    () async {
      final a = ReliableStockStore(aDir.path, cloudDirectory: cloud.path);
      final b = ReliableStockStore(bDir.path, cloudDirectory: cloud.path);
      final initial = trade();
      await a.save(
        [stock()],
        {
          'TEST': [initial],
        },
        {},
      );
      final aa = await a.read(), bb = await b.read();
      a.cloudDirectory = null;
      b.cloudDirectory = null;
      final first = trade(
        price: 20,
      ).copyWith(operationTime: DateTime.utc(2026, 1, 3));
      final second = trade(
        price: 30,
      ).copyWith(operationTime: DateTime.utc(2026, 1, 4));
      await a.save(
        null,
        {
          'TEST': [first, initial],
        },
        null,
        base: aa,
      );
      await b.save(
        null,
        {
          'TEST': [second, initial],
        },
        null,
        base: bb,
      );
      a.cloudDirectory = cloud.path;
      b.cloudDirectory = cloud.path;
      await a.read();
      await b.read();
      final rows = (await a.read()).operations['TEST']!;
      expect(rows.map((r) => r.id), [second.id, first.id, initial.id]);
      expect(await a.conflicts(), isEmpty);
    },
  );

  test(
    'fresh devices prefer versioned replicas over old cloud compatibility mirrors',
    () async {
      final a = ReliableStockStore(aDir.path, cloudDirectory: cloud.path);
      await a.save(
        [stock()],
        {
          'TEST': [trade()],
        },
        {},
      );
      await File(
        '${cloud.path}/stocks.json',
      ).writeAsString(jsonEncode(stocksToJson([stock(shares: 999)])));
      final b = ReliableStockStore(bDir.path, cloudDirectory: cloud.path);
      final snapshot = await b.read();
      expect(snapshot.stocks.single.shares, 10);
      expect(await b.conflicts(), isEmpty);
    },
  );

  test(
    'first download containing only damaged versioned replicas cannot be committed as empty data',
    () async {
      final folder = await Directory(
        '${cloud.path}/$stockStateFile.replicas',
      ).create();
      await File('${folder.path}/broken.json').writeAsString('[]');
      await expectLater(
        ReliableStockStore(aDir.path, cloudDirectory: cloud.path).read(),
        throwsFormatException,
      );
      expect(await File('${aDir.path}/stock_state.json').exists(), isFalse);
    },
  );

  test(
    'unversioned migration does not infer causality from array positions and retains differing sources',
    () async {
      await File('${aDir.path}/stocks.json').writeAsString(
        jsonEncode(stocksToJson([stock(symbol: 'ONE'), stock(symbol: 'TWO')])),
      );
      await File('${bDir.path}/stocks.json').writeAsString(
        jsonEncode(
          stocksToJson([
            stock(symbol: 'TWO').copyWith(companyName: 'Changed'),
            stock(symbol: 'ONE'),
          ]),
        ),
      );
      final a = ReliableStockStore(aDir.path),
          b = ReliableStockStore(bDir.path);
      await a.read();
      await b.read();
      a.cloudDirectory = cloud.path;
      b.cloudDirectory = cloud.path;
      await a.read();
      await b.read();
      await a.read();
      final versions = (await a.conflicts())['stock/TWO']!;
      expect(
        versions.map(
          (v) => (((v['value'] as Map)['data'] as Map)['companyName']),
        ),
        containsAll(['TWO company', 'Changed']),
      );
    },
  );

  test(
    'serial writes from one device cannot reuse a stale snapshot counter',
    () async {
      final store = ReliableStockStore(aDir.path);
      await store.save([stock()], {}, {});
      final old = await store.read();
      await store.save(
        [stock().copyWith(companyName: 'first')],
        null,
        null,
        base: old,
      );
      final last = await store.save(
        [stock().copyWith(companyName: 'second')],
        null,
        null,
        base: old,
      );
      expect(last.stocks.single.originalCompanyName, 'second');
      expect(await store.conflicts(), isEmpty);
    },
  );

  test(
    'deleting only the last trade clears its derived holding and compatibility projection',
    () async {
      final a = ReliableStockStore(aDir.path, cloudDirectory: cloud.path);
      final b = ReliableStockStore(bDir.path, cloudDirectory: cloud.path);
      await a.save(
        [stock()],
        {
          'TEST': [trade()],
        },
        {},
      );
      await b.read();
      final deleted = await a.save(null, {}, null);
      expect(deleted.operations, isEmpty);
      expect(deleted.stocks.single.shares, 0);
      final synced = await b.read();
      expect(synced.operations, isEmpty);
      expect(synced.stocks.single.totalValue, 0);
      final raw =
          jsonDecode(await File('${bDir.path}/stocks.json').readAsString())
              as List;
      expect((raw.single as Map)['shares'], 0);
      expect(
        (await ReliableStockStore(
          bDir.path,
          cloudDirectory: cloud.path,
        ).read()).stocks.single.shares,
        0,
      );
    },
  );

  test(
    'wrong typed legacy data is reported as invalid data and never migrated over the original',
    () async {
      final original = jsonEncode([
        {'symbol': 'BAD', 'shares': 'not-a-number'},
      ]);
      final legacy = File('${aDir.path}/stocks.json');
      await legacy.writeAsString(original);
      await expectLater(
        ReliableStockStore(aDir.path).read(),
        throwsFormatException,
      );
      expect(await legacy.readAsString(), original);
      expect(await File('${aDir.path}/stock_state.json').exists(), isFalse);
    },
  );

  test(
    'valid JSON with a damaged checksum and a future mtime cannot replace local financial data',
    () async {
      Object? error;
      final store = ReliableStockStore(
        aDir.path,
        cloudDirectory: cloud.path,
        onCloudError: (failure) => error = failure,
      );
      await store.save([stock()], {}, {});
      final replicas = Directory('${cloud.path}/$stockStateFile.replicas');
      final valid = replicas.listSync().whereType<File>().single;
      final changed = (jsonDecode(await valid.readAsString()) as Map)
          .cast<String, dynamic>();
      final records = ((changed['payload'] as Map)['records'] as Map);
      final entity =
          ((records.values.first as List).first as Map)['value'] as Map;
      (entity['data'] as Map)['shares'] = 999999;
      final broken = File('${replicas.path}/damaged.json');
      await broken.writeAsString(jsonEncode(changed));
      await broken.setLastModified(DateTime(2099));
      expect((await store.read()).stocks.single.shares, 10);
      expect(error, isFormatException);
      expect(await broken.readAsString(), jsonEncode(changed));
      await broken.delete();
      expect((await store.read()).stocks.single.shares, 10);
      expect(error, isNull);
    },
  );

  test(
    'a side reader cannot turn an unseen remote addition into a local deletion',
    () async {
      final a = ReliableStockStore(aDir.path, cloudDirectory: cloud.path);
      final b = ReliableStockStore(bDir.path, cloudDirectory: cloud.path);
      final first = trade();
      await a.save(
        [stock()],
        {
          'TEST': [first],
        },
        {},
      );
      final ui = await b.read();
      final remote = trade(price: 77);
      await a.save(null, {
        'TEST': [first, remote],
      }, null);
      await b.read(); // 另一入口更新服务中的最近读取，页面仍停留在原快照。
      final local = trade(price: 88);
      final committed = await b.save(
        ui.stocks,
        {
          'TEST': [first, local],
        },
        ui.dividends,
        base: ui,
      );
      expect(committed.operations['TEST']!.map((e) => e.id).toSet(), {
        first.id,
        remote.id,
        local.id,
      });
      expect(committed.stocks.single.shares, 30);
    },
  );

  test(
    'archived conflicting values survive backup import and can be causally restored',
    () async {
      final a = ReliableStockStore(aDir.path, cloudDirectory: cloud.path);
      final b = ReliableStockStore(bDir.path, cloudDirectory: cloud.path);
      final initial = dividend();
      await a.save(
        [stock()],
        {},
        {
          'TEST': [initial],
        },
      );
      await b.read();
      a.cloudDirectory = null;
      b.cloudDirectory = null;
      await a.save(null, null, {
        'TEST': [initial.copyWith(amount: 2)],
      });
      await b.save(null, null, {
        'TEST': [initial.copyWith(amount: 3)],
      });
      a.cloudDirectory = cloud.path;
      b.cloudDirectory = cloud.path;
      await a.read();
      await b.read();
      await a.read();
      final archive = await a.recoveryArchive();
      final freshDir = await Directory('${root.path}/fresh').create();
      final fresh = ReliableStockStore(freshDir.path);
      await fresh.save(
        [stock()],
        {},
        {
          'TEST': [initial],
        },
      );
      await fresh.importRecoveryArchive(archive);
      final conflicts = await fresh.conflicts();
      final id = conflicts.keys.single;
      final chosen = conflicts[id]!.firstWhere(
        (v) => ((v['value'] as Map)['data'] as Map)['amount'] == 2,
      );
      final restored = await fresh.resolve(id, storageFingerprint(chosen));
      expect(restored.dividends['TEST']!.single.amount, 2);
      fresh.cloudDirectory = cloud.path;
      await fresh.read();
      await a.read();
      expect((await a.read()).dividends['TEST']!.single.amount, 2);
    },
  );

  test(
    'two offline devices append distinct trades without losing either record',
    () async {
      final a = ReliableStockStore(aDir.path, cloudDirectory: cloud.path);
      final b = ReliableStockStore(bDir.path, cloudDirectory: cloud.path);
      final initial = trade();
      await a.save(
        [stock()],
        {
          'TEST': [initial],
        },
        {},
      );
      await a.read();
      await b.read();
      a.cloudDirectory = null;
      b.cloudDirectory = null;
      final aTrade = trade(price: 20), bTrade = trade(price: 30);
      await a.save(null, {
        'TEST': [initial, aTrade],
      }, null);
      await b.save(null, {
        'TEST': [initial, bTrade],
      }, null);
      a.cloudDirectory = cloud.path;
      b.cloudDirectory = cloud.path;
      await Future.wait([a.read(), b.read()]);
      final aa = await a.read(), bb = await b.read();
      expect(aa.operations['TEST']!.map((r) => r.id).toSet(), {
        initial.id,
        aTrade.id,
        bTrade.id,
      });
      expect(bb.operations['TEST']!.map((r) => r.id).toSet(), {
        initial.id,
        aTrade.id,
        bTrade.id,
      });
      expect(await a.conflicts(), isEmpty);
    },
  );

  test(
    'last stock and dividend deletion survives an offline stale device and restart',
    () async {
      final a = ReliableStockStore(aDir.path, cloudDirectory: cloud.path);
      final b = ReliableStockStore(bDir.path, cloudDirectory: cloud.path);
      await a.save(
        [stock()],
        {
          'TEST': [trade()],
        },
        {
          'TEST': [dividend()],
        },
      );
      final old = await b.read();
      a.cloudDirectory = null;
      b.cloudDirectory = null;
      await a.save([], {}, {});
      await File(
        '${bDir.path}/stock_state.json',
      ).setLastModified(DateTime(2099));
      await b.save(old.stocks, old.operations, old.dividends);
      a.cloudDirectory = cloud.path;
      b.cloudDirectory = cloud.path;
      await a.read();
      await b.read();
      final restarted = ReliableStockStore(
        bDir.path,
        cloudDirectory: cloud.path,
      );
      final result = await restarted.read();
      expect(result.stocks, isEmpty);
      expect(result.operations, isEmpty);
      expect(result.dividends, isEmpty);
    },
  );

  test(
    'concurrent dividend edits retain both versions and support explicit recovery',
    () async {
      final a = ReliableStockStore(aDir.path, cloudDirectory: cloud.path);
      final b = ReliableStockStore(bDir.path, cloudDirectory: cloud.path);
      final row = dividend();
      await a.save(
        [stock()],
        {},
        {
          'TEST': [row],
        },
      );
      await b.read();
      a.cloudDirectory = null;
      b.cloudDirectory = null;
      await a.save(null, null, {
        'TEST': [row.copyWith(amount: 2)],
      });
      await b.save(null, null, {
        'TEST': [row.copyWith(amount: 3)],
      });
      a.cloudDirectory = cloud.path;
      b.cloudDirectory = cloud.path;
      await a.read();
      await b.read();
      await a.read();
      final conflicts = await a.conflicts();
      expect(conflicts, hasLength(1));
      final id = conflicts.keys.single;
      final selected = conflicts[id]!.firstWhere(
        (v) => (v['value'] as Map)['data']['amount'] == 2,
      );
      final result = await a.resolve(id, storageFingerprint(selected));
      expect(result.dividends['TEST']!.single.amount, 2);
      expect((await b.read()).dividends['TEST']!.single.amount, 2);
    },
  );

  test('bad cloud JSON cannot erase a valid local portfolio', () async {
    Object? error;
    final store = ReliableStockStore(
      aDir.path,
      cloudDirectory: cloud.path,
      onCloudError: (e) => error = e,
    );
    await store.save(
      [stock()],
      {
        'TEST': [trade()],
      },
      {},
    );
    final replicas = Directory('${cloud.path}/$stockStateFile.replicas');
    await File('${replicas.path}/broken.json').writeAsString('[]');
    expect((await store.read()).stocks.single.symbol, 'TEST');
    expect(error, isA<FormatException>());
    await File('${replicas.path}/broken.json').delete();
    await store.read();
    expect(error, isNull);
  });

  test(
    'failed related mirror preparation leaves the entire canonical commit unchanged',
    () async {
      final store = ReliableStockStore(aDir.path);
      await store.save(
        [stock()],
        {
          'TEST': [trade()],
        },
        {
          'TEST': [dividend()],
        },
      );
      final before = await File('${aDir.path}/$stockStateFile').readAsString();
      await File('${aDir.path}/records.json').delete();
      await Directory('${aDir.path}/records.json').create();
      await expectLater(
        store.save([], {}, {}),
        throwsA(isA<FileSystemException>()),
      );
      expect(await File('${aDir.path}/$stockStateFile').readAsString(), before);
      expect((await store.read()).stocks, hasLength(1));
    },
  );

  test(
    'corrupt canonical data is reported without overwriting it or its recovery copy',
    () async {
      final store = ReliableStockStore(aDir.path);
      await store.save([stock()], {}, {});
      await store.save([stock(price: 20)], {}, {});
      final previous = File('${aDir.path}/$stockStateFile.previous');
      final backup = await previous.readAsString();
      final primary = File('${aDir.path}/$stockStateFile');
      await primary.writeAsString('{bad');
      await expectLater(store.read(), throwsFormatException);
      await expectLater(store.save([], {}, {}), throwsFormatException);
      expect(await primary.readAsString(), '{bad');
      expect(await previous.readAsString(), backup);
    },
  );

  test(
    'legacy records receive deterministic separate identities retained by edits and backup round trips',
    () {
      final raw = recordsToJson({
        'TEST': [trade()],
      });
      final row = (raw.single['records'] as List).single as Map;
      row.remove('id');
      (raw.single['records'] as List).add(Map<String, Object>.from(row));
      final a = recordsFromJson(raw),
          b = recordsFromJson(
            jsonDecode(jsonEncode(raw)).cast<Map<String, dynamic>>(),
          );
      expect(a['TEST']!.map((e) => e.id), b['TEST']!.map((e) => e.id));
      expect(a['TEST']![0].id, isNot(a['TEST']![1].id));
      expect(a['TEST']![0].copyWith(amount: 9).id, a['TEST']![0].id);
      expect(
        recordsFromJson(recordsToJson(a))['TEST']!.map((e) => e.id),
        a['TEST']!.map((e) => e.id),
      );
    },
  );

  test(
    'assets merge independent offline edits and propagate deletion of the last asset',
    () async {
      ReliableAssetStore node(Directory directory) => ReliableAssetStore(
        directory.path,
        legacyCategoryNames: () async => {},
        cloudDirectory: cloud.path,
      );
      final a = node(aDir), b = node(bDir);
      await a.save(
        AssetSnapshot(
          [
            CashAccount(id: 'one', name: 'One', balance: 1),
            CashAccount(id: 'two', name: 'Two', balance: 2),
          ],
          [],
          {},
        ),
      );
      final base = await b.read();
      a.cloudDirectory = null;
      b.cloudDirectory = null;
      await a.save(
        AssetSnapshot(
          [CashAccount(id: 'one', name: 'One', balance: 10), base.assets.last],
          [],
          {},
        ),
      );
      await b.save(
        AssetSnapshot(
          [base.assets.first, CashAccount(id: 'two', name: 'Two', balance: 20)],
          [],
          {},
        ),
      );
      a.cloudDirectory = cloud.path;
      b.cloudDirectory = cloud.path;
      await a.read();
      await b.read();
      expect((await a.read()).assets.map((a) => (a as CashAccount).balance), [
        10,
        20,
      ]);
      await a.save(const AssetSnapshot([], [], {}));
      expect((await b.read()).assets, isEmpty);
    },
  );

  test(
    'different settings fields merge without syncing the device-local sync toggle',
    () async {
      final a = ReliableSettingsStore(
        aDir.path,
        syncEnabled: () => true,
        cloudDirectory: cloud.path,
      );
      final b = ReliableSettingsStore(
        bDir.path,
        syncEnabled: () => false,
        cloudDirectory: cloud.path,
      );
      await a.save({'theme': 'dark', 'language': 'en', 'sync_settings': true});
      await b.read();
      a.cloudDirectory = null;
      b.cloudDirectory = null;
      await a.save({'theme': 'light', 'language': 'en'});
      await b.save({'theme': 'dark', 'language': 'zh'});
      a.cloudDirectory = cloud.path;
      b.cloudDirectory = cloud.path;
      await a.read();
      await b.read();
      expect(await a.read(), {'theme': 'light', 'language': 'zh'});
      expect(
        jsonDecode(
          await File('${bDir.path}/settings.json').readAsString(),
        )['sync_settings'],
        false,
      );
    },
  );
}
