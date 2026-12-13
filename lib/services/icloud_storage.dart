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

  static String? _cloudPath;
  static String? _localPath;

  /// 初始化（获取本地 / iCloud 路径）
  static Future<void> ensureInit() async {
    if (_localPath != null) return;

    // 本地路径
    final localDir = await getApplicationDocumentsDirectory();
    _localPath = localDir.path;

    // 尝试获取 iCloud 路径（后台 isolate 无 MethodChannel，静默跳过）
    try {
      final cloudPath = await _channel.invokeMethod<String>('getContainerUrl');
      if (cloudPath != null && cloudPath.isNotEmpty) {
        final dir = Directory(cloudPath);
        if (!await dir.exists()) await dir.create(recursive: true);
        _cloudPath = cloudPath;
      }
    } catch (e) {
      debugPrint(
        '[${DateTime.now().toString().substring(11, 19)}][iCloud] ===> 获取 iCloud 路径失败: $e，使用本地 fallback',
      );
    }
  }

  /// 保存股票和记录到本地
  static Future<void> saveStocks(
    List<StockModel> stocks,
    Map<String, List<OperationRecord>>? records,
    Map<String, List<DividendRecord>>? dividendRecords,
  ) async {
    await ensureInit();
    await writeJson(
      _localPath!,
      stocksFile,
      stocksToJson(stocks),
      requireSuccess: true,
    );
    if (records != null) {
      await writeJson(
        _localPath!,
        recordsFile,
        recordsToJson(records),
        requireSuccess: true,
      );
    }
    if (dividendRecords != null) {
      await writeJson(
        _localPath!,
        dividendRecordsFile,
        dividendRecordsToJson(dividendRecords),
        requireSuccess: true,
      );
    }
    await _syncToCloud(stocksFile);
    if (records != null) {
      await _syncToCloud(recordsFile);
    }
    if (dividendRecords != null) {
      await _syncToCloud(dividendRecordsFile);
    }
  }

  /// 操作记录是持仓计算的权威来源，校正必须原子落盘成功后才更新页面。
  static Future<void> saveOperationRecords(
    Map<String, List<OperationRecord>> records,
  ) async {
    await ensureInit();
    await writeJson(
      _localPath!,
      recordsFile,
      recordsToJson(records),
      requireSuccess: true,
    );
    await _syncToCloud(recordsFile);
  }

  /// 实际股息记录原子落盘后才更新分析页，写入失败时保留原记录。
  static Future<void> saveDividendRecords(
    Map<String, List<DividendRecord>> records,
  ) async {
    await ensureInit();
    await writeJson(
      _localPath!,
      dividendRecordsFile,
      dividendRecordsToJson(records),
      requireSuccess: true,
    );
    await _syncToCloud(dividendRecordsFile);
  }

  /// 从本地加载股票和记录
  static Future<
    (
      List<StockModel> stocks,
      Map<String, List<OperationRecord>> records,
      Map<String, List<DividendRecord>> dividendRecords,
    )
  >
  loadStocks() async {
    await ensureInit();
    // 先尝试从 iCloud 拉取更新
    await _syncFromCloud(stocksFile);
    await _syncFromCloud(recordsFile);
    await _syncFromCloud(dividendRecordsFile);
    // 再读本地（此时已包含 iCloud 最新数据）
    final stocks = stocksFromJson(await readJson(_localPath!, stocksFile));
    final records = recordsFromJson(await readJson(_localPath!, recordsFile));
    final dividendRecords = dividendRecordsFromJson(
      await readJson(_localPath!, dividendRecordsFile),
    );
    // 含校正的记录优先于股票缓存，资产总览及备份读取也得到一致结果。
    final corrected = stocks.map((stock) {
      final history = records[stock.symbol] ?? [];
      return history.any((r) => r.isAdjustment)
          ? StockCalculator.recalculateFromRecords(stock, history)
          : stock;
    }).toList();
    return (corrected, records, dividendRecords);
  }

  /// 保存设置到本地 + 同步 iCloud
  static Future<void> pushSettingsToCloud(Map<String, dynamic> settings) async {
    await ensureInit();
    final localFile = File(localFilePath(_localPath!, settingsFile));
    await localFile.writeAsString(jsonEncode(settings));
    await _syncToCloud(settingsFile);
  }

  /// 加载设置（拉取 iCloud 更新后读本地）
  static Future<Map<String, dynamic>> pullSettingsFromCloud() async {
    await ensureInit();
    await _syncFromCloud(settingsFile);
    final local = File(localFilePath(_localPath!, settingsFile));
    if (!await local.exists()) {
      debugPrint(
        '[${DateTime.now().toString().substring(11, 19)}][本地] ===> 设置文件不存在: $settingsFile',
      );
      return {};
    }
    try {
      return jsonDecode(await local.readAsString()) as Map<String, dynamic>;
    } catch (e) {
      debugPrint(
        '[${DateTime.now().toString().substring(11, 19)}][本地] ===> 设置读取失败: $e',
      );
      return {};
    }
  }

  /// 从 iCloud 拉取设置到本地文件，并刷新 SettingsService 缓存
  static Future<void> loadSettings() async {
    final enabled = await SettingsService.getSyncSettings();
    if (!enabled) return;
    final cloud = await pullSettingsFromCloud();
    if (cloud.isEmpty) return;
    await SettingsService.applyAll(cloud);
  }

  /// 将当前设置同步到本地文件 + iCloud
  static Future<void> saveSettings() async {
    final enabled = await SettingsService.getSyncSettings();
    if (!enabled) return;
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
      try {
        completion.complete(await action());
      } catch (error, stack) {
        completion.completeError(error, stack);
      } finally {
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

  static Future<List<Map<String, dynamic>>> _readAssetState() async {
    final file = File(localFilePath(_localPath!, assetStateFile));
    if (!await file.exists()) return [];
    // 状态文件损坏时必须报错，避免静默清空已有操作记录。
    final state = (jsonDecode(await file.readAsString()) as List)
        .cast<Map<String, dynamic>>();
    if (state.length != 1 ||
        state.single['version'] != 1 ||
        state.single['activity'] is! List ||
        state.single['assets'] is! List) {
      throw const FormatException('Invalid asset state');
    }
    return state;
  }

  static Future<List<AssetBase>> _readAssets() async {
    await ensureInit();
    await _syncFromCloud(assetStateFile);
    await _syncFromCloud(assetsFile);
    final state = await _readAssetState();
    if (state.isEmpty) {
      // 升级时以旧资产作为起点，不补造历史操作记录。
      return assetsFromJson(await readJson(_localPath!, assetsFile));
    }
    final current = assetsFromJson(
      (state.single['assets'] as List).cast<Map<String, dynamic>>(),
    );
    final legacy = File(localFilePath(_localPath!, assetsFile));
    final canonical = File(localFilePath(_localPath!, assetStateFile));
    if (await legacy.exists() &&
        (await legacy.lastModified()).isAfter(await canonical.lastModified())) {
      // 旧设备仍写入 assets.json；合并较新的有效快照时，
      // 保留已有操作记录，并记录资产变化。
      List<AssetBase>? updated;
      try {
        updated = assetsFromJson(
          (jsonDecode(await legacy.readAsString()) as List)
              .cast<Map<String, dynamic>>(),
        );
      } catch (_) {
        // 兼容文件损坏时保留主状态文件，不覆盖有效数据。
      }
      if (updated != null &&
          jsonEncode(assetsToJson(updated)) !=
              jsonEncode(assetsToJson(current))) {
        final records = (state.single['activity'] as List).map(
          (r) => AssetActivity.fromJson((r as Map).cast<String, dynamic>()),
        );
        await writeJson(_localPath!, assetStateFile, [
          {
            ...state.single,
            'version': 1,
            'assets': assetsToJson(updated),
            'activity': [
              ...records,
              ...AssetActivity.changes(current, updated),
            ].map((r) => r.toJson()).toList(),
          },
        ], requireSuccess: true);
        await _syncToCloud(assetStateFile);
        return updated;
      }
    }
    return current;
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
      await _writeAssets(updated, requireSuccess: true);
    }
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
        await _writeAssets(updated, requireSuccess: true);
        return updated;
      });

  /// [requireSuccess] requires an atomic local save; cloud sync remains best effort.
  static Future<void> saveAssets(
    List<AssetBase> assets, {
    bool requireSuccess = false,
    List<AssetActivity>? restoredActivity,
  }) => _withAssetLock(() async {
    final updated = _renewDeposits(assets, DateTime.now());
    await _writeAssets(
      updated,
      restoredActivity: restoredActivity,
      requireSuccess:
          requireSuccess ||
          updated.any((asset) => asset is TimeDeposit && asset.autoRenew),
    );
  });

  static Future<List<AssetActivity>> _readActivity() async {
    await ensureInit();
    await _syncFromCloud(assetStateFile);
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

  static Future<void> _writeAssets(
    List<AssetBase> assets, {
    required bool requireSuccess,
    List<AssetActivity>? restoredActivity,
  }) async {
    final previous = await _readAssets();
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
    await writeJson(_localPath!, assetStateFile, [
      {
        'version': 1,
        'assets': assetsToJson(assets),
        'categoryNames': categoryNames,
        'activity': activity.map((record) => record.toJson()).toList(),
      },
    ], requireSuccess: true);
    try {
      await writeJson(
        _localPath!,
        assetsFile,
        assetsToJson(assets),
        requireSuccess: true,
      );
      await _syncToCloud(assetStateFile);
      await _syncToCloud(assetsFile);
    } catch (error) {
      debugPrint(
        'Asset mirror/cloud sync deferred after atomic local save: $error',
      );
    }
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
