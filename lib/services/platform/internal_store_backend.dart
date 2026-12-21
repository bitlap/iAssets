import 'package:flutter/services.dart';

import 'store_backend.dart';

/// 独立 Android 内测包的测试权益，不读取或伪造真实商店交易。
/// 即使传错 Dart 参数，正式包的原生包名／flavor 校验也不会通过。
class InternalStoreBackend implements StoreBackend {
  static const channel = MethodChannel('org.bitlap.assets/build-channel');
  @override
  bool get configured => true;
  @override
  bool get requiresAppleLegacyCheck => false;
  @override
  void onChanged(Future<void> Function() callback) {}
  @override
  Future<Map<String, dynamic>> status(String legacyCutoff) async {
    if (await channel.invokeMethod<bool>('internalPro') != true) {
      throw PlatformException(code: 'internal_build_required');
    }
    return {
      'kind': 'internal',
      'legacyVerified': true,
      'products': <Object>[],
      'appTransactionEnvironment': 'internal',
    };
  }

  @override
  Future<String> purchase(String productId) async => 'unavailable';
  @override
  Future<void> restore() async {}
  @override
  void dispose() {}
}
