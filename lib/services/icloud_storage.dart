import '../utils/stock_calculator.dart';
import '../models/asset_activity.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../config/app_config.dart';
import '../models/stock_model.dart';
import '../models/asset_account.dart';
import '../utils/currency_util.dart';
import '../utils/trading_day_util.dart';
import 'serde/serde.dart';
import 'serde/reliable_stock_store.dart';
import 'serde/replicated_document.dart';
import 'serde/atomic_document.dart';
import 'serde/stock_snapshot.dart';
import 'serde/sync_request_history.dart';
import 'serde/reliable_asset_store.dart';
import 'serde/storage_file_lock.dart';
import 'serde/reliable_settings_store.dart';
import 'settings_service.dart';

/// 本地持久化 + 配置 iCloud 同步服务
class IcloudStorage {
  static const _channel = MethodChannel('org.bitlap.assets/icloud');

  // 记录真实文件同步失败；本地提交仍然成功，UI 不得误报为云端已同步。
  static final Map<String, Object> _cloudWriteErrors = {};
  static Object? get pendingCloudError =>
      SettingsService.cachedSyncEnabled && _cloudWriteErrors.isNotEmpty
      ? _cloudWriteErrors.values.first
      : null;

  static bool get hasPendingStorageWork =>
      _retrying != null ||
      _initializing != null ||
      _assetBusy ||
      SettingsService.hasPendingWrites ||
      AtomicDocument.hasPendingOperations;

  static String? _cloudPath;
  static String? _localPath;

  static Future<void>? _initializing;
  static DateTime? _lastCloudCheck;
  static bool _cloudPending = false;
  static final dataRevision = ValueNotifier<int>(0);

  /// 同一轮初始化串行；云端不可用时后续主动读取可以重新查询。
  static Future<void> ensureInit() {
    if (_initializing != null) return _initializing!;
    if (_localPath != null &&
        _lastCloudCheck != null &&
        DateTime.now().difference(_lastCloudCheck!) <
            const Duration(seconds: 10)) {
      return Future.value();
    }
    late final Future<void> future;
    future = _initialize().whenComplete(() {
      if (identical(_initializing, future)) _initializing = null;
    });
    _initializing = future;
    return future;
  }

  static Future<void> _initialize() async {
    _localPath ??= (await getApplicationDocumentsDirectory()).path;
    _lastCloudCheck = DateTime.now();
    if (!await SettingsService.getSyncSettings()) {
      _cloudPath = null;
      _cloudPending = false;
      _lastCloudCheck = null;
      return;
    }
    try {
      _cloudPath = await _channel.invokeMethod<String>('getContainerUrl');
      if (_cloudPath == null || _cloudPath!.isEmpty) {
        throw PlatformException(code: 'cloud_unavailable');
      }
      await Directory(_cloudPath!).create(recursive: true);
      final status = await _channel.invokeMethod<Object?>('prepareSync');
      _cloudPending = status is Map && status['pending'] == true;
      if (_cloudPending) {
        _cloudWriteErrors['availability'] = PlatformException(
          code: 'cloud_pending',
        );
      } else {
        _cloudWriteErrors.remove('availability');
      }
    } on MissingPluginException {
      _cloudWriteErrors['availability'] = PlatformException(
        code: 'cloud_unavailable',
      );
    } catch (error) {
      _cloudPath = null;
      _cloudWriteErrors['availability'] = error;
    }
  }

  static final _temporaryIdentity = newStorageId();
  static Object? _identityError;
  static Future<String> _deviceIdentity() async {
    try {
      final identity = await _channel.invokeMethod<String>(
        'getSyncDeviceIdentity',
      );
      if (identity == null) throw PlatformException(code: 'cloud_identity');
      _identityError = null;
      _cloudWriteErrors.remove('identity');
      return identity;
    } catch (error) {
      _identityError = error;
      _cloudWriteErrors['identity'] = PlatformException(code: 'cloud_identity');
      return _temporaryIdentity;
    }
  }

