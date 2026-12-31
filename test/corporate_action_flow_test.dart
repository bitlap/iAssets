import 'package:assets/widgets/stock/stock_card.dart';

import 'dart:io';
import 'dart:convert';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/config/app_config.dart';
import 'package:assets/services/corporate_action_service.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/stock/corporate_action_sheet.dart';
import 'package:assets/widgets/stock/stock_portfolio_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/core_fixtures.dart';

void main() {
  late Directory directory;
  setUpAll(() async => directory = await initializeTestStorage());
  tearDownAll(() => directory.delete(recursive: true));
  testWidgets(
    'opened action refuses unseen history even if share count and cost remain the same',
    (tester) async {
      L10n.applyLanguage('zh');
      try {
        await tester.runAsync(() async {
          await SettingsService.setSyncSettings(false);
          await IcloudStorage.saveStocks(
            [stock()],
            {
              'TEST': [trade()],
            },
            {},
          );
        });
        final source = CorporateActionService(
          client: MockClient(
            (request) async => http.Response(
              jsonEncode(
                request.url.host == 'api.nasdaq.com'
                    ? {
                        'data': {
                          'rows': [
                            {
                              'symbol': 'TEST',
                              'ratio': '2:1',
                              'executionDate': '06/01/2026',
                            },
                          ],
                        },
                      }
                    : {
                        'chart': {
                          'result': [
                            {
                              'meta': {
                                'symbol': 'TEST',
                                'exchangeTimezoneName': 'America/New_York',
                              },
                            },
                          ],
                          'error': null,
                        },
                      },
              ),
              200,
            ),
          ),
        );
        final key = GlobalKey<StockPortfolioPageState>();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(Brightness.light),
            home: Scaffold(
              body: StockPortfolioPage(
                key: key,
                corporateActionService: source,
              ),
            ),
          ),
        );
        await waitForTestCondition(
          tester,
          () => find.byType(StockCard).evaluate().isNotEmpty,
          description: '持仓加载完成',
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(StockCard),
            matching: find.text('TEST'),
          ),
        );
        await tester.pumpAndSettle();
        final more = find.descendant(
          of: find.byType(StockCard),
          matching: find.byIcon(Icons.more_horiz),
        );
        await tester.ensureVisible(more);
        await tester.pumpAndSettle();
        expect(find.byType(CorporateActionNotice), findsNothing);
        await tester.tap(more);
        await tester.pumpAndSettle();
        await tester.tap(find.text(L10n.t('corporateDue')));
        await tester.pumpAndSettle();
        expect(find.byType(CorporateActionSheet), findsOneWidget);
        await drainTestStorage(tester);
        Future<void>? externalWrite;
        Object? writeError;
        var writeDone = false;
        await tester.runAsync(() async {
          externalWrite = () async {
            final base = await IcloudStorage.loadStockSnapshot();
            final buy = OperationRecord(
              date: DateTime.utc(2026, 7, 1),
              type: StockConfig.opBuyType,
              description: '',
              amount: 10,
              shares: 5,
            );
            final sell = OperationRecord(
              date: DateTime.utc(2026, 7, 2),
              type: StockConfig.opSellType,
              description: '',
              amount: 10,
              shares: 5,
            );
            await IcloudStorage.saveOperationRecords({
              'TEST': [sell, buy, ...base.operations['TEST']!],
            }, base: base);
          }();
          externalWrite!.then(
            (_) => writeDone = true,
            onError: (Object error) {
              writeError = error;
              writeDone = true;
            },
          );
        });
        await waitForTestCondition(
          tester,
          () => writeDone,
          description: '外部交易记录写入完成',
        );
        expect(writeError, isNull);
        expect(writeDone, isTrue);
        await tester.tap(
          find.widgetWithText(FilledButton, L10n.t('corporateApply')),
        );
        await waitForTestCondition(
          tester,
          () => find
              .text(L10n.t('positionAdjustmentStale'))
              .evaluate()
              .isNotEmpty,
          description: '过期持仓提示出现',
        );
        expect(find.text(L10n.t('positionAdjustmentStale')), findsWidgets);
        expect(find.byType(CorporateActionSheet), findsOneWidget);
        await tester.runAsync(() async {
          final after = await IcloudStorage.loadStockSnapshot();
          expect(after.stocks.single.shares, 10);
          expect(
            after.operations['TEST']!.any((r) => r.corporateAction != null),
            isFalse,
          );
        });
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 4));
        await drainTestStorage(tester);
      }
    },
  );
}
