import 'dart:async';

import 'serde/storage_transaction.dart';
import '../utils/market_hours.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../l10n/l10n.dart';
import '../models/dividend_announcement.dart';
import 'icloud_storage.dart';
import 'serde/replicated_document.dart' show storageFingerprint;

/// 设置服务 - 文件 JSON 存储，与股票/资产同样的持久化方式
class SettingsService {
  static const String _retiredKeepStockKey = 'keep_stock_after_close';
  static const String keyDefaultCurrency = 'default_currency';
  static const String keySortColumn = 'sort_column';
  static const String keySortAscending = 'sort_ascending';
  static const String keySyncSettings = 'sync_settings';
  static const String keyDefaultFeeType = 'default_fee_type';
  static const String keyDefaultFeeValue = 'default_fee_value';
  static const String keyAssetSortColumn = 'asset_sort_column';
  static const String keyAssetSortAscending = 'asset_sort_ascending';
  static const String keyAssetSectionOrder = 'asset_section_order';
  static const String keyAssetCategories = 'asset_categories';
  static const String keyPreferredLanguage = 'preferred_language';
  static const String keyThemeMode = 'theme_mode';
  static const String keyRedUpGreenDown = 'red_up_green_down';

  static const String feeTypePercentage = 'percentage';
  static const String feeTypeFixed = 'fixed';

  /// 语言偏好可选值
  static const String languageSystem = 'system';
  static const String languageZh = 'zh';
  static const String languageZhHant = 'zh_Hant';
  static const String languageEn = 'en';

  /// 主题偏好可选值
  static const String themeSystem = 'system';
  static const String themeLight = 'light';
  static const String themeDark = 'dark';

  static bool get cachedSyncEnabled =>
      _cache?[keySyncSettings] as bool? ?? !Platform.isAndroid;

  static Map<String, dynamic>? _cache;
  static Map<String, dynamic>? _persisted;
  static Future<void> _writes = Future.value();
  static int _pendingWrites = 0, _generation = 0;
  static bool get hasPendingWrites => _pendingWrites != 0;
  static int get syncGeneration => _generation;
  static final _exclusiveKey = Object();
  static bool get _exclusive => Zone.current[_exclusiveKey] == true;
  static Future<void> flushWrites() => _exclusive ? Future.value() : _writes;

  /// 将整包导入排进设置写队列；事务内写入可重入，外部写入等待完整导入结束。
  static Future<T> exclusive<T>(Future<T> Function() action) {
    if (_exclusive) return action();
    final before = _writes;
    final future = () async {
      await before;
      return runZoned(action, zoneValues: {_exclusiveKey: true});
    }();
    _writes = future.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return future;
  }

  /// 已同步文档不再反写；读取期间有本机提交时丢弃过时的缓存发布。
  static bool acceptSynchronized(
    Map<String, dynamic> data, {
    required int generation,
  }) {
    if (hasPendingWrites || generation != _generation) return false;
    _cache = _copy(data)..remove(_retiredKeepStockKey);
    _persisted = _copy(_cache!);
    MarketHours.apply(_persisted!);
    dividendEstimatesRevision.value++;
    return true;
  }

  static Map<String, dynamic> _copy(Map<String, dynamic> value) =>
      (jsonDecode(jsonEncode(value)) as Map).cast<String, dynamic>();
  static Map<String, dynamic> _withPending(
    Map<String, dynamic> committed,
    Map<String, dynamic> submitted,
    Map<String, dynamic> pending,
  ) {
    final result = {...committed};
    for (final key in {...submitted.keys, ...pending.keys}) {
      if (submitted.containsKey(key) == pending.containsKey(key) &&
          storageFingerprint(submitted[key]) ==
              storageFingerprint(pending[key])) {
        continue;
      }
      if (pending.containsKey(key)) {
        result[key] = pending[key];
      } else {
        result.remove(key);
      }
    }
    return result;
  }

  static String? _path;

  static Future<String> _getPath() async {
    if (_path == null) {
      final dir = await getApplicationDocumentsDirectory();
      _path = dir.path;
    }
    return _path!;
  }