  static Future<void> _publishReplica(
    String name,
    String device,
    String content,
  ) async {
    if (_identityError != null || device == _temporaryIdentity) {
      throw PlatformException(code: 'cloud_identity');
    }
    await _channel.invokeMethod('writeReplica', {
      'name': name,
      'device': device,
      'content': content,
    });
  }

  static Future<void> _guardFirstDownload(
    String canonical,
    String legacy,
  ) async {
    if (_cloudPending &&
        !await File('$_localPath/$canonical').exists() &&
        !await File('$_localPath/$legacy').exists()) {
      throw PlatformException(code: 'cloud_pending');
    }
  }

  static ReliableStockStore? _stockStore;

  static Future<ReliableStockStore> _stocks() async {
    await ensureInit();
    await _guardFirstDownload(stockStateFile, stocksFile);
    final store = _stockStore ??= ReliableStockStore(
      _localPath!,
      deviceIdentity: Platform.isIOS ? _deviceIdentity : null,
      writeReplica: Platform.isIOS ? _publishReplica : null,
      onCloudError: (error) {
        if (error == null) {
          _cloudWriteErrors.remove(stockStateFile);
        } else {
          _cloudWriteErrors[stockStateFile] = error;
        }
      },
    );
    store.cloudDirectory = await SettingsService.getSyncSettings()
        ? _cloudPath
        : null;
    return store;
  }

  /// 三类关联数据以同一文档原子提交，旧文件仅作为兼容镜像。
  static Future<void> saveStocks(
    List<StockModel> stocks,
    Map<String, List<OperationRecord>>? records,
    Map<String, List<DividendRecord>>? dividendRecords,
  ) async {
    await commitStocks(stocks, records, dividendRecords);
  }

  static Future<StockSnapshot> commitStocks(
    List<StockModel> stocks,
    Map<String, List<OperationRecord>>? records,
    Map<String, List<DividendRecord>>? dividendRecords, {
    StockSnapshot? base,
  }) async {
    final saved = await (await _stocks()).save(
      stocks,
      records,
      dividendRecords,
      base: base,
    );
    // 旧版本可读取这些镜像，但新版同步以带删除标记的设备副本为准。
    await _syncToCloud(stocksFile);
    await _syncToCloud(recordsFile);
    await _syncToCloud(dividendRecordsFile);
    return saved;
  }

  static Future<StockSnapshot> saveOperationRecords(
    Map<String, List<OperationRecord>> records, {
    StockSnapshot? base,
  }) async {
    final saved = await (await _stocks()).save(null, records, null, base: base);
    await _syncToCloud(stocksFile);
    await _syncToCloud(recordsFile);
    await _syncToCloud(dividendRecordsFile);
    return saved;
  }

  static Future<StockSnapshot> saveDividendRecords(
    Map<String, List<DividendRecord>> records, {
    StockSnapshot? base,
  }) async {
    final saved = await (await _stocks()).save(null, null, records, base: base);
    await _syncToCloud(stocksFile);
    await _syncToCloud(recordsFile);
    await _syncToCloud(dividendRecordsFile);
    return saved;
  }

  static Future<StockSnapshot> loadStockSnapshot() async =>
      (await _stocks()).read();

  static Future<
    (
      List<StockModel>,
      Map<String, List<OperationRecord>>,
      Map<String, List<DividendRecord>>,
    )
  >
  loadStocks() async {
    final snapshot = await (await _stocks()).read();
    final corrected = snapshot.stocks.map((stock) {
      final history = snapshot.operations[stock.symbol] ?? [];
      return history.any((r) => r.isAdjustment)
          ? StockCalculator.recalculateFromRecords(stock, history)
          : stock;
    }).toList();
    return (corrected, snapshot.operations, snapshot.dividends);
  }

  static Future<Map<String, List<Map<String, dynamic>>>>
  stockSyncConflicts() async => (await _stocks()).conflicts();

  static Future<void> resolveStockSyncConflict(
    String id,
    String fingerprint,
  ) async {
    await (await _stocks()).resolve(id, fingerprint);
  }

