import 'package:assets/widgets/common/currency_selector.dart';
import 'package:assets/widgets/common/section_title.dart';
import 'dart:convert';
import 'dart:io';
import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/corporate_action.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/corporate_action_service.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/utils/corporate_action_policy.dart';
import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:assets/widgets/stock/corporate_action_sheet.dart';
import 'package:assets/widgets/stock/stock_portfolio_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

// Isolated UI Review simulator only. All company actions here are synthetic fixtures.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets(
    'corporate action native capture',
    (tester) async {
      final dir = await getApplicationDocumentsDirectory();
      await SettingsService.setSyncSettings(false);
      await SettingsService.setPreferredLanguage('zh');
      L10n.applyLanguage('zh');
      final stocks = [
        StockModel(
          symbol: 'NVDA',
          companyName: '英伟达',
          currentPrice: 125,
          shares: 100,
          totalValue: 12500,
          profitLossPercent: -37.5,
          profitLossAmount: -7500,
          isPositive: false,
          marketType: 'NASDAQ',
          currency: 'USD',
          secid: '105.NVDA',
        ),
        StockModel(
          symbol: 'TSLA',
          companyName: '特斯拉',
          currentPrice: 30,
          shares: 100,
          totalValue: 3000,
          profitLossPercent: 20,
          profitLossAmount: 500,
          isPositive: true,
          marketType: 'NASDAQ',
          currency: 'USD',
          secid: '105.TSLA',
        ),
      ];
      final rows = {
        for (final s in stocks)
          s.symbol: [
            OperationRecord(
              id: 'capture-buy-${s.symbol}',
              date: DateTime.utc(2026, 1, 2),
              type: StockConfig.opBuyType,
              description: '',
              action: TradeAction.open,
              amount: s.symbol == 'NVDA' ? 200 : 25,
              shares: 100,
            ),
          ],
      };
      Future<void> capture(String name) async {
        await tester.pumpAndSettle();
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await tester.pump();
        final marker = File('${dir.path}/corporate-capture-ready');
        await marker.writeAsString(name);
        debugPrint('CORPORATE_CAPTURE: $name');
        final ack = File('${dir.path}/corporate-capture-ack');
        final until = DateTime.now().add(const Duration(seconds: 60));
        while (!await ack.exists() && DateTime.now().isBefore(until)) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(await ack.exists(), isTrue);
        await ack.delete();
        await marker.delete();
        expect(tester.takeException(), isNull);
      }

      for (final brightness in [Brightness.light, Brightness.dark]) {
        final theme = brightness.name;
        AppColors.applyBrightness(brightness);
        await IcloudStorage.saveStocks(stocks, rows, {});
        final service = CorporateActionService(
          client: MockClient((request) async {
            if (request.url.host == 'api.nasdaq.com') {
              return http.Response(
                jsonEncode({
                  'data': {
                    'rows': [
                      {
                        'symbol': 'NVDA',
                        'ratio': '2:1',
                        'executionDate': '12/10/2026',
                      },
                      {
                        'symbol': 'TSLA',
                        'ratio': '1:10',
                        'executionDate': '12/20/2026',
                      },
                    ],
                  },
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode({
                'chart': {
                  'result': [
                    {
                      'meta': {
                        'symbol': request.url.pathSegments.last,
                        'exchangeTimezoneName': 'America/New_York',
                      },
                    },
                  ],
                  'error': null,
                },
              }),
              200,
            );
          }),
        );
        final pageKey = GlobalKey<StockPortfolioPageState>();
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            key: ValueKey(theme),
            theme: AppTheme.data(brightness),
            locale: L10n.currentLocale,
            supportedLocales: L10n.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Scaffold(
              body: SafeArea(
                child: Column(
                  children: [
                    AnimatedHomeHeader(
                      currencyAction: CurrencySelectorButton(
                        currency: 'USD',
                        onTap: (_) {},
                      ),
                      page: 0,
                      stockTitle: '股票',
                      cryptoTitle: '数字币',
                      assetTitle: '资产',
                      onBackup: () {},
                      onSettings: () {},
                      onPrivacy: () {},
                    ),
                    Expanded(
                      child: StockPortfolioPage(
                        key: pageKey,
                        corporateActionService: service,
                      ),
                    ),
                  ],
                ),
              ),
              floatingActionButtonLocation:
                  FloatingActionButtonLocation.centerDocked,
              floatingActionButton: FloatingBottomBar(
                selectedIndex: 1,
                labels: ['分析', '股票', '数字币', '资产', '添加'],
                onSelected: (_) {},
                onAdd: () {},
              ),
            ),
          ),
        );
        for (
          var i = 0;
          i < 80 && find.byType(CorporateActionNotice).evaluate().length < 2;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
        }
        expect(find.byType(CorporateActionNotice), findsNWidgets(2));
        await tester.ensureVisible(find.byType(CorporateActionNotice).last);
        await capture('$theme-cards');
        final split = find.byWidgetPredicate(
          (w) =>
              w is CorporateActionNotice && w.event.security.contains('NVDA'),
        );
        await tester.ensureVisible(split);
        await tester.tap(split);
        await capture('$theme-split');
        await tester.tap(find.text(L10n.t('corporateHandled')));
        await capture('$theme-handled');
        await tester.tap(find.text(L10n.t('corporateApply')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(L10n.t('corporateApply')));
        await tester.pumpAndSettle();
        await Future<void>.delayed(const Duration(seconds: 3));
        await tester.pump();
        expect(
          pageKey.currentState!.stocks
              .firstWhere((s) => s.symbol == 'NVDA')
              .shares,
          200,
        );
        await capture('$theme-applied');
        final reverse = find.byWidgetPredicate(
          (w) =>
              w is CorporateActionNotice && w.event.security.contains('TSLA'),
        );
        await tester.ensureVisible(reverse);
        await tester.tap(reverse);
        await capture('$theme-upcoming');
        Navigator.of(tester.element(find.byType(CorporateActionSheet))).pop();
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(StockPortfolioPage));
        final effective = CorporateAction(
          security: 'NASDAQ/TSLA/105.TSLA',
          day: '2026-12-10',
          zone: 'America/New_York',
          numerator: 1,
          denominator: 10,
          source: 'Nasdaq',
          sourceUrl: 'https://www.nasdaq.com/market-activity/stock-splits',
        );
        // Preview of reverse and review states, without changing the stored demo position.
        showAppBottomSheet<void>(
          context: context,
          builder: (_) => CorporateActionSheet(
            stock: stocks[1],
            records: rows['TSLA']!,
            event: effective,
            onResolve: (_) async {},
          ),
        );
        await capture('$theme-reverse');
        Navigator.of(tester.element(find.byType(CorporateActionSheet))).pop();
        await tester.pumpAndSettle();
        final adjusted = OperationRecord(
          date: DateTime.utc(2026, 12, 11),
          type: 'positionAdjustment',
          description: '',
          amount: 0,
          shares: 0,
          adjustment: const PositionAdjustment(
            beforeShares: 100,
            beforeCost: 2500,
            shares: 10,
            cost: 2500,
            referencePrice: 300,
          ),
        );
        showAppBottomSheet<void>(
          context: context,
          builder: (_) => CorporateActionSheet(
            stock: stocks[1].copyWith(shares: 10),
            records: [adjusted, ...rows['TSLA']!],
            event: effective,
            onResolve: (_) async {},
          ),
        );
        await capture('$theme-review');
        Navigator.of(tester.element(find.byType(CorporateActionSheet))).pop();
        await tester.pumpAndSettle();
        final record = CorporateActionPolicy.resolution(
          effective,
          applied: true,
          now: DateTime.now(),
        );
        showAppBottomSheet<void>(
          context: context,
          builder: (_) => CorporateActionSheet(
            stock: stocks[1],
            records: [record, ...rows['TSLA']!],
            event: effective,
            readOnly: true,
            recordedAt: record.operationTime,
            onResolve: (_) async {},
          ),
        );
        await capture('$theme-record');
        Navigator.of(tester.element(find.byType(CorporateActionSheet))).pop();
        await tester.pumpAndSettle();
        showAppBottomSheet<void>(
          context: context,
          builder: (_) => CorporateActionSheet(
            stock: stocks[1],
            records: rows['TSLA']!,
            event: effective,
            sourceConflict: true,
            onResolve: (_) async {},
          ),
        );
        await capture('$theme-source-conflict');
        Navigator.of(tester.element(find.byType(CorporateActionSheet))).pop();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
      }
    },
    skip: !const bool.fromEnvironment('IASSETS_CORPORATE_CAPTURE'),
  );
}
