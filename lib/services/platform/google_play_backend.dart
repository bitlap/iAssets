import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';

import 'store_backend.dart';

/// Play 商品使用独立短 ID；客户端购买结果、备份或布尔值不授予权益。
class GooglePlayBackend implements StoreBackend {
  // 直接使用 Android 实现并显式注册，避免给 iOS 引入第二套 StoreKit SDK。
  static final InAppPurchasePlatform _androidBilling = () {
    InAppPurchaseAndroidPlatform.registerPlatform();
    return InAppPurchasePlatform.instance;
  }();
  static const endpoint = String.fromEnvironment('GOOGLE_PLAY_VERIFY_URL');
  static const projectNumber = int.fromEnvironment(
    'GOOGLE_CLOUD_PROJECT_NUMBER',
  );
  static const _integrity = MethodChannel('org.bitlap.assets/play-integrity');
  static const products = {
    'org.bitlap.assets.pro.subscription.monthly': 'iassets_pro_monthly',
    'org.bitlap.assets.pro.subscription.yearly': 'iassets_pro_yearly',
    'org.bitlap.assets.pro.lifetime': 'iassets_pro_lifetime',
  };
  GooglePlayBackend({
    InAppPurchasePlatform? billing,
    http.Client? client,
    String? verifyUrl,
    int? cloudProjectNumber,
    this.integrityToken,
    this.ownedPurchases,
  }) : _billingOverride = billing,
       _client = client ?? http.Client(),
       _url = verifyUrl ?? endpoint,
       _project = cloudProjectNumber ?? projectNumber;
  final int _project;
  final Future<String> Function(String hash)? integrityToken;
  final Future<List<PurchaseDetails>> Function()? ownedPurchases;
  final InAppPurchasePlatform? _billingOverride;
  InAppPurchasePlatform get _billing => _billingOverride ?? _androidBilling;
  final http.Client _client;
  final String _url;
  final Map<String, GooglePlayProductDetails> _plans = {};
  Future<void> Function()? _changed;
  StreamSubscription<List<PurchaseDetails>>? _subscription;
  Completer<String>? _purchase;
  String? _purchasingId;
  Future<void> _events = Future.value();

  @override
  bool get requiresAppleLegacyCheck => false;
  @override
  bool get configured {
    final uri = Uri.tryParse(_url);
    return _project > 0 &&
        uri?.scheme == 'https' &&
        (uri?.host.isNotEmpty ?? false) &&
        uri!.userInfo.isEmpty &&
        uri.fragment.isEmpty;
  }

  @override
  void onChanged(Future<void> Function() callback) {
    _changed = callback;
    if (!configured) return;
    _subscription ??= _billing.purchaseStream.listen(
      (events) {
        _events = _events.then((_) => _handle(events)).catchError((
          Object error,
        ) {
          if (_purchase?.isCompleted == false) _purchase!.complete('error');
        });
      },
      onError: (Object error) {
        if (_purchase?.isCompleted == false) _purchase!.complete('error');
      },
    );
  }