  static Future<void>? _retrying;
  static Object? _syncHistoryError;

  static Future<SyncRequestHistoryStore> _syncHistoryStore() async {
    final root = await getApplicationSupportDirectory();
    return SyncRequestHistoryStore('${root.path}/iAssetsSync');
  }

  static Future<SyncRequestHistory> syncRequestHistory() async {
    if (_syncHistoryError != null) throw _syncHistoryError!;
    return (await _syncHistoryStore()).read();
  }

  static Future<void> _recordSyncRequest(
    DateTime attemptedAt, {
    bool completed = false,
  }) async {
    try {
      await (await _syncHistoryStore()).record(
        completed ? DateTime.now().toUtc() : attemptedAt,
        completed: completed,
        attemptedAt: attemptedAt,
      );
      _syncHistoryError = null;
    } catch (error) {
      // 时间元数据不可写不改变已完成的数据同步结果。
      _syncHistoryError = error;
      debugPrint(
        '[iCloud] Sync request history unavailable: ${error.runtimeType}',
      );
    }
  }

  static Future<void> retrySync() {
    if (_retrying != null) return _retrying!;
    late final Future<void> task;
    task = _retrySync().whenComplete(() {
      if (identical(_retrying, task)) _retrying = null;
    });
    _retrying = task;
    return task;
  }

  static Future<void> _retrySync() async {
    if (!await SettingsService.getSyncSettings()) return;
    final attemptedAt = DateTime.now().toUtc();
    await _recordSyncRequest(attemptedAt);
    _stockStore?.resetDeviceIdentity();
    _assetStore?.resetDeviceIdentity();
    _settingsStore?.resetDeviceIdentity();
    _lastCloudCheck = null;
    await ensureInit();
    await (await _settingsStorage()).read();
    await (await _stocks()).read();
    await _withAssetLock(() async => (await _assetStorage()).read());
    dataRevision.value++;
    if (pendingCloudError != null) throw pendingCloudError!;
    if (!SettingsService.cachedSyncEnabled) return;
    if (_cloudPath == null || _cloudPending) {
      throw PlatformException(
        code: _cloudPending ? 'cloud_pending' : 'cloud_unavailable',
      );
    }
    await _recordSyncRequest(attemptedAt, completed: true);
  }

  static Future<Map<String, dynamic>> exportRecoveryArchive() async => {
    'stocks': await (await _stocks()).recoveryArchive(),
    'assets': await (await _assetStorage()).recoveryArchive(),
    'settings': await (await _settingsStorage()).recoveryArchive(),
  };

  static Future<void> importRecoveryArchive(
    Map<String, dynamic> archive,
  ) async {
    if (archive['stocks'] is Map) {
      await (await _stocks()).importRecoveryArchive(
        (archive['stocks'] as Map).cast<String, dynamic>(),
      );
    }
    if (archive['assets'] is Map) {
      await (await _assetStorage()).importRecoveryArchive(
        (archive['assets'] as Map).cast<String, dynamic>(),
      );
    }
    if (archive['settings'] is Map) {
      await (await _settingsStorage()).importRecoveryArchive(
        (archive['settings'] as Map).cast<String, dynamic>(),
      );
    }
  }

  static Future<
    List<({String scope, String id, List<Map<String, dynamic>> versions})>
  >
  syncConflicts() async {
    final result =
        <({String scope, String id, List<Map<String, dynamic>> versions})>[];
    for (final (scope, rows) in [
      ('stocks', await (await _stocks()).conflicts()),
      ('assets', await (await _assetStorage()).conflicts()),
      ('settings', await (await _settingsStorage()).conflicts()),
    ]) {
      for (final entry in rows.entries) {
        result.add((scope: scope, id: entry.key, versions: entry.value));
      }
    }
    return result;
  }

