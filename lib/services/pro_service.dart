import 'dart:async';

import 'package:flutter/foundation.dart';

import 'dart:io';

import 'platform/store_backend.dart';
import 'platform/google_play_backend.dart';
import 'platform/internal_store_backend.dart';
import 'platform/platform_services.dart';

import '../models/asset_account.dart';
import '../config/free_plan.dart';

/// 数量限制仅约束新增操作，不会截断已有记录。
class ProAccess {
  final bool isPro;
  const ProAccess({this.isPro = false});
  static const freeLimit = freePortfolioLimit;

  bool canAddStock(int count) => isPro || count < freeLimit;

  bool canAddAsset(
    Iterable<AssetBase> assets,
    AssetType type, {
    String? categoryId,
  }) {
    if (isPro) return true;
    final category = categoryId ?? type.name;
    final categories = assets.map((asset) => asset.categoryKey).toSet();
    return (categories.contains(category) || categories.length < freeLimit) &&
        assets.where((asset) => asset.categoryKey == category).length <
            freeLimit;
  }
}

class ProRequiredException implements Exception {
  const ProRequiredException();
}

class ProProduct {
  final String id;
  final String price;
  final String? trialPrice;
  final num? amount;
  final String? currency;
  const ProProduct(
    this.id,
    this.price, {
    this.trialPrice,
    this.amount,
    this.currency,
  });

  int? savingsAgainst(ProProduct? month) {
    final annual = amount;
    final monthly = month?.amount;
    if (id != ProService.yearly ||
        month?.id != ProService.monthly ||
        currency == null ||
        currency != month?.currency ||
        annual == null ||
        monthly == null ||
        !annual.isFinite ||
        !monthly.isFinite ||
        annual <= 0 ||
        monthly <= 0 ||
        annual >= monthly * 12) {
      return null;
    }
    final percent = (100 * (1 - annual / (12 * monthly))).floor();
    return percent > 0 ? percent : null;
  }

  bool get hasMonthlyTrial => id == ProService.monthly && trialPrice != null;
}

class ProService extends ChangeNotifier {
  static final instance = ProService();
  static const channel = AppleStoreBackend.channel;
  static const monthly = 'org.bitlap.assets.pro.subscription.monthly';
  static const yearly = 'org.bitlap.assets.pro.subscription.yearly';
  static const lifetime = 'org.bitlap.assets.pro.lifetime';
  static const productIds = [monthly, yearly, lifetime];
  // 此 UTC 时间戳固定为首次启用付费机制的上线时间，后续不得调整。
  static const legacyCutoff = String.fromEnvironment('PRO_LEGACY_CUTOFF');
  static const privacyUrl = String.fromEnvironment(
    'PRO_PRIVACY_URL',
    defaultValue: 'https://bitlap.org/iAssets/privacy/',
  );

  ProService({
    this.legacyCutoffDate = legacyCutoff,
    this.privacyPolicyUrl = privacyUrl,
    DateTime Function()? clock,
    StoreBackend? store,
  }) : _now = clock ?? DateTime.now,
       _store =
           store ??
           (PlatformServices.isInternal
               ? InternalStoreBackend()
               : Platform.isAndroid
               ? GooglePlayBackend()
               : AppleStoreBackend());
  final StoreBackend _store;
  final String legacyCutoffDate;
  final String privacyPolicyUrl;
  final DateTime Function() _now;
  String _kind = 'free';
  DateTime? _expiresAt;
  Timer? _expiryTimer;
  Future<void>? _refreshing;
  bool loading = true;
  bool? willAutoRenew;
  DateTime? get expiresAt => _expiresAt;
  bool busy = false;
  bool legacyVerified = false;
  String appTransactionEnvironment = 'unknown';
  String? error;
  List<ProProduct> products = const [];

