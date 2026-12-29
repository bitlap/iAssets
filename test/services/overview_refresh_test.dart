import 'dart:async';

import 'package:assets/services/overview_refresh.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('权益查询失败不取消已启动的股票采样', () async {
    final pending = Completer<bool>();
    var started = false;
    var crypto = false;
    final result = refreshOverviewInputs(
      refreshStocks: () {
        started = true;
        return pending.future;
      },
      resolveAccess: () async => false,
      includeCrypto: () => true,
      refreshCrypto: () async => crypto = true,
    );
    await Future<void>.delayed(Duration.zero);
    expect(started, isTrue);
    pending.complete(true);
    expect(await result, OverviewInputFailure.accessFailed);
    expect(crypto, isFalse);
  });
  test('未启用加密货币时不查询交易所', () async {
    var called = false;
    expect(
      await refreshOverviewInputs(
        refreshStocks: () async => true,
        resolveAccess: () async => true,
        includeCrypto: () => false,
        refreshCrypto: () async => called = true,
      ),
      isNull,
    );
    expect(called, isFalse);
  });
  test('股票采样期间权益范围变化，跳过总览', () async {
    final stock = Completer<bool>();
    var enabled = true;
    final cryptoDone = Completer<void>();
    final result = refreshOverviewInputs(
      refreshStocks: () => stock.future,
      resolveAccess: () async => true,
      includeCrypto: () => enabled,
      refreshCrypto: () async {
        cryptoDone.complete();
        return true;
      },
    );
    await cryptoDone.future;
    enabled = false;
    stock.complete(true);
    expect(await result, OverviewInputFailure.revisionChanged);
  });
  test('加密货币异常只影响总览，等待股票完成', () async {
    final stock = Completer<bool>();
    var finished = false;
    final result = refreshOverviewInputs(
      refreshStocks: () => stock.future,
      resolveAccess: () async => true,
      includeCrypto: () => true,
      refreshCrypto: () async => throw TimeoutException('test'),
    ).whenComplete(() => finished = true);
    await Future<void>.delayed(Duration.zero);
    expect(finished, isFalse);
    stock.complete(true);
    expect(await result, OverviewInputFailure.cryptoUnavailable);
  });
}