  static Future<void> resolveSyncConflict(
    String scope,
    String id,
    Map<String, dynamic> version,
  ) async {
    final fingerprint = storageFingerprint(version);
    switch (scope) {
      case 'stocks':
        await (await _stocks()).resolve(id, fingerprint);
      case 'assets':
        await _withAssetLock(
          () async => (await _assetStorage()).resolve(id, fingerprint),
        );
      case 'settings':
        await SettingsService.flushWrites();
        await (await _settingsStorage()).resolve(id, fingerprint);
        await SettingsService.reload();
      default:
        throw const FormatException('Unknown recovery scope');
    }
    dataRevision.value++;
  }

  static Future<List<String>> recoverableScopes() async => [
    if (await (await _stocks()).canRecover()) 'stocks',
    if (await (await _assetStorage()).canRecover()) 'assets',
    if (await (await _settingsStorage()).canRecover()) 'settings',
  ];

  static Future<void> recoverScope(String scope) async {
    switch (scope) {
      case 'stocks':
        await (await _stocks()).recover();
      case 'assets':
        await _withAssetLock(() async => (await _assetStorage()).recover());
      case 'settings':
        await SettingsService.flushWrites();
        await (await _settingsStorage()).recover();
        await SettingsService.reload();
      default:
        throw const FormatException('Unknown recovery scope');
    }
    dataRevision.value++;
  }

  static ReliableSettingsStore? _settingsStore;
  static Future<ReliableSettingsStore> _settingsStorage() async {
    await ensureInit();
    await _guardFirstDownload(settingsSyncStateFile, settingsFile);
    final store = _settingsStore ??= ReliableSettingsStore(
      _localPath!,
      syncEnabled: () => SettingsService.cachedSyncEnabled,
      deviceIdentity: Platform.isIOS ? _deviceIdentity : null,
      writeReplica: Platform.isIOS ? _publishReplica : null,
      onCloudError: (error) {
        if (error == null) {
          _cloudWriteErrors.remove(settingsSyncStateFile);
        } else {
          _cloudWriteErrors[settingsSyncStateFile] = error;
        }
      },
    );
    store.cloudDirectory = await SettingsService.getSyncSettings()
        ? _cloudPath
        : null;
    return store;
  }

  static Future<Map<String, dynamic>> pushSettingsToCloud(
    Map<String, dynamic> settings, {
    Map<String, dynamic>? previous,
  }) async {
    final committed = await (await _settingsStorage()).save(
      settings,
      previous: previous,
    );
    await _syncToCloud(settingsFile);
    return {
      ...committed,
      SettingsService.keySyncSettings:
          settings[SettingsService.keySyncSettings] ??
          SettingsService.cachedSyncEnabled,
    };
  }

  static Future<Map<String, dynamic>> pullSettingsFromCloud() async => {
    ...await (await _settingsStorage()).read(),
    SettingsService.keySyncSettings: SettingsService.cachedSyncEnabled,
  };

  /// 从 iCloud 拉取设置到本地文件，并刷新 SettingsService 缓存
  static Future<void> loadSettings() async {
    await SettingsService.flushWrites();
    final enabled = await SettingsService.getSyncSettings();
    if (!enabled) return;
    final generation = SettingsService.syncGeneration;
    final cloud = await pullSettingsFromCloud();
    SettingsService.acceptSynchronized(cloud, generation: generation);
  }

  /// 将当前设置同步到本地文件 + iCloud
  static Future<void> saveSettings() async {
    final settings = await SettingsService.getAll();
    await pushSettingsToCloud(settings);
  }

  /// 将本地文件同步到 iCloud（若开启了同步且有 iCloud 路径）
  static Future<void> _syncToCloud(String name) async {
    if (_cloudPath == null) return;
    final enabled = await SettingsService.getSyncSettings();
    if (!enabled) return;
    final local = File(localFilePath(_localPath!, name));
    if (!await local.exists()) return;
    final cloud = File('$_cloudPath/$name');
    try {
      await cloud.writeAsString(await local.readAsString());
      _cloudWriteErrors.remove(name);
    } catch (e) {
      _cloudWriteErrors[name] = e;
      debugPrint(
        '[${DateTime.now().toString().substring(11, 19)}][iCloud] ===> 同步到 iCloud 失败: $name - $e',
      );
    }
  }