  static Future<Map<String, dynamic>> _load() async {
    // 已加载的设置继续使用内存快照；有事务工作时才排队，导入不会暴露中间值。
    if (_cache != null && !StorageTransaction.hasPendingWork) return _cache!;
    final path = await _getPath();
    return StorageTransaction.guard(path, _loadUnlocked);
  }

  static Future<Map<String, dynamic>> _loadUnlocked() async {
    if (_cache != null) return _cache!;
    final path = await _getPath();
    final file = File('$path/settings.json');
    if (await file.exists()) {
      try {
        _cache = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        if (_cache!.containsKey(_retiredKeepStockKey)) {
          _cache!.remove(_retiredKeepStockKey);
          // 旧版字段只清理兼容文件；加载期间不触发依赖 SettingsService 的同步初始化。
          final pending = File('$path/settings.json.migration.tmp');
          await pending.writeAsString(jsonEncode(_cache), flush: true);
          await pending.rename(file.path);
        }
        _persisted = _copy(_cache!);
        MarketHours.apply(_persisted!);
        return _cache!;
      } catch (e) {
        debugPrint('[SettingsService] ===> 读取设置失败: $e');
      }
    }
    _cache = {};
    _persisted = {};
    MarketHours.apply({});
    return _cache!;
  }

  static Future<void> _save({bool requireSuccess = true}) {
    if (_cache == null) return Future.value();
    final desired = _copy(_cache!);
    final previous = _copy(_persisted ?? {});
    final before = _exclusive ? Future<void>.value() : _writes;
    _pendingWrites++;
    final future = () async {
      await before;
      try {
        final committed = await IcloudStorage.pushSettingsToCloud(
          desired,
          previous: previous,
        );
        // 发布合并结果，同时保留稍后排队的本机修改，不能把远端配置从旧缓存改回。
        final pending = _copy(_cache ?? desired);
        _generation++;
        _persisted = _copy(committed);
        _cache = _withPending(committed, desired, pending);
        MarketHours.apply(committed);
      } catch (error) {
        _cache = null;
        if (requireSuccess) rethrow;
      } finally {
        _pendingWrites--;
      }
    }();
    if (!_exclusive) _writes = future.catchError((Object _) {});
    return future;
  }

  static Future<void> setMarketHours(String zone, Hours hours) async {
    if (!MarketHours.valid(hours) || !MarketHours.presets.containsKey(zone)) {
      throw ArgumentError.value(hours);
    }
    final settings = await _load();
    settings[MarketHours.key(zone)] = [hours.open, hours.close];
    await _save();
  }

  /// 强制重载文件（iCloud 同步后调用）
  static Future<void> reload() async {
    await flushWrites();
    _cache = null;
    await _load();
  }

  /// 读取保存的默认货币
  static Future<String?> getDefaultCurrency() async {
    final settings = await _load();
    return settings[keyDefaultCurrency] as String?;
  }

  /// 保存默认货币
  static Future<void> setDefaultCurrency(String currency) async {
    final settings = await _load();
    settings[keyDefaultCurrency] = currency;
    await _save();
  }

  /// 读取股票排序列，默认 'holdings'
  static Future<String> getSortColumn() async {
    final settings = await _load();
    // 旧版备份或同步设置中的盈亏排序回退到持仓，不改写原始备份。
    return settings[keySortColumn] == 'name' ? 'name' : 'holdings';
  }

  /// 保存股票排序列
  static Future<void> setSortColumn(String column) async {
    final settings = await _load();
    settings[keySortColumn] = column;
    await _save();
  }

  /// 读取股票排序方向，默认 false（降序）
  static Future<bool> getSortAscending() async {
    final settings = await _load();
    return settings[keySortAscending] as bool? ?? false;
  }

  /// 保存股票排序方向
  static Future<void> setSortAscending(bool ascending) async {
    final settings = await _load();
    settings[keySortAscending] = ascending;
    await _save();
  }

