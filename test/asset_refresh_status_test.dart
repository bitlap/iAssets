import 'dart:async';
import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/widgets/asset/assets_page.dart';
import 'package:assets/widgets/common/portfolio_panes.dart';
import 'package:assets/widgets/common/portfolio_summary_content.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/core_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));

  testWidgets('资产首次读取和后台刷新使用统一状态并保留已有金额', (tester) async {
    await tester.runAsync(() async {
      await IcloudStorage.saveAssets([
        CashAccount(id: 'refresh-balance', currency: 'USD', balance: 125),
      ]);
    });
    final gate = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AssetsPage(
            stockTotalValue: 0,
            currency: 'USD',
            onRefreshValuation: () => gate.future,
          ),
        ),
      ),
    );
    expect(find.text(L10n.t('dataReading')), findsOneWidget);
    await drainTestStorage(tester, waitForSpinner: true);
    final amount = find.descendant(
      of: find.byType(PortfolioSummaryContent),
      matching: find.text(r'$125.00'),
    );
    expect(amount, findsOneWidget);
    final refresh = tester
        .widget<PortfolioPanes>(find.byType(PortfolioPanes))
        .onRefresh();
    await tester.pump();
    expect(find.text(L10n.t('dataRefreshing')), findsOneWidget);
    expect(amount, findsOneWidget);
    gate.complete();
    await drainTestStorage(tester, waitForSpinner: true);
    await refresh;
    expect(find.text(L10n.t('dataRefreshing')), findsNothing);
    expect(amount, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await drainTestStorage(tester);
  });
}