  /// 判断云内容是否为可用 JSON（非空且可解析，且非空集合/对象）
  /// 防止 iCloud 占位文件 / 残损文件 / 空文件覆盖本地有效数据
  static bool _isUsableCloudJson(String content) {
    if (content.trim().isEmpty) return false;
    try {
      final decoded = jsonDecode(content);
      if (decoded is List) return decoded.isNotEmpty;
      if (decoded is Map) return decoded.isNotEmpty;
      return false;
    } catch (_) {
      return false;
    }
  }

  /// 从 iCloud 拉取更新到本地（若 iCloud 文件更新且内容有效）
  static Future<void> _syncFromCloud(String name) async {
    if (_cloudPath == null) return;
    final enabled = await SettingsService.getSyncSettings();
    if (!enabled) return;
    final cloud = File('$_cloudPath/$name');
    if (!await cloud.exists()) return;
    try {
      final cloudTime = await cloud.lastModified();
      final local = File(localFilePath(_localPath!, name));
      final localTime = await local.exists()
          ? await local.lastModified()
          : DateTime(0);
      if (cloudTime.isAfter(localTime)) {
        final cloudContent = await cloud.readAsString();
        if (!_isUsableCloudJson(cloudContent)) {
          debugPrint(
            '[${DateTime.now().toString().substring(11, 19)}][iCloud] ===> 云端内容为空或损坏，跳过覆盖（保护本地数据）: $name',
          );
          return;
        }
        await local.writeAsString(cloudContent);
        await local.setLastModified(cloudTime);
        debugPrint(
          '[${DateTime.now().toString().substring(11, 19)}][iCloud] ===> 从 iCloud 同步到本地: $name',
        );
      }
    } catch (e) {
      debugPrint(
        '[${DateTime.now().toString().substring(11, 19)}][iCloud] ===> 从 iCloud 拉取失败: $name - $e',
      );
    }
  }

  // 收益快照 - 天粒度（历史）
  static Future<List<ProfitSnapshot>> loadDailyProfitHistory({
    String targetCurrency = AppConfig.defaultCurrency,
  }) async {
    await ensureInit();
    await _syncFromCloud(dailyProfitFile);
    final data = await readJson(_localPath!, dailyProfitFile);
    final snapshots = data.map((e) => ProfitSnapshot.fromJson(e)).toList();
    if (targetCurrency != AppConfig.defaultCurrency) {
      return snapshots
          .map(
            (s) => ProfitSnapshot(
              time: s.time,
              totalProfit: CurrencyUtil.convertCurrency(
                s.totalProfit,
                AppConfig.defaultCurrency,
                targetCurrency,
              ),
            ),
          )
          .toList();
    }
    return snapshots;
  }

  static Future<void> saveDailyProfitHistory(
    List<ProfitSnapshot> snapshots,
  ) async {
    await ensureInit();
    final data = snapshots.map((e) => e.toJson()).toList();
    await writeJson(_localPath!, dailyProfitFile, data);
    await _syncToCloud(dailyProfitFile);
  }

  // 收益快照 - 10分钟粒度（仅当天）
  static Future<List<ProfitSnapshot>> loadIntradayProfitHistory({
    String targetCurrency = AppConfig.defaultCurrency,
  }) async {
    await ensureInit();
    await _syncFromCloud(intradayProfitFile);
    final data = await readJson(_localPath!, intradayProfitFile);
    final snapshots = data.map((e) => ProfitSnapshot.fromJson(e)).toList();
    if (targetCurrency != AppConfig.defaultCurrency) {
      return snapshots
          .map(
            (s) => ProfitSnapshot(
              time: s.time,
              totalProfit: CurrencyUtil.convertCurrency(
                s.totalProfit,
                AppConfig.defaultCurrency,
                targetCurrency,
              ),
            ),
          )
          .toList();
    }
    return snapshots;
  }