  /// 读取资产排序列，null = 手动
  static Future<String?> getAssetSortColumn() async {
    final settings = await _load();
    return settings[keyAssetSortColumn] as String?;
  }

  /// 保存资产排序列
  static Future<void> setAssetSortColumn(String? column) async {
    final settings = await _load();
    if (column != null) {
      settings[keyAssetSortColumn] = column;
    } else {
      settings.remove(keyAssetSortColumn);
    }
    await _save();
  }

  /// 读取资产排序方向，默认 false（降序）
  static Future<bool> getAssetSortAscending() async {
    final settings = await _load();
    return settings[keyAssetSortAscending] as bool? ?? false;
  }

  /// 保存资产排序方向
  static Future<void> setAssetSortAscending(bool ascending) async {
    final settings = await _load();
    settings[keyAssetSortAscending] = ascending;
    await _save();
  }

  static Future<Map<String, String>> walletPreferences() async {
    final data = (await _load())['walletDisplay'];
    return data is Map
        ? {
            for (final entry in data.entries)
              if (entry.key is String &&
                  entry.value is String &&
                  !const {'banks', 'brokerage', 'other'}.contains(entry.key))
                entry.key as String: entry.value as String,
          }
        : {};
  }

  static Future<void> saveWalletPreferences(Map<String, String> values) async {
    (await _load())['walletDisplay'] = Map<String, String>.of(values);
    await _save();
  }

  /// 读取资产分类顺序，默认 [cash, timeDeposit, wealthProduct]
  static Future<List<String>> getAssetSectionOrder() async {
    final settings = await _load();
    final list = settings[keyAssetSectionOrder] as List<dynamic>?;
    if (list != null && list.isNotEmpty) {
      return list.cast<String>();
    }
    return ['cash', 'timeDeposit', 'wealthProduct'];
  }

  /// 保存资产分类顺序
  static Future<void> setAssetSectionOrder(List<String> order) async {
    final settings = await _load();
    settings[keyAssetSectionOrder] = order;
    await _save();
  }

  static Future<List<Map<String, dynamic>>> getAssetCategories() async {
    final settings = await _load();
    final raw = settings[keyAssetCategories];
    if (raw is! List) return [];
    return [
      for (final entry in raw)
        if (entry is Map) Map<String, dynamic>.from(entry),
    ];
  }

  static Future<void> setAssetCategories(
    List<Map<String, dynamic>> categories,
  ) async {
    final settings = await _load();
    final previous = Map<String, dynamic>.from(settings);
    try {
      settings[keyAssetCategories] = categories;
      await _save(requireSuccess: true);
    } catch (_) {
      _cache = previous;
      rethrow;
    }
  }

  /// 读取默认手续费类型
  static Future<String> getDefaultFeeType() async {
    final settings = await _load();
    return settings[keyDefaultFeeType] as String? ?? feeTypeFixed;
  }

  /// 保存默认手续费类型
  static Future<void> setDefaultFeeType(String type) async {
    final settings = await _load();
    settings[keyDefaultFeeType] = type;
    await _save();
  }

  /// 读取默认手续费值
  static Future<double> getDefaultFeeValue() async {
    final settings = await _load();
    return (settings[keyDefaultFeeValue] as num?)?.toDouble() ?? 0.0;
  }

  /// 保存默认手续费值
  static Future<void> setDefaultFeeValue(double value) async {
    final settings = await _load();
    settings[keyDefaultFeeValue] = value;
    await _save();
  }

  /// 读取同步开关
  static Future<bool> getSyncSettings() async {
    final settings = await _load();
    return settings[keySyncSettings] as bool? ?? !Platform.isAndroid;
  }

  /// 保存同步开关
  static Future<void> setSyncSettings(bool value) async {
    final settings = await _load();
    settings[keySyncSettings] = value;
    await _save();
  }

  /// 读取首选语言，默认 'system'（跟随系统）
  static Future<String> getPreferredLanguage() async {
    final settings = await _load();
    return L10n.normalizePreference(settings[keyPreferredLanguage] as String?);
  }

