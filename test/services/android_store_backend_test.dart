import 'dart:async';
import 'dart:convert';

import 'package:assets/services/platform/google_play_backend.dart';
import 'package:assets/services/pro_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';

class Billing extends InAppPurchasePlatform {
  final events = StreamController<List<PurchaseDetails>>.broadcast();
  List<ProductDetails> details = [];
  @override
  Stream<List<PurchaseDetails>> get purchaseStream => events.stream;
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<ProductDetailsResponse> queryProductDetails(
    Set<String> identifiers,
  ) async => ProductDetailsResponse(productDetails: details, notFoundIDs: []);
  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    events.add([purchase(purchaseParam.productDetails.id)]);
    return true;
  }
}

PurchaseDetails purchase(
  String id, {
  PurchaseStatus status = PurchaseStatus.purchased,
}) => PurchaseDetails(
  productID: id,
  verificationData: PurchaseVerificationData(
    localVerificationData: 'untrusted-client-data',
    serverVerificationData: 'test-purchase-token',
    source: 'google_play',
  ),
  transactionDate: '0',
  status: status,
);

List<GooglePlayProductDetails> monthly({bool trial = true}) =>
    GooglePlayProductDetails.fromProductDetails(
      ProductDetailsWrapper(
        description: 'Pro',
        name: 'Pro',
        productId: 'iassets_pro_monthly',
        productType: ProductType.subs,
        title: 'Pro',
        subscriptionOfferDetails: [
          SubscriptionOfferDetailsWrapper(
            basePlanId: 'monthly',
            offerId: trial ? 'one-month-trial' : null,
            offerTags: [],
            offerIdToken: 'store-offer-token',
            pricingPhases: [
              if (trial)
                const PricingPhaseWrapper(
                  billingCycleCount: 1,
                  billingPeriod: 'P1M',
                  formattedPrice: '¥0',
                  priceAmountMicros: 0,
                  priceCurrencyCode: 'JPY',
                  recurrenceMode: RecurrenceMode.finiteRecurring,
                ),
              const PricingPhaseWrapper(
                billingCycleCount: 0,
                billingPeriod: 'P1M',
                formattedPrice: '¥300',
                priceAmountMicros: 300000000,
                priceCurrencyCode: 'JPY',
                recurrenceMode: RecurrenceMode.infiniteRecurring,
              ),
            ],
          ),
        ],
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Google trial displays actual renewal price rather than the zero price',
    () async {
      final billing = Billing()..details = monthly();
      final backend = GooglePlayBackend(
        billing: billing,
        verifyUrl: 'https://verify.example/verify',
        cloudProjectNumber: 123,
        ownedPurchases: () async => [],
        client: MockClient((_) async => http.Response('', 500)),
      );
      final service = ProService(store: backend);
      addTearDown(service.dispose);
      addTearDown(billing.events.close);
      await service.initialize();
      expect(service.configured, isTrue);
      expect(service.canPurchase, isTrue);
      expect(service.products.single.price, '¥300');
      expect(service.products.single.trialPrice, '¥0');
      expect(service.isPro, isFalse);
    },
  );

  test('client purchase alone never unlocks; payload is bound to Integrity and backend', () async {
    final billing = Billing()..details = monthly(trial: false);
    var accepted = false;
    var owned = <PurchaseDetails>[];
    String? hash;
    final backend = GooglePlayBackend(
      billing: billing,
      verifyUrl: 'https://verify.example/verify',
      cloudProjectNumber: 123,
      ownedPurchases: () async => owned,
      integrityToken: (value) async {
        hash = value;
        return 'test-integrity';
      },
      client: MockClient((request) async {
        final body = jsonDecode(request.body);
        expect(body['integrityToken'], 'test-integrity');
        expect(
          hash,
          sha256.convert(utf8.encode(body['payload'] as String)).toString(),
        );
        if (!accepted) return http.Response('', 503);
        return http.Response(
          jsonEncode({
            'kind': 'subscription',
            'expiresAt': DateTime.now()
                .toUtc()
                .add(const Duration(days: 3))
                .toIso8601String(),
            'willAutoRenew': true,
          }),
          200,
        );
      }),
    );
    final service = ProService(store: backend);
    addTearDown(service.dispose);
    addTearDown(billing.events.close);
    await service.initialize();
    owned = [purchase('iassets_pro_monthly')];
    await service.refresh();
    expect(service.isPro, isFalse);
    expect(service.canPurchase, isFalse);
    expect(service.error, isNotNull);
    accepted = true;
    await service.restore();
    expect(service.isPro, isTrue);
    expect(service.willAutoRenew, isTrue);
    owned = [purchase('iassets_pro_monthly', status: PurchaseStatus.pending)];
    await service.refresh();
    expect(service.isPro, isFalse);
  });

  test('missing production configuration disables Google purchase without Apple cutoff', () async {
    final billing = Billing();
    addTearDown(billing.events.close);
    final service = ProService(store: GooglePlayBackend(billing: billing));
    addTearDown(service.dispose);
    await service.initialize();
    expect(service.configured, isFalse);
    expect(service.canPurchase, isFalse);
    expect(service.products, isEmpty);
  });
}