  static Future<void> saveIntradayProfitHistory(
    List<ProfitSnapshot> snapshots,
  ) async {
    await ensureInit();
    final data = snapshots.map((e) => e.toJson()).toList();
    await writeJson(_localPath!, intradayProfitFile, data);
    await _syncToCloud(intradayProfitFile);
  }

  // 在当前 isolate 内串行处理资产读取、自动转存及保存。
  static bool _assetBusy = false;
  static final List<void Function()> _assetJobs = [];

  static Future<T> _withAssetLock<T>(Future<T> Function() action) {
    final completion = Completer<T>();
    void execute() async {
      StorageFileLock? lock;
      try {
        await ensureInit();
        lock = await StorageFileLock.acquire(
          '$_localPath/$assetSyncStateFile.operation.lock',
        );
        completion.complete(await action());
      } catch (error, stack) {
        completion.completeError(error, stack);
      } finally {
        lock?.close();
        if (_assetJobs.isEmpty) {
          _assetBusy = false;
        } else {
          _assetJobs.removeAt(0)();
        }
      }
    }

    final run = Zone.current.bindCallback(execute);
    if (_assetBusy) {
      _assetJobs.add(run);
    } else {
      _assetBusy = true;
      run();
    }
    return completion.future;
  }

  static List<AssetBase> _renewDeposits(List<AssetBase> assets, DateTime now) =>
      [
        for (final asset in assets)
          asset is TimeDeposit ? asset.renewedThrough(now) : asset,
      ];

  static ReliableAssetStore? _assetStore;
  static Future<ReliableAssetStore> _assetStorage() async {
    await ensureInit();
    await _guardFirstDownload(assetSyncStateFile, assetsFile);
    final store = _assetStore ??= ReliableAssetStore(
      _localPath!,
      legacyCategoryNames: _categoryNames,
      deviceIdentity: Platform.isIOS ? _deviceIdentity : null,
      writeReplica: Platform.isIOS ? _publishReplica : null,
      onCloudError: (error) {
        if (error == null) {
          _cloudWriteErrors.remove(assetSyncStateFile);
        } else {
          _cloudWriteErrors[assetSyncStateFile] = error;
        }
      },
    );
    store.cloudDirectory = await SettingsService.getSyncSettings()
        ? _cloudPath
        : null;
    return store;
  }

  static Future<List<Map<String, dynamic>>> _readAssetState() async => [
    (await (await _assetStorage()).read()).state,
  ];

  static final _assetBases = Expando<AssetSnapshot>();
  static AssetSnapshot? assetSnapshotFor(List<AssetBase> assets) =>
      _assetBases[assets];
  static Future<List<AssetBase>> _readAssets() async {
    final snapshot = await (await _assetStorage()).read();
    _assetBases[snapshot.assets] = snapshot;
    return snapshot.assets;
  }

  /// 自动转存必须先保存成功，再向调用方返回更新后的余额。
  static Future<List<AssetBase>> loadAssets({
    bool renewDeposits = true,
    DateTime? asOf,
  }) => _withAssetLock(() async {
    final assets = await _readAssets();
    if (!renewDeposits) return assets;
    final updated = _renewDeposits(assets, asOf ?? DateTime.now());
    if (List.generate(
      assets.length,
      (i) => !identical(assets[i], updated[i]),
    ).any((changed) => changed)) {
      return (await _writeAssets(updated, requireSuccess: true)).assets;
    }
    _assetBases[updated] = _assetBases[assets];
    return updated;
  });

  static Future<List<AssetBase>> setDepositAutoRenew(String id, bool enabled) =>
      _withAssetLock(() async {
        final now = DateTime.now();
        final assets = await _readAssets();
        final index = assets.indexWhere((asset) => asset.id == id);
        if (index < 0 || assets[index] is! TimeDeposit) {
          throw StateError('Deposit not found');
        }
        final original = assets[index] as TimeDeposit;
        final deposit = TimeDeposit.fromJson({
          ...original.toJson(),
          'autoRenew': enabled,
          'updatedAt': now.toIso8601String(),
        });
        deposit.createdAt = original.createdAt;
        assets[index] = enabled ? deposit.renewedThrough(now) : deposit;
        final updated = enabled ? _renewDeposits(assets, now) : assets;
        return (await _writeAssets(updated, requireSuccess: true)).assets;
      });