  /// 保存首选语言
  static Future<void> setPreferredLanguage(String language) async {
    final settings = await _load();
    settings[keyPreferredLanguage] = language;
    await _save();
  }

  /// 读取主题偏好，默认跟随系统。
  static Future<String> getThemeMode() async {
    final settings = await _load();
    final value = settings[keyThemeMode] as String?;
    return switch (value) {
      themeLight => themeLight,
      themeDark => themeDark,
      _ => themeSystem,
    };
  }

  /// 保存主题偏好。
  static Future<void> setThemeMode(String themeMode) async {
    final settings = await _load();
    settings[keyThemeMode] = themeMode;
    await _save();
  }

  /// 首次启动按地区初始化；已有用户选择始终优先。
  static Future<bool> getRedUpGreenDown({Locale? deviceLocale}) async {
    final settings = await _load();
    final saved = settings[keyRedUpGreenDown] as bool?;
    if (saved != null) return saved;
    final initial = defaultRedUpGreenDown(
      deviceLocale ?? PlatformDispatcher.instance.locale,
    );
    try {
      await IcloudStorage.loadSettings();
      final synced = _cache?[keyRedUpGreenDown];
      if (synced is bool) return synced;
    } catch (_) {
      // 读取损坏或首次下载未完成时可以显示地区默认值，但不能写回覆盖旧配置。
      return initial;
    }
    (_cache ??= {})[keyRedUpGreenDown] = initial;
    await _save();
    return initial;
  }

  /// 大中华区、日本和韩国使用红涨；其他地区（包括英语市场）使用绿涨。
  static bool defaultRedUpGreenDown(Locale locale) {
    const redUpRegions = {'CN', 'HK', 'MO', 'TW', 'JP', 'KR'};
    final region = locale.countryCode?.toUpperCase();
    if (region != null && region.isNotEmpty) {
      return redUpRegions.contains(region);
    }
    return locale.languageCode == 'zh' ||
        locale.languageCode == 'ja' ||
        locale.languageCode == 'ko';
  }

  /// 保存涨跌配色偏好。
  static Future<void> setRedUpGreenDown(bool value) async {
    final settings = await _load();
    settings[keyRedUpGreenDown] = value;
    await _save();
  }

  /// 获取完整设置 Map
  static Future<Map<String, dynamic>> getAll() async {
    return _copy(await _load());
  }

  static final dividendEstimatesRevision = ValueNotifier<int>(0);

  /// 随设置导出及同步，公告缓存不混入用户的实际股息记录。
  static Future<Map<String, DividendEstimateOverride>>
  getDividendEstimates() async {
    final raw = (await _load())['dividend_estimates'];
    final result = <String, DividendEstimateOverride>{};
    if (raw is Map) {
      for (final entry in raw.entries) {
        try {
          result[entry.key as String] = DividendEstimateOverride.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
        } catch (_) {
          /* 导入的无效估算不能参与金额计算。 */
        }
      }
    }
    return result;
  }

  static Future<void> setDividendEstimate(
    String id,
    DividendEstimateOverride value, {
    String? previousId,
  }) async {
    if (!value.isValid) {
      throw const FormatException('Invalid dividend estimate');
    }
    final settings = await _load();
    final before = settings['dividend_estimates'];
    final next = {...?before as Map?};
    // 只有派息日的旧公告补齐除息日后迁移旧键，恢复时不能让旧值再次生效。
    if (previousId != null) next.remove(previousId);
    if (value.isEmpty) {
      next.remove(id);
    } else {
      next[id] = value.toJson();
    }
    settings['dividend_estimates'] = next;
    try {
      await _save(requireSuccess: true);
    } catch (_) {
      settings['dividend_estimates'] = before;
      rethrow;
    }
    dividendEstimatesRevision.value++;
  }

  /// 用 Map 批量更新设置
  static Future<void> applyAll(Map<String, dynamic> data) async {
    final settings = await _load();
    settings.addAll(data);
    settings.remove(_retiredKeepStockKey);
    await _save();
    if (data.containsKey('dividend_estimates')) {
      dividendEstimatesRevision.value++;
    }
  }
}
