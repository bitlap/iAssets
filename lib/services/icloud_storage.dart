import '../ai/storage/research_store.dart';
import '../ai/research/research_desk.dart';
import 'research_sync.dart';
import 'serde/replicated_file_store.dart';
import 'serde/sync_account_binding.dart';
import '../models/stock_search_models.dart';
import 'stock_session_profit.dart';
import 'stock_quote_service.dart';
import 'serde/storage_transaction.dart';
import '../utils/stock_calculator.dart';
import '../models/asset_activity.dart';
import '../models/asset_movement.dart';
import '../models/deposit_term.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../config/app_config.dart';
import '../models/stock_model.dart';
import '../models/asset_account.dart';
import '../utils/currency_util.dart';
import 'serde/serde.dart';
import 'serde/reliable_stock_store.dart';
import 'serde/replicated_document.dart';
import 'serde/atomic_document.dart';
import 'serde/closed_position.dart';
import 'serde/stock_snapshot.dart';
import 'serde/sync_request_history.dart';
import 'serde/reliable_asset_store.dart';
import 'serde/storage_file_lock.dart';
import 'serde/reliable_settings_store.dart';
import 'serde/reliable_profit_store.dart';
import 'asset_history.dart';
import 'sample_write_result.dart';
import 'profit_history_fx.dart';
import '../utils/market_hours.dart';
import 'settings_service.dart';
import 'platform/cloud_backend.dart';

/// 共用本地持久化和 CRDT 同步，传输能力按平台分派。
class IcloudStorage {
  static final _cloud = CloudBackend.instance;
  static bool get _nativeCloud => Platform.isIOS || Platform.isAndroid;

  // 记录真实文件同步失败；本地提交仍然成功，UI 不得误报为云端已同步。
  static final Map<String, Object> _cloudWriteErrors = {};
  static Object? get pendingCloudError =>
      SettingsService.cachedSyncEnabled && _cloudWriteErrors.isNotEmpty
      ? _cloudWriteErrors.values.first
      : null;

  static bool get hasPendingStorageWork =>
      StorageTransaction.hasPendingWork ||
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
  static bool _confirmedLocalOnly = false;
  static String? _activeAccount, _pendingAccount;
  static bool get accountChangePending => _pendingAccount != null;
  static Future<SyncAccountBinding> _accountBinding() async {
    final root = await getApplicationSupportDirectory();
    final dir = Directory('${root.path}/iAssetsSync');
    await dir.create(recursive: true);
    return SyncAccountBinding(dir.path);
  }

  static Future<String> _accountIdentity(String cloud) async {
    if (!_nativeCloud) return storageFingerprint(cloud);
    final identity = await _cloud.accountIdentity(cloud);
    if (identity.isEmpty) {
      throw PlatformException(code: 'cloud_unavailable');
    }
    return identity;
  }

  /// 用户确认后才把本机数据与当前账号合并；确认时再次核对账号未变化。
  static Future<void> confirmCurrentAccount() async {
    final expected = _pendingAccount;
    _lastCloudCheck = null;
    await ensureInit();
    if (expected == null || _pendingAccount != expected) {
      throw PlatformException(code: 'cloud_account_changed');
    }
    await (await _accountBinding()).accept(expected);
    _pendingAccount = null;
    _lastCloudCheck = null;
    await retrySync();
  }

  static final assetRevision = ValueNotifier<int>(0);
  static final dataRevision = ValueNotifier<int>(0);

  /// 同一轮初始化串行；云端不可用时后续主动读取可以重新查询。
  static Future<void> ensureInit() async {
    // 先通过事务门读取设置，再建立共享初始化 Future，避免外部初始化等待
    // 导入锁、导入内部又等待该 Future 的循环依赖。
    await SettingsService.getSyncSettings();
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
    _cloudPath = null;
    _confirmedLocalOnly = false;
    _activeAccount = null;
    _pendingAccount = null;
    _localPath ??= (await getApplicationDocumentsDirectory()).path;
    _lastCloudCheck = DateTime.now();
    if (!SettingsService.cachedSyncEnabled) {
      _cloudPath = null;
      _cloudPending = false;
      _lastCloudCheck = null;
      return;
    }
    try {
      final candidate = await _cloud.container();
      if (candidate == null || candidate.isEmpty) {
        throw PlatformException(code: 'cloud_unavailable');
      }
      final identity = await _accountIdentity(candidate);
      if (!await (await _accountBinding()).checkOrBind(identity)) {
        _pendingAccount = identity;
        throw PlatformException(code: 'cloud_account_changed');
      }
      _activeAccount = identity;
      _pendingAccount = null;
      _cloudPath = candidate;
      await Directory(_cloudPath!).create(recursive: true);
      final status = await _cloud.prepare();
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
      if (error is PlatformException && error.code == 'cloud_not_configured') {
        _confirmedLocalOnly = !await (await _accountBinding()).isBound();
      }
      _cloudWriteErrors['availability'] = error;
    }
  }