  /// [requireSuccess] requires an atomic local save; cloud sync remains best effort.
  static Future<void> saveAssets(
    List<AssetBase> assets, {
    bool requireSuccess = false,
    AssetSnapshot? base,
    List<AssetActivity>? restoredActivity,
  }) => _withAssetLock(() async {
    final updated = _renewDeposits(assets, DateTime.now());
    await _writeAssets(
      updated,
      base: base,
      restoredActivity: restoredActivity,
      requireSuccess:
          requireSuccess ||
          updated.any((asset) => asset is TimeDeposit && asset.autoRenew),
    );
  });

  static Future<List<AssetActivity>> _readActivity() async {
    await ensureInit();
    final state = await _readAssetState();
    if (state.isEmpty) return [];
    return (state.single['activity'] as List? ?? [])
        .map(
          (item) =>
              AssetActivity.fromJson((item as Map).cast<String, dynamic>()),
        )
        .toList();
  }

  static Future<Map<String, String>> _categoryNames() async => {
    for (final category in await SettingsService.getAssetCategories())
      if (category['customName'] is String &&
          (category['customName'] as String).trim().isNotEmpty)
        category['id'] as String: category['customName'] as String,
  };

  /// 分类保存与日志比较串行执行，避免快速连续改名丢失中间变化。
  static Future<void> saveAssetCategoryChanges(Future<void> Function() save) =>
      _withAssetLock(() async {
        await _refreshAssetCategoryActivity(ensureBaseline: true);
        await save();
        await _refreshAssetCategoryActivity();
      });

  static Future<List<AssetActivity>> loadAssetActivity() =>
      _withAssetLock(() async {
        await _refreshAssetCategoryActivity();
        return _readActivity();
      });

  static Future<void> _refreshAssetCategoryActivity({
    bool ensureBaseline = false,
  }) async {
    final assets = await _readAssets();
    final state = await _readAssetState();
    final names = await _categoryNames();
    final savedNames = state.isEmpty ? null : state.single['categoryNames'];
    if (savedNames is Map ? !mapEquals(savedNames, names) : ensureBaseline) {
      // 分类与日志属于不同文件；失败后保留旧基线，下次读取可安全重试。
      await _writeAssets(assets, requireSuccess: true);
    }
  }

  static Future<void> annotateAssetActivity(
    String id,
    String note,
  ) => _withAssetLock(() async {
    if (note.length > 500) throw ArgumentError('Note exceeds 500 characters');
    final assets = await _readAssets();
    final records = await _readActivity();
    final index = records.indexWhere((record) => record.id == id);
    if (index < 0) throw StateError('Activity not found');
    records[index] = records[index].withNote(note.trim());
    await _writeAssets(assets, requireSuccess: true, restoredActivity: records);
  });

  static Future<AssetSnapshot> _writeAssets(
    List<AssetBase> assets, {
    required bool requireSuccess,
    AssetSnapshot? base,
    List<AssetActivity>? restoredActivity,
  }) async {
    final previous = base?.assets ?? await _readAssets();
    final categoryNames = await _categoryNames();
    final state = await _readAssetState();
    final storedNames = state.isEmpty ? null : state.single['categoryNames'];
    final previousNames = storedNames is Map
        ? storedNames.cast<String, String>()
        : categoryNames;
    final activity =
        restoredActivity ??
        [
          ...await _readActivity(),
          ...AssetActivity.changes(
            previous,
            assets,
            beforeCategoryNames: previousNames,
            afterCategoryNames: categoryNames,
          ),
        ];
    // 余额与操作记录一起原子保存，也覆盖清空全部资产的情况。
    // 提交成功后，旧格式文件仅作为兼容镜像写入。
    final committed = await (await _assetStorage()).save(
      AssetSnapshot(assets, activity, categoryNames),
      base: base,
    );
    await _syncToCloud(assetStateFile);
    await _syncToCloud(assetsFile);
    _assetBases[committed.assets] = committed;
    return committed;
  }

