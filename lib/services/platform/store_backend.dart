import 'package:flutter/services.dart';

abstract class StoreBackend {
  bool get requiresAppleLegacyCheck;
  bool get configured;
  void onChanged(Future<void> Function() callback);
  Future<Map<String, dynamic>> status(String legacyCutoff);
  Future<String> purchase(String productId);
  Future<void> restore();
  void dispose();
}

class AppleStoreBackend implements StoreBackend {
  static const channel = MethodChannel('org.bitlap.assets/pro');
  @override
  bool get requiresAppleLegacyCheck => true;
  @override
  bool get configured => true;
  @override
  void onChanged(Future<void> Function() callback) {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') await callback();
    });
  }

  @override
  Future<Map<String, dynamic>> status(String legacyCutoff) async =>
      await channel.invokeMapMethod<String, dynamic>('status', {
        'legacyCutoff': legacyCutoff,
        'refreshProducts': true,
      }) ??
      (throw const FormatException('Missing status'));
  @override
  Future<String> purchase(String productId) async =>
      await channel.invokeMethod<String>('purchase', {'id': productId}) ??
      'unavailable';
  @override
  Future<void> restore() => channel.invokeMethod<void>('restore');
  @override
  void dispose() {}
}