  static final _temporaryIdentity = newStorageId();
  static Object? _identityError;
  static Future<String> _deviceIdentity() async {
    try {
      final identity = await _cloud.deviceIdentity();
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
    try {
      await _cloud.writeReplica(name, device, content, _activeAccount);
    } on PlatformException catch (error) {
      await _refreshChangedAccount(error);
      rethrow;
    }
  }

  static Future<String> _readReplica(String name, String leaf) async {
    final account = _activeAccount;
    if (account == null || _pendingAccount != null) {
      throw PlatformException(code: 'cloud_account_changed');
    }
    try {
      return await _cloud.readReplica(name, leaf, account);
    } on PlatformException catch (error) {
      await _refreshChangedAccount(error);
      rethrow;
    }
  }

  static Future<void> _refreshChangedAccount(PlatformException error) async {
    if (error.code != 'cloud_account_changed') return;
    _lastCloudCheck = null;
    await ensureInit();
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

  static AssetHistory? _portfolioStore;

  static Future<AssetHistory> _portfolio() async {
    await ensureInit();
    if (_cloudPending &&
        !await File('$_localPath/$portfolioStateFile').exists()) {
      throw PlatformException(code: 'cloud_pending');
    }
    final history = _portfolioStore ??= AssetHistory(
      _localPath!,
      deviceIdentity: _nativeCloud ? _deviceIdentity : null,
      writeReplica: _nativeCloud ? _publishReplica : null,
      readReplica: _nativeCloud ? _readReplica : null,
      onCloudError: (error) {
        if (error == null) {
          _cloudWriteErrors.remove(portfolioStateFile);
        } else {
          _cloudWriteErrors[portfolioStateFile] = error;
        }
      },
    );
    history.store.cloudDirectory = SettingsService.cachedSyncEnabled
        ? _cloudPath
        : null;
    return history;
  }

  static Future<List<PortfolioDay>> portfolioDays([
    PortfolioDay? observation,
    bool Function()? isCurrent,
    DateTime? startedAt,
  ]) async {
    final portfolio = await _portfolio();
    return observation == null
        ? portfolio.read()
        : portfolio.observe(
            observation,
            isCurrent: isCurrent,
            startedAt: startedAt,
          );
  }

  static Future<List<PortfolioDay>> portfolioDaysForDisplay(
    bool includeCrypto,
  ) async => (await _portfolio()).read(includeCrypto: includeCrypto);

  static bool _samplingCloudReady({required bool includeAssets}) =>
      canSampleCloudSources(
        syncEnabled:
            _nativeCloud &&
            SettingsService.cachedSyncEnabled &&
            !_confirmedLocalOnly,
        available:
            _cloudPath != null &&
            _activeAccount != null &&
            !_cloudWriteErrors.containsKey('availability'),
        pending: _cloudPending || _pendingAccount != null,
        sourceError:
            _cloudWriteErrors.containsKey(stockStateFile) ||
            (includeAssets &&
                (_cloudWriteErrors.containsKey(assetSyncStateFile) ||
                    _cloudWriteErrors.containsKey(settingsSyncStateFile))),
      );

  static bool _awaitingSamplingSource(Object error) =>
      error is PlatformException &&
      const {
        'cloud_pending',
        'cloud_unavailable',
        'cloud_account_changed',
        'cloud_sign_in_required',
      }.contains(error.code);

  static SampleWriteResult classifySampleFailure(Object error) =>
      _awaitingSamplingSource(error)
      ? SampleWriteResult.skippedIncomplete
      : SampleWriteResult.failed;

  static Future<SampleWriteResult> recordPortfolioSample(
    PortfolioDay observation,
    DateTime startedAt, {
    required AssetSnapshot assetSource,
    StockSnapshot? stockSource,
    DateTime? quoteStartedAt,
    bool Function()? isCurrent,
  }) async {
    try {
      await ensureInit();
      return await StorageTransaction.guard(_localPath!, () async {
        final stock = await loadStockSnapshot();
        final assets = await (await _assetStorage()).read();
        if ((stockSource != null &&
                storageFingerprint(stock.revision?.visible) !=
                    storageFingerprint(stockSource.revision?.visible)) ||
            storageFingerprint(assets.revision?.visible) !=
                storageFingerprint(assetSource.revision?.visible)) {
          return SampleWriteResult.skippedIncomplete;
        }
        if (observation.ledgerCoverage != null &&
            PortfolioDay.ledgerScope(assets.assets, stock.stocks) !=
                observation.ledgerCoverage) {
          return SampleWriteResult.skippedIncomplete;
        }
        bool ready() =>
            _samplingCloudReady(includeAssets: true) &&
            isCurrentPortfolioSample(startedAt, DateTime.now()) &&
            (quoteStartedAt == null ||
                isCurrentPortfolioSample(quoteStartedAt, DateTime.now())) &&
            (isCurrent?.call() ?? true);
        if (!ready()) return SampleWriteResult.skippedIncomplete;
        final assetRevision = assets.revision;
        final stockRevision = stock.revision;
        final verified = assetRevision == null || stockRevision == null
            ? observation
            : observation.withLedgerRevision(
                PortfolioDay.ledgerVersion(assetRevision, stockRevision),
              );
        return (await _portfolio()).recordSample(
          verified,
          startedAt: startedAt,
          isCurrent: ready,
        );
      });
    } catch (error) {
      return classifySampleFailure(error);
    }
  }

  static Future<AtomicDocument> _closeBackfillSchedule() async =>
      AtomicDocument(
        (await getApplicationDocumentsDirectory()).path,
        'stock_close_backfill_schedule.json',
      );

  static bool closeBackfillDue(
    Map<String, dynamic>? state,
    DateTime now, {
    required bool hourly,
  }) {
    if (!hourly && state?['day'] == now.toIso8601String().substring(0, 10)) {
      return false;
    }
    final last = state?['attemptAt'];
    final attempted = last is String ? DateTime.tryParse(last) : null;
    return attempted == null ||
        now.difference(attempted) >= const Duration(hours: 1);
  }

  static Future<bool> shouldCheckCloseBackfill(
    DateTime now, {
    required bool hourly,
  }) async {
    final doc = await _closeBackfillSchedule();
    return doc.locked(
      () async => closeBackfillDue(await doc.read(), now, hourly: hourly),
    );
  }

  static Future<bool> claimCloseBackfill(
    DateTime now, {
    required bool hourly,
  }) async {
    final doc = await _closeBackfillSchedule();
    return doc.locked(() async {
      final state = await doc.read();
      if (!closeBackfillDue(state, now, hourly: hourly)) return false;
      await doc.write({...?state, 'attemptAt': now.toUtc().toIso8601String()});
      return true;
    });
  }

  static Future<void> setLastCloseBackfillDay(String day) async {
    final doc = await _closeBackfillSchedule();
    await doc.locked(() async {
      await doc.write({...?await doc.read(), 'day': day});
    });
  }

  static final closeBackfillRevision = ValueNotifier<int>(0);

  static bool get _closeBackfillCloudAvailable =>
      !_nativeCloud ||
      !SettingsService.cachedSyncEnabled ||
      (_cloudPath != null &&
          _activeAccount != null &&
          _pendingAccount == null &&
          !_cloudPending);

  static bool get _closeBackfillReady =>
      _closeBackfillCloudAvailable &&
      _samplingCloudReady(includeAssets: false) &&
      (!SettingsService.cachedSyncEnabled ||
          (!_cloudWriteErrors.containsKey(profitSyncStateFile) &&
              !_cloudWriteErrors.containsKey(portfolioStateFile)));

  static Future<({StockSnapshot stock, String? account, bool syncing})?>
  closeBackfillSource() async {
    await ensureInit();
    if (!_closeBackfillCloudAvailable) return null;
    final stock = await loadStockSnapshot();
    await (await _profits()).synchronize();
    await syncResearch();
    await portfolioDays();
    return _closeBackfillReady
        ? (
            stock: stock,
            account: _activeAccount,
            syncing: SettingsService.cachedSyncEnabled,
          )
        : null;
  }

  static Future<Set<String>> closeBackfillOccupiedDays() async =>
      (await _profits()).occupiedDays();

  static Future<int?> writeCloseBackfills(
    ({StockSnapshot stock, String? account, bool syncing}) source,
    List<ProfitSnapshot> rows,
    DateTime now,
  ) async {
    await ensureInit();
    return StorageTransaction.guard(_localPath!, () async {
      final current = await loadStockSnapshot();
      bool valid() =>
          _closeBackfillReady &&
          source.account == _activeAccount &&
          source.syncing == SettingsService.cachedSyncEnabled;
      if (!valid() ||
          source.stock.closeBackfillKey != current.closeBackfillKey) {
        return null;
      }
      final count = await (await _profits()).insertBackfills(
        rows,
        now: now,
        isCurrent: valid,
      );
      if (count == 0 && !valid()) return null;
      if (count > 0) closeBackfillRevision.value++;
      return count;
    });
  }

  static Future<void> restorePortfolio(List<PortfolioDay> days) async =>
      (await _portfolio()).restore(days);

  static ReliableProfitStore? _profitStore;
  static Future<ReliableProfitStore> _profits() async {
    await ensureInit();
    // 首次迁移必须等下载准备完成；即使本机已有每日文件，云端仍可能有
    // 尚未落地的日内文件或基线，不能提前把它们迁移为空集合。
    if (_cloudPending &&
        !await File('$_localPath/$profitSyncStateFile').exists()) {
      throw PlatformException(code: 'cloud_pending');
    }
    final store = _profitStore ??= ReliableProfitStore(
      _localPath!,
      deviceIdentity: _nativeCloud ? _deviceIdentity : null,
      writeReplica: _nativeCloud ? _publishReplica : null,
      readReplica: _nativeCloud ? _readReplica : null,
      readCloudLegacy: _nativeCloud ? (name) => _readReplica(name, name) : null,
      onCloudError: (error) {
        if (error == null) {
          _cloudWriteErrors.remove(profitSyncStateFile);
        } else {
          _cloudWriteErrors[profitSyncStateFile] = error;
        }
      },
    );
    store.cloudDirectory = SettingsService.cachedSyncEnabled
        ? _cloudPath
        : null;
    return store;
  }

  static Future<T> importAtomically<T>(Future<T> Function() action) =>
      SettingsService.exclusive(() async {
        final directory = (await getApplicationDocumentsDirectory()).path;
        const names = [
          stockStateFile,
          assetSyncStateFile,
          settingsSyncStateFile,
          profitSyncStateFile,
          portfolioStateFile,
          stocksFile,
          recordsFile,
          dividendRecordsFile,
          assetsFile,
          assetStateFile,
          settingsFile,
          dailyProfitFile,
          intradayProfitFile,
          todayBaselineFile,
          ResearchTransfer.pendingFile,
          'backup.bak',
        ];
        try {
          final result = await StorageTransaction.importAtomically(directory, [
            ...names,
            for (final name in [
              stockStateFile,
              assetSyncStateFile,
              settingsSyncStateFile,
              profitSyncStateFile,
              portfolioStateFile,
            ])
              '$name.previous',
          ], action);
          dataRevision.value++;
          return result;
        } catch (_) {
          _stockStore = null;
          _assetStore = null;
          _settingsStore = null;
          _profitStore = null;
          _portfolioStore = null;
          await SettingsService.reload();
          rethrow;
        }
      });

  static Future<void> syncAfterImport({
    bool researchOnly = false,
    bool includeResearch = true,
  }) async {
    if (!SettingsService.cachedSyncEnabled) return;
    try {
      // 正在运行的请求可能在导入前已读过股票；不能用那一轮代替导入后的同步。
      final running = _retrying;
      if (running != null) {
        try {
          await running;
        } catch (_) {
          /* 下一轮重新核对当前状态。 */
        }
      }
      if (researchOnly) {
        await syncResearch();
      } else {
        await retrySync(includeResearch: includeResearch);
      }
      _cloudWriteErrors.remove('import');
    } catch (error) {
      _cloudWriteErrors['import'] = error;
    }
  }

  static Future<Map<String, dynamic>> exportProfitHistory({
    bool portable = false,
  }) async => (await _profits()).exportData(portable: portable);
  static Future<void> importProfitHistory(Map<String, dynamic> data) async =>
      (await _profits()).importData(data);

  static ReliableStockStore? _stockStore;

  static Future<ReliableStockStore> _stocks() async {
    await ensureInit();
    await _guardFirstDownload(stockStateFile, stocksFile);
    final store = _stockStore ??= ReliableStockStore(
      _localPath!,
      deviceIdentity: _nativeCloud ? _deviceIdentity : null,
      writeReplica: _nativeCloud ? _publishReplica : null,
      readReplica: _nativeCloud ? _readReplica : null,
      readCloudLegacy: _nativeCloud ? (name) => _readReplica(name, name) : null,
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
    Map<String, List<DividendRecord>>? dividendRecords, {
    bool Function()? isCurrent,
  }) async {
    await ensureInit();
    await StorageTransaction.guard(_localPath!, () async {
      if (isCurrent?.call() == false) return;
      await commitStocks(stocks, records, dividendRecords);
    });
  }

  static Future<StockSnapshot> commitStocks(
    List<StockModel> stocks,
    Map<String, List<OperationRecord>>? records,
    Map<String, List<DividendRecord>>? dividendRecords, {
    StockSnapshot? base,
    List<ClosedPosition>? closed,
  }) async {
    final saved = await (await _stocks()).save(
      stocks,
      records,
      dividendRecords,
      closed: closed,
      base: base,
    );
    // 旧版本可读取这些镜像，但新版同步以带删除标记的设备副本为准。
    return saved;
  }

  static Future<StockSnapshot> saveOperationRecords(
    Map<String, List<OperationRecord>> records, {
    StockSnapshot? base,
  }) async {
    final saved = await (await _stocks()).save(null, records, null, base: base);
    return saved;
  }

  static Future<StockSnapshot> saveDividendRecords(
    Map<String, List<DividendRecord>> records, {
    StockSnapshot? base,
  }) async {
    final saved = await (await _stocks()).save(null, null, records, base: base);
    return saved;
  }

  static Future<StockSnapshot> loadStockSnapshot() async =>
      (await _stocks()).read();

  static Future<StockSnapshot> fillStockEnglishNames(
    Map<String, String> names,
  ) async => (await _stocks()).fillEnglishNames(names);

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
      final history = snapshot.operations[stock.positionKey] ?? [];
      return history.any((r) => r.changesPosition)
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

  static Timer? _researchDelay;
  static Future<void>? _researchTask;
  static Future<void> configureResearchSync(bool enabled) async {
    await ResearchTransfer.setEnabled(enabled);
    _researchDelay?.cancel();
    if (!enabled) _cloudWriteErrors.remove(ResearchTransfer.cloudFile);
    scheduleResearchSync();
  }

  static void scheduleResearchSync() {
    if (!Platform.isIOS) return;
    _researchDelay?.cancel();
    _researchDelay = Timer(const Duration(seconds: 5), () {
      unawaited(
        syncResearch().catchError((Object error) {
          _cloudWriteErrors[ResearchTransfer.cloudFile] = error;
        }),
      );
    });
  }

  static Future<void> syncResearch() => _researchTask ??= _syncResearch()
      .whenComplete(() => _researchTask = null);

  static Future<void> _syncResearch() async {
    if (!Platform.isIOS ||
        !await SettingsService.getSyncSettings() ||
        !await ResearchTransfer.enabled()) {
      return;
    }
    if (ResearchDesk.shared.working) {
      scheduleResearchSync();
      return;
    }
    await ensureInit();
    final cloud = _cloudPath;
    if (cloud == null || _cloudPending || _pendingAccount != null) return;
    const name = ResearchTransfer.cloudFile;
    final codec = await ResearchTransfer.create();
    if (!SettingsService.cachedSyncEnabled ||
        !await ResearchTransfer.enabled()) {
      return;
    }
    final replica = ReplicatedFileStore(
      _localPath!,
      name,
      cloudDirectory: cloud,
      deviceIdentity: _deviceIdentity,
      writeReplica: _publishReplica,
      readReplica: _readReplica,
      readLegacy: () async => {},
      compatibilityFiles: (_, _) => {},
      validateEntities: (data) {
        if (data.values.any((value) => value is! Map && value != true)) {
          throw const FormatException('Invalid research snapshot');
        }
      },
      onCloudError: (error) {
        if (error == null) {
          _cloudWriteErrors.remove(name);
        } else {
          _cloudWriteErrors[name] = error;
        }
      },
    );
    final changed = await StorageTransaction.guard(_localPath!, () async {
      if (!SettingsService.cachedSyncEnabled ||
          !await ResearchTransfer.enabled()) {
        return false;
      }
      return ResearchSync.reconcile(ResearchTransfer.database, replica, codec);
    });
    if (changed) await ResearchDesk.shared.reloadTransferred();
  }

  static Future<void> retrySync({bool includeResearch = true}) {
    if (_retrying != null) return _retrying!;
    late final Future<void> task;
    task = _retrySync(includeResearch: includeResearch).whenComplete(() {
      if (identical(_retrying, task)) _retrying = null;
    });
    _retrying = task;
    return task;
  }

  static Future<void> _retrySync({required bool includeResearch}) async {
    if (!await SettingsService.getSyncSettings()) return;
    // 整包导入的上次同步错误不能让成功重试永远被旧提示阻挡。
    _cloudWriteErrors.remove('import');
    final attemptedAt = DateTime.now().toUtc();
    await _recordSyncRequest(attemptedAt);
    _stockStore?.resetDeviceIdentity();
    _assetStore?.resetDeviceIdentity();
    _settingsStore?.resetDeviceIdentity();
    _profitStore?.resetDeviceIdentity();
    _portfolioStore?.store.resetDeviceIdentity();
    _lastCloudCheck = null;
    await ensureInit();
    await (await _settingsStorage()).read();
    await (await _stocks()).read();
    await (await _profits()).synchronize();
    if (includeResearch) await syncResearch();
    await portfolioDays();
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
    'profits': await (await _profits()).recoveryArchive(),
  };

  static Future<void> importRecoveryArchive(
    Map<String, dynamic> archive,
  ) async {
    if (archive['profits'] is Map) {
      await (await _profits()).importRecoveryArchive(
        (archive['profits'] as Map).cast<String, dynamic>(),
      );
    }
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
      ('stocks', await (await _stocks()).conflicts(unresolvedOnly: true)),
      ('assets', await (await _assetStorage()).conflicts(unresolvedOnly: true)),
      (
        'settings',
        await (await _settingsStorage()).conflicts(unresolvedOnly: true),
      ),
      (
        'portfolio',
        await (await _portfolio()).store.conflicts(unresolvedOnly: true),
      ),
      ('profits', await (await _profits()).conflicts(unresolvedOnly: true)),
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
      case 'portfolio':
        await (await _portfolio()).store.resolve(id, fingerprint);
      case 'profits':
        await (await _profits()).resolve(id, fingerprint);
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
    if (await (await _portfolio()).store.canRecover()) 'portfolio',
    if (await (await _profits()).canRecover()) 'profits',
    if (await (await _stocks()).canRecover()) 'stocks',
    if (await (await _assetStorage()).canRecover()) 'assets',
    if (await (await _settingsStorage()).canRecover()) 'settings',
  ];

  static Future<void> recoverScope(String scope) async {
    switch (scope) {
      case 'portfolio':
        await (await _portfolio()).store.recover();
      case 'profits':
        await (await _profits()).recover();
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
      deviceIdentity: _nativeCloud ? _deviceIdentity : null,
      writeReplica: _nativeCloud ? _publishReplica : null,
      readReplica: _nativeCloud ? _readReplica : null,
      readCloudLegacy: _nativeCloud ? (name) => _readReplica(name, name) : null,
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

  static Future<List<ProfitSnapshot>> _displayHistory(
    String kind,
    String currency,
  ) async {
    final store = await _profits();
    final snapshots = await store.readHistory(kind);
    final converted = await convertProfitHistory(
      snapshots,
      currency,
      now: DateTime.now(),
      readDays: portfolioDays,
    );
    if (!identical(converted, snapshots)) {
      store.inheritRevision(converted, snapshots);
    }
    return converted;
  }

  static Future<List<ProfitSnapshot>> loadDailyProfitHistory({
    String targetCurrency = AppConfig.defaultCurrency,
  }) => _displayHistory('daily', targetCurrency);

  static Future<void> saveDailyProfitHistory(
    List<ProfitSnapshot> snapshots,
  ) async {
    await (await _profits()).saveHistory('daily', snapshots);
  }

  // 收益快照 - 10分钟粒度（仅当天）
  static Future<List<ProfitSnapshot>> loadIntradayProfitHistory({
    String targetCurrency = AppConfig.defaultCurrency,
  }) async {
    return _displayHistory('intraday', targetCurrency);
  }

  static Future<void> saveIntradayProfitHistory(
    List<ProfitSnapshot> snapshots,
  ) async {
    await (await _profits()).saveHistory('intraday', snapshots);
  }

  // 在当前 isolate 内串行处理资产读取、自动转存及保存。
  static bool _assetBusy = false;
  static final List<void Function()> _assetJobs = [];

  static Future<T> _withAssetLock<T>(Future<T> Function() action) async {
    await ensureInit();
    // 事务门必须在资产操作锁之前，避免导入等待资产、资产又等待导入。
    return StorageTransaction.guard(
      _localPath!,
      () => _withAssetOperationLock(action),
    );
  }

  static Future<T> _withAssetOperationLock<T>(Future<T> Function() action) {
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
      deviceIdentity: _nativeCloud ? _deviceIdentity : null,
      writeReplica: _nativeCloud ? _publishReplica : null,
      readReplica: _nativeCloud ? _readReplica : null,
      readCloudLegacy: _nativeCloud ? (name) => _readReplica(name, name) : null,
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
        assets[index] = deposit;
        final updated = enabled ? _renewDeposits(assets, now) : assets;
        return (await _writeAssets(
          updated,
          beforeRenewal: assets,
          requireSuccess: true,
        )).assets;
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
      beforeRenewal: assets,
      restoredActivity: restoredActivity,
      requireSuccess:
          requireSuccess ||
          updated.any((asset) => asset is TimeDeposit && asset.autoRenew),
    );
  });

  static Future<List<AssetBase>> recordAssetMovement(AssetMovement movement) =>
      _withAssetLock(() async {
        final store = await _assetStorage();
        final base = await store.read();
        final now = DateTime.now();
        final result = movement.apply(base.assets, time: now);
        final committed = await store.save(
          AssetSnapshot(result.replaceIn(base.assets), [
            ...base.activity,
            result.activity(movement, now, base.categoryNames),
          ], base.categoryNames),
          base: base,
        );
        _assetBases[committed.assets] = committed;
        assetRevision.value++;
        return committed.assets;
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

  /// Forecasting must never create category change records.
  static Future<List<AssetActivity>> forecastActivity() =>
      _withAssetLock(_readActivity);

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

  static Future<List<DepositTerm>> loadDepositTerms() async {
    final assets = await loadAssets();
    return DepositTerm.collect(assets, assetSnapshotFor(assets)!.activity);
  }

  // Use the activity journal's independent per-ID conflict and backup support.
  // Recording a receipt must never change any asset balance.
  static Future<void> recordInterest(
    DepositTerm term,
    double amount,
    DateTime date,
    bool capitalized,
  ) => _withAssetLock(() async {
    final store = await _assetStorage();
    final snapshot = await store.read();
    final current = DepositTerm.collect(
      snapshot.assets,
      snapshot.activity,
    ).where((t) => t.id == term.id).firstOrNull;
    if (current == null ||
        storageFingerprint(current.deposit.toJson()) !=
            storageFingerprint(term.deposit.toJson()) ||
        storageFingerprint(current.receipt?.toJson()) !=
            storageFingerprint(term.receipt?.toJson())) {
      throw StateError('Deposit period changed');
    }
    final receipt = current.record(amount, date, capitalized, DateTime.now());
    await store.save(
      AssetSnapshot(snapshot.assets, [
        for (final row in snapshot.activity)
          if (row.id != receipt.id) row,
        receipt,
      ], snapshot.categoryNames),
      base: snapshot,
    );
    assetRevision.value++;
  });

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
    List<AssetBase>? beforeRenewal,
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
            beforeRenewal ?? assets,
            beforeCategoryNames: previousNames,
            afterCategoryNames: categoryNames,
          ),
        ];
    // An imported or newly entered overdue deposit may renew immediately.
    // Preserve that interval as well as the new balance in the same commit.
    final journal = [...activity];
    if (beforeRenewal != null) {
      final changed = [
        for (var i = 0; i < assets.length; i++)
          if (!identical(beforeRenewal[i], assets[i])) i,
      ];
      if (changed.isNotEmpty) {
        final ids = activity.map((a) => a.id).toSet();
        for (final row in AssetActivity.changes(
          [for (final i in changed) beforeRenewal[i]],
          [for (final i in changed) assets[i]],
          beforeCategoryNames: categoryNames,
          afterCategoryNames: categoryNames,
        )) {
          if (ids.add(row.id)) journal.add(row);
        }
      }
    }
    // 余额与操作记录一起原子保存，也覆盖清空全部资产的情况。
    // 提交成功后，旧格式文件仅作为兼容镜像写入。
    final committed = await (await _assetStorage()).save(
      AssetSnapshot(assets, journal, categoryNames),
      base: base,
    );
    _assetBases[committed.assets] = committed;
    assetRevision.value++;
    return committed;
  }

  /// 上传本机盈亏修改并合并远端曲线与基线。
  static Future<void> syncProfitToCloud() async =>
      (await _profits()).synchronize();

  /// 今日盈亏基线（默认币种）；保留每个交易日，旧设备不会覆盖新交易日。
  static Future<(String, double)?> loadTodayBaseline() async =>
      (await _profits()).readBaseline();

  static Future<void> saveTodayBaseline(String day, double baseline) async =>
      (await _profits()).saveBaseline(day, baseline);

  static Future<TodayProfitSeries> loadTodayProfit() async =>
      (await _profits()).today();

  static Future<TodayProfitSeries> loadLocalTodayProfit({
    DateTime? now,
    StockSnapshot? stocks,
  }) async => (await _profits()).localToday(
    now: now,
    stocks: stocks ?? await loadStockSnapshot(),
  );

  static Future<TodayProfitSeries> clearLocalTodayProfit(
    String day,
    double baseline, {
    DateTime? at,
  }) async => (await _profits()).clearLocalToday(
    day,
    baseline,
    at: at,
    stocks: await loadStockSnapshot(),
  );

  static Future<TodayProfitSeries> resetTodayProfit(
    String day,
    double profitInUsd, {
    required double expectedBaseline,
  }) async => (await _profits()).record(
    profitInUsd,
    reset: (day: day, baseline: expectedBaseline),
  );

  static Future<TodayProfitSeries> removeTodayPoint(
    ProfitSnapshot point,
    double baseline, {
    bool localDay = false,
    DateTime? at,
  }) async => (await _profits()).removePoint(
    point,
    baseline,
    localDay: localDay,
    stocks: localDay ? await loadStockSnapshot() : null,
    at: at,
  );

  static Future<SampleWriteResult> recordProfitIfNeeded(
    double totalProfit,
    String sourceCurrency, {
    Map<String, StockQuote?>? sessionQuotes,
    StockQuoteService? quoteService,
    List<StockModel>? valuationStocks,
    bool Function()? isCurrent,
    StockSnapshot? stockSource,
    double? holdingProfit,
    double? holdingDividends,
    bool finalClose = false,
    DateTime? startedAt,
    bool localDay = false,
    DateTime Function()? clock,
  }) async {
    if (!totalProfit.isFinite) return SampleWriteResult.skippedIncomplete;
    SessionProfit? session;
    var awaitingClose = false;
    if (localDay && sessionQuotes != null && stockSource != null) {
      // Never hold the storage transaction while fetching a closed security.
      try {
        session = await StockSessionProfit.calculate(
          ledger: stockSource,
          stocks: valuationStocks ?? stockSource.stocks,
          quotes: sessionQuotes,
          service: quoteService ?? StockQuoteService(),
          now: startedAt ?? clock?.call() ?? DateTime.now(),
        );
      } on Exception {
        if (!finalClose) return SampleWriteResult.skippedIncomplete;
        awaitingClose = true;
      }
    }
    double? inUsd(double? value) {
      if (value == null || !value.isFinite) return null;
      final converted = CurrencyUtil.convertCurrency(
        value,
        sourceCurrency,
        AppConfig.defaultCurrency,
      );
      return converted.isFinite ? converted : null;
    }

    final amount = inUsd(totalProfit);
    final holding = inUsd(holdingProfit);
    final dividends = inUsd(holdingDividends);
    if (amount == null ||
        (holdingProfit != null && holding == null) ||
        (holdingDividends != null && dividends == null)) {
      return SampleWriteResult.skippedIncomplete;
    }
    try {
      await ensureInit();
      return await StorageTransaction.guard(_localPath!, () async {
        if (isCurrent?.call() == false ||
            (session != null && !MarketHours.matches(session.schedule))) {
          return SampleWriteResult.skippedIncomplete;
        }
        if (stockSource != null || finalClose) {
          // Recheck the sampled stock ledger after network calls and iCloud merges.
          final live = await loadStockSnapshot();
          if ((stockSource != null &&
                  storageFingerprint(live.revision?.visible) !=
                      storageFingerprint(stockSource.revision?.visible)) ||
              (finalClose &&
                  !live.hasConfirmedFinalClose(
                    clock?.call() ?? DateTime.now(),
                  ))) {
            return SampleWriteResult.skippedIncomplete;
          }
        }
        if (!_samplingCloudReady(includeAssets: false)) {
          return SampleWriteResult.skippedIncomplete;
        }
        var outcome = SampleWriteResult.skippedIncomplete;
        await (await _profits()).record(
          amount,
          session: session,
          awaitingClose: awaitingClose,
          startedAt: startedAt,
          localDay: localDay,
          clock: clock,
          holdingProfit: holding,
          holdingDividends: dividends,
          finalClose: finalClose,
          lastCloseAt: stockSource?.closed.fold<DateTime?>(
            null,
            (last, p) =>
                last == null || p.sale.date.isAfter(last) ? p.sale.date : last,
          ),
          onResult: (result) => outcome = result,
          isCurrent: () =>
              _samplingCloudReady(includeAssets: false) &&
              (isCurrent?.call() ?? true),
        );
        return outcome;
      });
    } catch (error) {
      return classifySampleFailure(error);
    }
  }
}
