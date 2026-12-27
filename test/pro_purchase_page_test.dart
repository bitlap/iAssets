import 'dart:async';

import 'package:flutter/services.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/pro_service.dart';
import 'package:assets/widgets/pro/pro_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late ProService service;
  late Map<String, Object?> status;
  late List<String> purchased;
  var disposed = false;
  final purchaseButton = find.byKey(const ValueKey('pro-purchase'));

  setUp(() {
    disposed = false;
    L10n.applyLanguage(L10n.langEn);
    service = ProService(legacyCutoffDate: '2026-11-01T00:00:00Z');
    purchased = [];
    status = {
      'kind': 'free',
      'legacyVerified': true,
      'products': [
        {'id': ProService.monthly, 'price': r'US$1.99'},
        {'id': ProService.yearly, 'price': r'US$19.99'},
        {'id': ProService.lifetime, 'price': r'US$39.99'},
      ],
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ProService.channel, (call) async {
          if (call.method == 'status') return status;
          if (call.method == 'purchase') {
            purchased.add((call.arguments as Map)['id'] as String);
            return 'cancelled';
          }
          return null;
        });
  });

  tearDown(() {
    if (!disposed) service.dispose();
    L10n.applyLanguage(L10n.langZh);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ProService.channel, null);
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: ProPage(service: service)));
    await tester.pumpAndSettle();
  }

  testWidgets('模拟器免内购时不展示套餐、恢复或订阅管理', (tester) async {
    status = {'kind': 'simulator', 'appTransactionEnvironment': 'simulator'};
    await open(tester);
    expect(find.text(L10n.t('proActive')), findsOneWidget);
    expect(find.text(L10n.t('proContinue')), findsOneWidget);
    expect(find.text(L10n.t('proAllUnlocked')), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('proRestoreShort')), findsNothing);
    expect(find.text(L10n.t('proManage')), findsNothing);
    await tester.tap(purchaseButton);
    await tester.pumpAndSettle();
    expect(purchased, isEmpty);
    expect(find.byType(ProPage), findsNothing);
  });

  for (final succeeds in [false, true]) {
    testWidgets('恢复购买结束才提示结果，失败不提示成功且2秒关闭：$succeeds', (tester) async {
      final pending = Completer<void>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ProService.channel, (call) async {
            if (call.method == 'restore') {
              await pending.future;
              status['kind'] = 'lifetime';
            }
            return call.method == 'status' ? status : null;
          });
      await open(tester);
      await tester.tap(find.text(L10n.t('proRestoreShort')).first);
      await tester.pump(const Duration(milliseconds: 300));
      expect(service.busy, isTrue);
      expect(find.text(L10n.t('proPurchaseSuccess')), findsNothing);
      expect(find.text(L10n.t('proVerificationError')), findsNothing);
      if (succeeds) {
        pending.complete();
      } else {
        pending.completeError(PlatformException(code: 'storekit'));
      }
      await tester.pumpAndSettle();
      expect(service.busy, isFalse);
      expect(service.isPro, succeeds);
      expect(
        find.text(
          L10n.t(succeeds ? 'proPurchaseSuccess' : 'proVerificationError'),
        ),
        findsOneWidget,
      );
      if (!succeeds) {
        expect(find.text(L10n.t('proPurchaseSuccess')), findsNothing);
      }
      await tester.pump(const Duration(seconds: 2));
      expect(
        find.text(
          L10n.t(succeeds ? 'proPurchaseSuccess' : 'proVerificationError'),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('default yearly CTA purchases the displayed yearly product', (
    tester,
  ) async {
    await open(tester);
    final bar = find.ancestor(
      of: purchaseButton,
      matching: find.byType(SafeArea),
    );
    expect(
      find.descendant(of: bar, matching: find.textContaining(r'US$19.99')),
      findsOneWidget,
    );
    await tester.tap(purchaseButton);
    await tester.pumpAndSettle();
    expect(purchased, [ProService.yearly]);
    expect(service.isPro, isFalse);
  });

  for (final id in [ProService.monthly, ProService.lifetime]) {
    testWidgets('selecting $id changes the product actually purchased', (
      tester,
    ) async {
      await open(tester);
      final plan = find.byKey(ValueKey('pro-plan-$id'));
      await tester.scrollUntilVisible(plan, 250);
      await tester.tap(plan);
      await tester.pumpAndSettle();
      await tester.tap(purchaseButton);
      await tester.pumpAndSettle();
      expect(purchased, [id]);
    });
  }

  testWidgets('missing selected store product disables checkout', (
    tester,
  ) async {
    status['products'] = [
      {'id': ProService.monthly, 'price': r'US$1.99'},
    ];
    await open(tester);
    expect(tester.widget<FilledButton>(purchaseButton).onPressed, isNull);
    expect(purchased, isEmpty);
    final monthly = find.byKey(
      const ValueKey('pro-plan-${ProService.monthly}'),
    );
    await tester.scrollUntilVisible(monthly, 250);
    await tester.tap(monthly);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(purchaseButton).onPressed, isNotNull);
  });

  testWidgets(
    'unverified acquisition disables checkout despite available products',
    (tester) async {
      status['legacyVerified'] = false;
      await open(tester);
      expect(tester.widget<FilledButton>(purchaseButton).onPressed, isNull);
      expect(purchased, isEmpty);
    },
  );

  testWidgets(
    'TestFlight restore explains why paid-app ownership is unavailable',
    (tester) async {
      status['appTransactionEnvironment'] = 'testing';
      await open(tester);
      await tester.scrollUntilVisible(
        find.text(L10n.t('proLegacyTestingHint')),
        250,
      );
      expect(find.text(L10n.t('proLegacyTestingHint')), findsOneWidget);
      final restore = find.text(L10n.t('proRestoreShort')).hitTestable().first;
      await tester.scrollUntilVisible(restore, 120);
      await tester.tap(restore);
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('proNoPurchasesTesting')), findsOneWidget);
      expect(service.isPro, isFalse);
    },
  );

  for (final confirm in [false, true]) {
    testWidgets('subscription to lifetime requires confirmation: $confirm', (
      tester,
    ) async {
      status['kind'] = 'subscription';
      status['expiresAt'] = DateTime.now()
          .add(const Duration(days: 1))
          .toIso8601String();
      await open(tester);
      final upgrade = find.text(L10n.t('proUpgradeLifetime'));
      await tester.scrollUntilVisible(upgrade.hitTestable(), 250);
      await tester.tap(upgrade);
      await tester.pumpAndSettle();
      await tester.tap(purchaseButton);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(purchased, isEmpty);
      final dialog = find.byType(Dialog);
      await tester.tap(
        find.descendant(
          of: dialog,
          matching: find.text(L10n.t(confirm ? 'proContinue' : 'btnCancel')),
        ),
      );
      await tester.pumpAndSettle();
      expect(purchased, confirm ? [ProService.lifetime] : isEmpty);
      await tester.pumpWidget(const SizedBox());
      service.dispose();
      disposed = true;
    });
  }
}
