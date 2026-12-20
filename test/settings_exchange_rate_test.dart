import 'dart:convert';
import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/exchange_rate_service.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/exchange_rate_notice.dart';
import 'package:assets/widgets/settings_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final saved = DateTime.now().subtract(const Duration(hours: 2));
  late Directory dir;
  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('iassets-fx-display-');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('org.bitlap.assets/icloud'),
      (_) async => null,
    );
    ExchangeRateService();
    await Future<void>.delayed(Duration.zero);
    L10n.applyLanguage(L10n.langZh);
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  testWidgets('缺失或过期仅提醒受影响的估值，设置展开时同步更新汇率和请求时间', (tester) async {
    final service = ExchangeRateService();
    expect(ExchangeRateService.requiresExchangeRate('GBp', 'GBP'), isFalse);
    expect(ExchangeRateService.requiresExchangeRate('USD', 'USD'), isFalse);
    expect(ExchangeRateService.requiresExchangeRate('USD', 'CNY'), isTrue);
    Future<void> notice(bool usesRates, bool incomplete) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExchangeRateNotice(
            usesExchangeRates: usesRates,
            incomplete: incomplete,
          ),
        ),
      ),
    );
    await notice(false, false);
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
    await notice(false, true);
    expect(find.text(L10n.t('exchangeRateIncomplete')), findsOneWidget);
    await notice(true, true);
    expect(find.textContaining(L10n.t('exchangeRateMissing')), findsOneWidget);
    expect(
      find.textContaining(L10n.t('exchangeRateIncomplete')),
      findsOneWidget,
    );
    File('${dir.path}/exchange_rates.json').writeAsStringSync(
      jsonEncode({
        'USD': 1,
        'CNY': 7,
        '_savedAt': saved.millisecondsSinceEpoch,
        '_sourceUpdatedAt': saved
            .subtract(const Duration(days: 3))
            .millisecondsSinceEpoch,
      }),
    );
    await notice(true, false);
    expect(find.text('汇率已过期'), findsOneWidget);
    expect(find.textContaining(formatRefreshTime(saved)), findsNothing);
    await notice(false, false);
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          currentCurrency: 'CNY',
          onCurrencyChanged: (_) {},
          onSortChanged: (_) {},
          onSortDirectionChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byType(ExchangeRateUpdate),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('CNY'));
    final old = find.text('汇率已过期 · ${formatRefreshTime(saved)}');
    expect(old, findsOneWidget);
    expect(tester.getTopLeft(old).dx, tester.getTopLeft(find.text('CNY')).dx);
    await tester.tap(find.text('CNY'));
    await tester.pumpAndSettle();
    expect(old, findsOneWidget);
    expect(find.text('¥ 7.00'), findsNWidgets(2));
    await tester.runAsync(
      () => http.runWithClient(
        () => service.fetchRates(),
        () => MockClient(
          (_) async => http.Response('{"rates":{"CNY":7.2}}', 200),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(old, findsNothing);
    expect(find.text('¥ 7.20'), findsNWidgets(2));
    expect(
      find.text('汇率更新于 ${formatRefreshTime(service.lastUpdatedAt!)}'),
      findsOneWidget,
    );
    await notice(true, false);
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets('设置汇率有效缓存和请求显示同一时间，缺失不显示时间，窄屏大字可换行 $brightness', (
      tester,
    ) async {
      AppColors.applyBrightness(brightness);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final state in ExchangeRateFreshness.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(3)),
                child: ExchangeRateUpdate(freshness: state, requestedAt: saved),
              ),
            ),
          ),
        );
        final missing = state == ExchangeRateFreshness.missing;
        final warn = missing || state == ExchangeRateFreshness.stale;
        final label = tester.widget<Text>(find.byType(Text));
        expect(
          label.style?.color,
          warn ? AppColors.warningText : AppColors.grey500,
        );
        expect(label.data!.contains(formatRefreshTime(saved)), !missing);
        if (!warn) expect(label.data, startsWith('汇率更新于 '));
        expect(tester.takeException(), isNull);
      }
    });
  }
}
