import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/analysis/analysis_page.dart';
import 'package:assets/widgets/pro/pro_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';
import 'support/pro_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final width in [390.0, 1024.0]) {
    testWidgets('Forecast access reacts to purchase and expiry at $width', (
      tester,
    ) async {
      final dir = (await tester.runAsync(initializeTestStorage))!;
      addTearDown(() => dir.deleteSync(recursive: true));
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 870);
      addTearDown(tester.view.reset);
      await setTestPro(enabled: false);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnalysisPage(
              active: true,
              currency: 'USD',
              currencyInHeader: true,
              onCurrencyChanged: (_) {},
              onRegister: (_, _) {},
              stocks: const [],
              operations: const {},
              dividends: const {},
              loadTerms: () async => [],
              stockRecordsReady: true,
              dashboard: (
                load: () async => const (<Never>[], <Never>[], <Never>[]),
                stockValue: 0,
                cryptoUsd: 0,
                includeCrypto: false,
                ready: true,
                loading: false,
                sampling: false,
                demo: false,
                historyRevision: 0,
                loadHistory: () async => [],
                refresh: () async => true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('assetForecast')));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('forecastMin')), findsNothing);
      final gate = find.text(L10n.t('proView'));
      expect(gate, findsOneWidget);
      await tester.tap(gate);
      await tester.pumpAndSettle();
      expect(find.byType(ProPage), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(gate, findsOneWidget);
      await setTestPro();
      await tester.pumpAndSettle();
      expect(gate, findsNothing);
      for (final key in [
        'forecastUnavailable',
        'forecastMin',
        'forecastCashMin',
        'forecastTestMin',
      ]) {
        expect(find.text(L10n.t(key)), findsOneWidget);
      }
      await setTestPro(enabled: false);
      await tester.pumpAndSettle();
      expect(gate, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
