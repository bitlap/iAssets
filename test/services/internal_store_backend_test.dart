import 'package:assets/services/platform/internal_store_backend.dart';
import 'package:assets/services/pro_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(
    () =>
        messenger.setMockMethodCallHandler(InternalStoreBackend.channel, null),
  );

  test(
    'attested internal build has test Pro with no purchase or Apple cutoff',
    () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(InternalStoreBackend.channel, (
        call,
      ) async {
        calls.add(call.method);
        return true;
      });
      final pro = ProService(store: InternalStoreBackend());
      addTearDown(pro.dispose);
      await pro.initialize();
      expect(pro.isPro, isTrue);
      expect(pro.kind, 'internal');
      expect(pro.access.canAddStock(999), isTrue);
      expect(pro.canPurchase, isFalse);
      expect(pro.products, isEmpty);
      expect(await pro.purchase(ProService.lifetime), 'unavailable');
      await pro.restore();
      expect(calls.every((name) => name == 'internalPro'), isTrue);
      expect(pro.kind, 'internal');
    },
  );

  test('native store or release build cannot receive internal Pro', () async {
    messenger.setMockMethodCallHandler(
      InternalStoreBackend.channel,
      (_) async => false,
    );
    final pro = ProService(store: InternalStoreBackend());
    addTearDown(pro.dispose);
    await pro.initialize();
    expect(pro.isPro, isFalse);
    expect(pro.canPurchase, isFalse);
    expect(pro.error, isNotNull);
  });

  test(
    'an internal status from the Apple bridge never grants test access',
    () async {
      messenger.setMockMethodCallHandler(
        ProService.channel,
        (_) async => {
          'kind': 'internal',
          'legacyVerified': true,
          'products': <Object>[],
        },
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(ProService.channel, null),
      );
      final pro = ProService(legacyCutoffDate: '2026-11-09T16:00:00Z');
      addTearDown(pro.dispose);
      await pro.refresh();
      expect(pro.isInternal, isFalse);
      expect(pro.isPro, isFalse);
    },
  );
}