  bool get configured =>
      _store.configured &&
      (!_store.requiresAppleLegacyCheck ||
          DateTime.tryParse(legacyCutoffDate)?.isUtc == true);
  bool get isInternal => _store is InternalStoreBackend;
  bool get isSimulatorPro =>
      kDebugMode &&
      _store is AppleStoreBackend &&
      _kind == 'simulator' &&
      appTransactionEnvironment == 'simulator';
  bool get isPro =>
      isSimulatorPro ||
      (isInternal && _kind == 'internal') ||
      _kind == 'legacy' ||
      _kind == 'lifetime' ||
      (_kind == 'subscription' && (_expiresAt?.isAfter(_now()) ?? false));
  bool get portfolioAccessKnown =>
      isPro || (!loading && error == null && legacyVerified);
  String get kind => isPro ? _kind : 'free';
  bool get hasSubscription => _expiresAt?.isAfter(_now()) ?? false;
  bool get isStoreTesting => appTransactionEnvironment == 'testing';
  ProAccess get access => ProAccess(isPro: isPro);
  bool get canPurchase =>
      !isInternal &&
      !isSimulatorPro &&
      configured &&
      legacyVerified &&
      error == null &&
      kind != 'legacy' &&
      kind != 'lifetime' &&
      !busy &&
      Uri.tryParse(privacyPolicyUrl)?.scheme == 'https' &&
      (Uri.tryParse(privacyPolicyUrl)?.host.isNotEmpty ?? false);

  Future<void> initialize() async {
    _store.onChanged(() async {
      // 购买可能在进行中的权益快照请求取值之后才完成。
      if (_refreshing != null) await _refreshing;
      await refresh();
    });
    await refresh();
  }

  /// Startup and resume refreshes can still be running when a feature opens.
  /// A provisional free state must not trigger a purchase prompt.
  Future<void> resolveAccess() async {
    if (isPro) return;
    final pending = _refreshing;
    if (pending != null) {
      await pending;
    } else if (!portfolioAccessKnown) {
      await refresh();
    }
  }

  Future<void> refresh() {
    if (_refreshing != null) return _refreshing!;
    final future = _load();
    _refreshing = future;
    return future.whenComplete(() => _refreshing = null);
  }

  Future<void> _load() async {
    try {
      final value = await _store
          .status(legacyCutoffDate)
          .timeout(const Duration(seconds: 20));
      _kind = value['kind'] as String? ?? 'free';
      _expiresAt = DateTime.tryParse(value['expiresAt'] as String? ?? '');
      willAutoRenew = value['willAutoRenew'] as bool?;
      // 兼容桥接字段：Android 表示商店查询完成，不代表 Apple 老用户资格。
      legacyVerified = value['legacyVerified'] == true;
      appTransactionEnvironment =
          value['appTransactionEnvironment'] as String? ?? 'unknown';
      products = [
        for (final raw in value['products'] as List? ?? const [])
          if (raw is Map &&
              productIds.contains(raw['id']) &&
              raw['price'] is String)
            ProProduct(
              raw['id'] as String,
              raw['price'] as String,
              amount: raw['amount'] is num ? raw['amount'] as num : null,
              currency: raw['currency'] is String
                  ? raw['currency'] as String
                  : null,
              trialPrice:
                  raw['trialMonths'] == 1 &&
                      raw['trialPrice'] is String &&
                      (raw['trialPrice'] as String).isNotEmpty
                  ? raw['trialPrice'] as String
                  : null,
            ),
      ];
      error = null;
      _expiryTimer?.cancel();
      if (_expiresAt != null && _expiresAt!.isAfter(_now())) {
        _expiryTimer = Timer(_expiresAt!.difference(_now()), () {
          notifyListeners();
          unawaited(refresh());
        });
      }
    } catch (_) {
      // 当前会话中已验证的权益仅保留到其到期时间。
      // 不沿用旧价格或试用资格，避免把失效的试用继续显示为可购买。
      products = const [];
      willAutoRenew = null;
      error = 'proVerificationError';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  void requirePro() {
    if (!isPro) throw const ProRequiredException();
  }

  Future<String> purchase(String productId) async {
    if (!productIds.contains(productId) || !canPurchase) return 'unavailable';
    busy = true;
    error = null;
    notifyListeners();
    try {
      // 恢复连接后先刷新权益，避免已有付费用户重复购买。
      await refresh();
      if (kind == 'legacy' ||
          kind == 'lifetime' ||
          (kind == 'subscription' && productId != lifetime)) {
        return 'owned';
      }
      if (!legacyVerified || error != null) return 'unavailable';
      return await _store.purchase(productId);
    } catch (_) {
      error = 'proPurchaseError';
      return 'error';
    } finally {
      await refresh();
      busy = false;
      notifyListeners();
    }
  }

  Future<void> restore() async {
    if (busy || isSimulatorPro) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _store.restore();
      await refresh();
    } catch (_) {
      // 恢复失败也不能沿用旧价格和试用资格；有效的已验证权益继续保留。
      products = const [];
      willAutoRenew = null;
      error = 'proVerificationError';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    _store.dispose();
    super.dispose();
  }
}
