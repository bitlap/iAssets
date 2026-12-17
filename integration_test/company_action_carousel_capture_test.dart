import 'package:assets/widgets/common/currency_selector.dart';
import 'package:assets/widgets/common/section_title.dart';
import 'dart:convert';
import 'dart:io';
import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/corporate_action_service.dart';
import 'package:assets/services/dividend_announcement_service.dart';
import 'package:assets/widgets/stock/company_action_carousel.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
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
    'company action carousel native capture',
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
        final marker = File('${dir.path}/carousel-capture-ready');
        await marker.writeAsString(name);
        debugPrint('CAROUSEL_CAPTURE: $name');
        final ack = File('${dir.path}/carousel-capture-ack');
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
                        'symbol': 'NVDA',
                        'ratio': '1:10',
                        'executionDate': '01/15/2027',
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
        final dividendService = DividendAnnouncementService(
          client: MockClient((request) async {
            if (request.url.host == 'api.nasdaq.com') {
              return http.Response(
                jsonEncode({
                  'data': {
                    'dividends': {
                      'rows': request.url.path.contains('NVDA')
                          ? [
                              {
                                'exOrEffDate': '12/18/2026',
                                'type': 'Cash',
                                'amount': r'$0.25',
                                'declarationDate': '12/10/2026',
                                'paymentDate': '12/24/2026',
                                'currency': 'USD',
                              },
                            ]
                          : [],
                    },
                  },
                }),
                200,
              );
            }
            return http.Response('', 404);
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
                        dividendService: dividendService,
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
        CompanyActionCarousel carousel() => tester
            .widgetList<CompanyActionCarousel>(
              find.byType(CompanyActionCarousel),
            )
            .firstWhere((w) => w.items.isNotEmpty);
        for (var i = 0; i < 100; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
          if (tester
              .widgetList<CompanyActionCarousel>(
                find.byType(CompanyActionCarousel),
              )
              .any((w) => w.items.length == 3)) {
            break;
          }
        }
        expect(carousel().items.length, 3);
        final pages = find.byKey(const ValueKey('company-action-pages')).first;
        await tester.ensureVisible(pages);
        await capture('$theme-split-card');
        await tester.tap(find.byType(CorporateActionNotice).first);
        await capture('$theme-split-detail');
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
        expect(carousel().items.length, 2);
        await capture('$theme-dividend-card');
        await tester.tap(find.text(carousel().items.first.title));
        await capture('$theme-dividend-detail');
        await tester.tap(find.text(L10n.t('analysisAdjust')));
        await capture('$theme-dividend-estimate');
        Navigator.of(tester.element(find.byType(EditableText).first)).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.text(L10n.t('analysisRegister')));
        await capture('$theme-dividend-register');
        Navigator.of(tester.element(find.byType(EditableText).first)).pop();
        await tester.pumpAndSettle();
        await tester.drag(pages, const Offset(-320, 0));
        await tester.pumpAndSettle();
        await capture('$theme-reverse-card');
        await tester.tap(find.text(carousel().items.last.title));
        await capture('$theme-reverse-detail');
        Navigator.of(tester.element(find.byType(CorporateActionSheet))).pop();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
      }
    },
    skip: !const bool.fromEnvironment('IASSETS_CAROUSEL_CAPTURE'),
  );
}