  Future<void> _handle(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      if (!products.containsValue(purchase.productID)) continue;
      if (purchase.status == PurchaseStatus.pending) {
        if (_purchasingId == purchase.productID &&
            _purchase?.isCompleted == false) {
          _purchase!.complete('pending');
        }
        continue;
      }
      if (purchase.status == PurchaseStatus.purchased ||
          purchase.status == PurchaseStatus.restored) {
        // 服务端核实 Google 的已付款状态及有效权益后才确认购买。
        final entitlement = await _verify([purchase]);
        if (entitlement['kind'] == 'free') {
          if (_purchasingId == purchase.productID &&
              _purchase?.isCompleted == false) {
            _purchase!.complete('unavailable');
          }
          if (_changed != null) unawaited(_changed!());
          continue;
        }
        if (_changed != null) unawaited(_changed!());
      }
      if (_purchasingId == purchase.productID &&
          _purchase?.isCompleted == false) {
        _purchase!.complete(switch (purchase.status) {
          PurchaseStatus.canceled => 'cancelled',
          PurchaseStatus.error => 'error',
          _ => 'success',
        });
      }
    }
  }

  Future<Map<String, dynamic>> _verify(List<PurchaseDetails> purchases) async {
    if (!configured) throw PlatformException(code: 'play_not_configured');
    final owned = purchases
        .where(
          (p) =>
              products.containsValue(p.productID) &&
              (p.status == PurchaseStatus.purchased ||
                  p.status == PurchaseStatus.restored),
        )
        .toList();
    if (owned.isEmpty) return {'kind': 'free'};
    final payload = jsonEncode({
      'purchases': [
        for (final p in owned)
          {
            'productId': p.productID,
            'purchaseToken': p.verificationData.serverVerificationData,
          },
      ],
    });
    final hash = sha256.convert(utf8.encode(payload)).toString();
    final integrity =
        await (integrityToken?.call(hash) ??
            _integrity.invokeMethod<String>('request', {
              'project': _project,
              'hash': hash,
            }));
    if (integrity == null) throw PlatformException(code: 'play_verification');
    final response = await _client
        .post(
          Uri.parse(_url),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'payload': payload, 'integrityToken': integrity}),
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw PlatformException(code: 'play_verification');
    }
    final value = (jsonDecode(response.body) as Map).cast<String, dynamic>();
    if (!{'free', 'subscription', 'lifetime'}.contains(value['kind'])) {
      throw const FormatException('Invalid Play entitlement');
    }
    if (value['kind'] == 'subscription') {
      final expiry = DateTime.tryParse(value['expiresAt'] as String? ?? '');
      if (expiry == null || !expiry.isUtc) {
        throw const FormatException('Missing Play expiry');
      }
    }
    return value;
  }

  Future<List<PurchaseDetails>> _owned() async {
    if (ownedPurchases != null) return ownedPurchases!();
    final addition = InAppPurchasePlatformAddition.instance;
    if (addition is! InAppPurchaseAndroidPlatformAddition) {
      throw PlatformException(code: 'play_unavailable');
    }
    final result = await addition.queryPastPurchases();
    if (result.error != null) throw PlatformException(code: 'play_unavailable');
    return result.pastPurchases;
  }

  @override
  Future<Map<String, dynamic>> status(String legacyCutoff) async {
    if (!configured || !await _billing.isAvailable()) {
      throw PlatformException(code: 'play_not_configured');
    }
    final response = await _billing.queryProductDetails(
      products.values.toSet(),
    );
    if (response.error != null) {
      throw PlatformException(code: 'play_unavailable');
    }
    _plans.clear();
    final presentation = <Map<String, Object>>[];
    for (final entry in products.entries) {
      final candidates = response.productDetails
          .whereType<GooglePlayProductDetails>()
          .where((p) => p.id == entry.value)
          .toList();
      // 只接受标准方案与一个日历月免费优惠，不能将优惠价当作续费价。
      GooglePlayProductDetails? selected;
      Map<String, Object>? view;
      for (final p in candidates) {
        if (p.subscriptionIndex == null) {
          selected = p;
          view = {'id': entry.key, 'price': p.price};
          break;
        }
        final offer =
            p.productDetails.subscriptionOfferDetails![p.subscriptionIndex!];
        if (offer.installmentPlanDetails != null) continue;
        final phases = offer.pricingPhases;
        final period = entry.value == 'iassets_pro_monthly' ? 'P1M' : 'P1Y';
        if (phases.isEmpty ||
            phases.last.billingPeriod != period ||
            phases.last.recurrenceMode != RecurrenceMode.infiniteRecurring) {
          continue;
        }
        final trial =
            entry.value == 'iassets_pro_monthly' &&
            phases.length == 2 &&
            phases.first.priceAmountMicros == 0 &&
            phases.first.billingPeriod == 'P1M' &&
            phases.first.billingCycleCount == 1;
        if (!trial && (offer.offerId != null || phases.length != 1)) continue;
        if (selected == null || trial) {
          selected = p;
          view = {
            'id': entry.key,
            'price': phases.last.formattedPrice,
            'amount': phases.last.priceAmountMicros / 1000000,
            'currency': phases.last.priceCurrencyCode,
            if (trial) 'trialPrice': phases.first.formattedPrice,
            if (trial) 'trialMonths': 1,
          };
        }
      }
      if (selected != null && view != null) {
        _plans[entry.key] = selected;
        presentation.add(view);
      }
    }
    final verified = await _verify(await _owned());
    return {
      ...verified,
      'legacyVerified': true,
      'products': presentation,
      'appTransactionEnvironment': 'googlePlay',
    };
  }

  @override
  Future<String> purchase(String productId) async {
    final plan = _plans[productId];
    if (!configured || plan == null || _purchase != null) return 'unavailable';
    final pending = _purchase = Completer<String>();
    _purchasingId = plan.id;
    try {
      final index = plan.subscriptionIndex;
      final started = await _billing.buyNonConsumable(
        purchaseParam: GooglePlayPurchaseParam(
          productDetails: plan,
          offerToken: index == null
              ? null
              : plan
                    .productDetails
                    .subscriptionOfferDetails![index]
                    .offerIdToken,
        ),
      );
      if (!started) return 'unavailable';
      return await pending.future.timeout(
        const Duration(minutes: 5),
        onTimeout: () => 'pending',
      );
    } finally {
      _purchase = null;
      _purchasingId = null;
    }
  }

  @override
  Future<void> restore() async {
    await _verify(await _owned());
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    _client.close();
  }
}