  /// 强制同步收益快照到 iCloud
  static Future<void> syncProfitToCloud() async {
    await ensureInit();
    await _syncToCloud(dailyProfitFile);
    await _syncToCloud(intradayProfitFile);
  }

  /// 读取今日盈亏基线（剔除校正账面差额后的持仓盈亏，存于 defaultCurrency）
  static Future<(String, double)?> loadTodayBaseline() async {
    await ensureInit();
    await _syncFromCloud(todayBaselineFile);
    final file = File(localFilePath(_localPath!, todayBaselineFile));
    if (!await file.exists()) return null;
    try {
      final json =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return (json['day'] as String, (json['baseline'] as num).toDouble());
    } catch (e) {
      debugPrint(
        '[${DateTime.now().toString().substring(11, 19)}][基线] ===> 读取失败: $e',
      );
      return null;
    }
  }

  /// 保存今日盈亏基线
  static Future<void> saveTodayBaseline(String day, double baseline) async {
    await ensureInit();
    final file = File(localFilePath(_localPath!, todayBaselineFile));
    try {
      await file.writeAsString(jsonEncode({'day': day, 'baseline': baseline}));
      await _syncToCloud(todayBaselineFile);
    } catch (e) {
      debugPrint(
        '[${DateTime.now().toString().substring(11, 19)}][基线] ===> 保存失败: $e',
      );
    }
  }

  static Future<void> recordProfitIfNeeded(
    double totalProfit,
    String sourceCurrency,
  ) async {
    if (!totalProfit.isFinite) return;
    final now = DateTime.now();
    final dayKey = TradingDayUtil.tradingDayKey(now);

    // 转换为 defaultCurrency 存储
    final profitInDefaultCurrency = CurrencyUtil.convertCurrency(
      totalProfit,
      sourceCurrency,
      AppConfig.defaultCurrency,
    );
    if (!profitInDefaultCurrency.isFinite) return;

    var daily = await loadDailyProfitHistory(
      targetCurrency: AppConfig.defaultCurrency,
    );
    var intraday = await loadIntradayProfitHistory(
      targetCurrency: AppConfig.defaultCurrency,
    );
    // 检查是否跨交易日（美东 9:00 日界）：将上一条转存为天级
    if (intraday.isNotEmpty) {
      final last = intraday.last;
      if (TradingDayUtil.tradingDayKey(last.time) != dayKey) {
        debugPrint(
          '[${now.toString().substring(11, 19)}][快照] ===> 跨交易日: 最后一条 ${last.time.toString().substring(0, 19)} → 转存为天级',
        );
        daily.add(
          ProfitSnapshot(time: last.time, totalProfit: last.totalProfit),
        );
        daily.sort((a, b) => a.time.compareTo(b.time));
        daily.removeWhere((s) => now.difference(s.time).inDays > 365);
        await saveDailyProfitHistory(daily);
        intraday.clear();
      }
    }

    // 今日盈亏基线：以美东时间9:00为日界，跨日时更新基线
    final baseline = await loadTodayBaseline();
    if (baseline == null || baseline.$1 != dayKey) {
      debugPrint(
        '[${now.toString().substring(11, 19)}][基线] ===> 跨日更新: $dayKey, 基线 = $profitInDefaultCurrency',
      );
      await saveTodayBaseline(dayKey, profitInDefaultCurrency);
    }

    // 去重：相同值且10分钟内不重复记录
    if (intraday.isNotEmpty) {
      final last = intraday.last;
      if (last.totalProfit == profitInDefaultCurrency &&
          now.difference(last.time).inMinutes < 10) {
        return;
      }
    }

    intraday.add(
      ProfitSnapshot(time: now, totalProfit: profitInDefaultCurrency),
    );
    await saveIntradayProfitHistory(intraday);
    await syncProfitToCloud();
  }
}
