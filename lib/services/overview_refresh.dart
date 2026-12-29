import 'package:flutter/foundation.dart';

enum OverviewInputFailure {
  accessFailed,
  quotesUnavailable,
  cryptoUnavailable,
  revisionChanged,
}

/// Stocks publish their own sample. Only the combined valuation needs both
/// branches and an unchanged entitlement scope.
Future<OverviewInputFailure?> refreshOverviewInputs({
  required Future<bool> Function() refreshStocks,
  required Future<bool> Function() resolveAccess,
  required bool Function() includeCrypto,
  required Future<bool> Function() refreshCrypto,
}) async {
  Future<bool> attempt(Future<bool> Function() operation) async {
    try {
      return await operation();
    } catch (error) {
      debugPrint('[Overview] refresh: ${error.runtimeType}');
      return false;
    }
  }

  Future<({bool included, bool ready})?> refreshScope() async {
    if (!await attempt(resolveAccess)) return null;
    final included = includeCrypto();
    return (
      included: included,
      ready: !included || await attempt(refreshCrypto),
    );
  }

  final (quotes, scope) = await (attempt(refreshStocks), refreshScope()).wait;
  if (!quotes) return OverviewInputFailure.quotesUnavailable;
  if (scope == null) return OverviewInputFailure.accessFailed;
  if (scope.included != includeCrypto()) {
    return OverviewInputFailure.revisionChanged;
  }
  if (!scope.ready) return OverviewInputFailure.cryptoUnavailable;
  return null;
}
