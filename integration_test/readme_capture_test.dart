import 'dart:convert';
import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/main.dart' as app;
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/crypto/crypto_models.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/stock/add_stock_sheet.dart';
import 'package:assets/widgets/stock/stock_portfolio_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

import '../test/support/pro_fixtures.dart';

/// 只由 scripts/capture_readme.py 在专用模拟器运行，不连接真实交易所。
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('采集当前应用中英文、黑白主题的现有功能', (tester) async {
    if (!const bool.fromEnvironment('IASSETS_README_CAPTURE')) {
      fail('请使用专用 README 截图脚本');
    }
    binding.testTextInput.register();
    final directory = await getApplicationDocumentsDirectory();
    final now = DateTime.now();
    const prices = {
      'AAPL': 225.0,
      'MSFT': 425.0,
      'NVDA': 138.0,
      'AMZN': 201.0,
      'ADBE': 485.0,
      'AMD': 145.0,
    };
    const names = {
      'AAPL': 'Apple',
      'MSFT': 'Microsoft',
      'NVDA': 'NVIDIA',
      'AMZN': 'Amazon',
      'ADBE': 'Adobe',
      'AMD': 'AMD',
    };
    const rates = {
      'USD': 1.0,
      'CNY': 7.12,
      'CNH': 7.13,
      'HKD': 7.78,
      'EUR': .92,
      'JPY': 151.2,
      'GBP': .78,
      'AUD': 1.52,
      'CAD': 1.38,
      'CHF': .88,
      'KRW': 1380.0,
      'SGD': 1.34,
      'SEK': 10.4,
      'NOK': 10.7,
      'DKK': 6.87,
      'PLN': 3.96,
      'CZK': 23.2,
      'HUF': 360.0,
      'NZD': 1.65,
      'ZAR': 18.2,
      'ILS': 3.72,
      'MXN': 17.2,
      'TRY': 34.2,
    };
    final images = IOClient(HttpClient());
    http.Response jsonResponse(Object value) => http.Response(
      jsonEncode(value),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    await http.runWithClient(
      () async {
        await SettingsService.setSyncSettings(false);
        await SettingsService.setPreferredLanguage('zh');
        await SettingsService.setDefaultCurrency('USD');
        await SettingsService.setThemeMode('light');
        await setTestPro();
        const connection = ExchangeConnection(
          id: 'readme-demo',
          exchange: CryptoExchange.binance,
          name: 'Demo',
          apiKey: 'demo-no-real-key',
          secret: 'demo-no-real-secret',
          accountId: 'demo',
        );
        const secondConnection = ExchangeConnection(
          id: 'readme-second',
          exchange: CryptoExchange.binance,
          name: 'Reserve',
          apiKey: 'demo-second-key',
          secret: 'demo-no-real-secret',
          accountId: 'demo-second',
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('org.bitlap.assets/crypto-storage'),
              (call) async => call.method == 'readConnections'
                  ? jsonEncode([
                      connection.toSecureJson(),
                      secondConnection.toSecureJson(),
                    ])
                  : null,
            );
        final stocks = [
          for (final symbol in ['AAPL', 'MSFT', 'NVDA'])
            StockModel(
              symbol: symbol,
              companyName: names[symbol]!,
              currentPrice: prices[symbol]!,
              shares: 20,
              totalValue: prices[symbol]! * 20,
              profitLossPercent: 12.5,
              profitLossAmount: prices[symbol]! * 2,
              isPositive: true,
              marketType: 'NASDAQ',
              secid: '105.$symbol',
            ),
        ];
        final operations = {
          for (final s in stocks)
            s.symbol: [
              OperationRecord(
                date: DateTime(2026, 8, 10),
                type: StockConfig.opBuyType,
                description: '',
                action: TradeAction.open,
                amount: s.currentPrice * .9,
                shares: 20,
              ),
            ],
        };
        final dividends = {
          for (final s in stocks)
            s.symbol: [
              DividendRecord(
                date: DateTime(now.year, now.month - 1, 15),
                amount: s.symbol == 'MSFT' ? .83 : .25,
                shares: 20,
                taxRate: .1,
                currency: 'USD',
              ),
            ],
        };
        await IcloudStorage.saveStocks(stocks, operations, dividends);
        await IcloudStorage.saveAssets([
          CashAccount(
            id: 'readme-cash',
            name: 'Daily cash',
            currency: 'USD',
            balance: 8500,
          ),
          CashAccount(
            id: 'readme-reserve',
            name: 'Reserve',
            currency: 'USD',
            balance: 12000,
          ),
          TimeDeposit(
            id: 'readme-deposit',
            name: 'Fixed deposit',
            currency: 'USD',
            principal: 25000,
            annualRate: 3.5,
            startDate: DateTime(now.year, now.month - 2, 1),
            durationMonths: 12,
          ),
          CurrentAccount(
            id: 'readme-bank',
            name: 'Bank account',
            currency: 'CNY',
            balance: 50000,
          ),
        ], restoredActivity: []);
        await IcloudStorage.saveIntradayProfitHistory([
          for (var i = 0; i < 18; i++)
            ProfitSnapshot(
              time: now.subtract(Duration(minutes: (18 - i) * 12)),
              totalProfit: 650 + i * 31 + (i % 3) * 18,
            ),
        ]);
        app.main();
        for (
          var i = 0;
          i < 200 && find.byType(StockPortfolioPage).evaluate().isEmpty;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
        }
        await tester.pumpAndSettle();
        Future<void> capture(String name) async {
          FocusManager.instance.primaryFocus?.unfocus();
          for (final r in tester.allRenderObjects) {
            r.markNeedsPaint();
          }
          await tester.pumpAndSettle();
          await Future<void>.delayed(const Duration(milliseconds: 600));
          await tester.pump();
          expect(tester.takeException(), isNull, reason: name);
          debugPrint('CAPTURE: $name');
          final ack = File('${directory.path}/readme-ack-$name');
          for (var i = 0; i < 600 && !ack.existsSync(); i++) {
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
          expect(ack.existsSync(), isTrue, reason: name);
          ack.deleteSync();
        }

        Future<void> navigation(int index) async {
          tester
              .widget<FloatingBottomBar>(find.byType(FloatingBottomBar))
              .onSelected(index + 1);
          await tester.pumpAndSettle();
        }

        Future<void> closeRoute() async {
          tester.state<NavigatorState>(find.byType(Navigator).first).pop();
          await tester.pumpAndSettle();
        }

        for (final language
            in (const bool.fromEnvironment('IASSETS_SUMMARY_CAPTURE')
                ? ['zh']
                : ['zh', 'en'])) {
          L10n.applyLanguage(language);
          await SettingsService.setPreferredLanguage(language);
          await tester.pumpAndSettle();
          for (final theme in ['light', 'dark']) {
            AppTheme.apply(theme);
            await SettingsService.setThemeMode(theme);
            await tester.pumpAndSettle();
            await navigation(0);
            final state = tester.state<StockPortfolioPageState>(
              find.byType(StockPortfolioPage),
            );
            if (const bool.fromEnvironment('IASSETS_SUMMARY_CAPTURE')) {
              await capture('$language-$theme-stocks');
              await tester.tap(find.byIcon(Icons.expand_more));
              await tester.pumpAndSettle();
              await capture('$language-$theme-stocks-expanded');
              await tester.tap(find.byIcon(Icons.expand_less));
              await tester.pumpAndSettle();
              await navigation(1);
              final overview = find.widgetWithText(
                FilterPill,
                L10n.t('cryptoOverview'),
              );
              await tester.ensureVisible(overview);
              await tester.tap(overview);
              await tester.pumpAndSettle();
              await capture('$language-$theme-crypto');
              for (final (label, scene) in [
                ('cryptoSpot', 'crypto-spot'),
                ('cryptoContracts', 'crypto-futures'),
              ]) {
                await tester.tap(
                  find.widgetWithText(FilterPill, L10n.t(label)),
                );
                await tester.pumpAndSettle();
                await capture('$language-$theme-$scene');
              }
              await navigation(2);
              final cash = find.byKey(const ValueKey('section_cash'));
              if (find
                  .descendant(
                    of: cash,
                    matching: find.byIcon(Icons.keyboard_arrow_up),
                  )
                  .evaluate()
                  .isNotEmpty) {
                await tester.tap(cash);
                await tester.pumpAndSettle();
              }
              await capture('$language-$theme-assets-collapsed');
              await tester.tap(cash);
              await tester.pumpAndSettle();
              await capture('$language-$theme-assets');
              continue;
            }
            if (!const bool.fromEnvironment('IASSETS_README_DETAILS_ONLY')) {
              await capture('$language-$theme-stocks');
              state.showSearchStockDialog();
              await tester.pumpAndSettle();
              await tester.enterText(find.byType(TextField).first, 'A');
              await tester.pump(const Duration(milliseconds: 400));
              await Future<void>.delayed(const Duration(seconds: 2));
              await tester.pumpAndSettle();
              await capture('$language-$theme-search');
              await closeRoute();
              state.showDividendOverview();
              await tester.pumpAndSettle();
              await capture('$language-$theme-dividends');
              await closeRoute();
            }
            showCustomStockSheet(
              tester.element(find.byType(StockPortfolioPage)),
              initialCurrency: 'USD',
              existingSymbols: {for (final s in stocks) s.symbol},
            );
            await tester.pumpAndSettle();
            await tester.enterText(
              find.byType(TextField).at(0),
              'Global Index',
            );
            await tester.enterText(find.byType(TextField).at(1), 'WORLD');
            await tester.enterText(find.byType(TextField).at(2), '12');
            await tester.enterText(find.byType(TextField).at(3), '140.25');
            await capture('$language-$theme-custom-stock');
            await closeRoute();
            if (!const bool.fromEnvironment('IASSETS_README_DETAILS_ONLY')) {
              state.showSettingsPage();
              await tester.pumpAndSettle();
              final currency = find.widgetWithText(ExpansionTile, 'USD').first;
              await tester.ensureVisible(currency);
              await tester.pumpAndSettle();
              await tester.tap(currency);
              await tester.pumpAndSettle();
              await capture('$language-$theme-settings-currency');
              await closeRoute();
              await navigation(1);
              final overview = find.widgetWithText(
                FilterPill,
                L10n.t('cryptoOverview'),
              );
              await tester.ensureVisible(overview);
              await tester.tap(overview);
              await tester.pumpAndSettle();
              await capture('$language-$theme-crypto');
              for (final item in [
                ('cryptoSpot', 'crypto-spot'),
                ('cryptoContracts', 'crypto-futures'),
              ]) {
                final label = find.text(L10n.t(item.$1)).last;
                await tester.ensureVisible(label);
                await tester.tap(label);
                await tester.pumpAndSettle();
                await capture('$language-$theme-${item.$2}');
              }
            }
            await navigation(2);
            // 每轮先收起，保留分类层级的截图，再展示卡片内容。
            final cash = find.byKey(const ValueKey('section_cash'));
            if (find
                .descendant(
                  of: cash,
                  matching: find.byIcon(Icons.keyboard_arrow_up),
                )
                .evaluate()
                .isNotEmpty) {
              await tester.tap(cash);
              await tester.pumpAndSettle();
            }
            await capture('$language-$theme-assets-collapsed');
            await tester.tap(cash);
            await tester.pumpAndSettle();
            await capture('$language-$theme-assets');
          }
        }
      },
      () => MockClient((request) async {
        final path = request.url.path, host = request.url.host;
        final isSecondAccount = request.headers.entries.any(
          (entry) =>
              entry.key.toLowerCase() == 'x-mbx-apikey' &&
              entry.value == 'demo-second-key',
        );
        if (host == 'open.er-api.com') {
          return jsonResponse({
            'result': 'success',
            'time_last_update_unix': now.millisecondsSinceEpoch ~/ 1000,
            'rates': rates,
          });
        }
        if (host == 'searchapi.eastmoney.com') {
          return jsonResponse({
            'QuotationCodeTable': {
              'Data': [
                for (final symbol in ['AMZN', 'ADBE', 'AMD'])
                  {
                    'Code': symbol,
                    'Name': names[symbol],
                    'SecurityTypeName': '美股',
                    'JYS': 'NASDAQ',
                    'QuoteID': '105.$symbol',
                  },
              ],
            },
          });
        }
        if (host == 'qt.gtimg.cn') {
          final symbol = prices.keys.firstWhere(
            (s) => request.url.toString().contains(s),
            orElse: () => 'AAPL',
          );
          final fields = List<String>.filled(50, '0');
          fields[1] = names[symbol]!;
          fields[2] = symbol;
          fields[3] = '${prices[symbol]}';
          fields[32] = '1.25';
          return http.Response('v_us$symbol="${fields.join('~')}";', 200);
        }
        if (path == '/v2/exchange-rates') {
          return jsonResponse({
            'data': {
              'rates': {
                'USD': '1',
                'USDT': '1',
                'USDC': '1',
                'BTC': '0.000016129032258',
                'ETH': '0.000333333333333',
              },
            },
          });
        }
        if (path == '/sapi/v1/account/apiRestrictions') {
          return jsonResponse({
            'enableReading': true,
            'enableWithdrawals': false,
            'enableSpotAndMarginTrading': false,
            'enableFutures': false,
          });
        }
        if (path == '/api/v3/account') {
          return jsonResponse({
            'uid': isSecondAccount ? 'demo-second' : 'demo',
            'balances': [
              {'asset': 'BTC', 'free': '.25', 'locked': '0'},
              {'asset': 'ETH', 'free': '3', 'locked': '0'},
              {'asset': 'USDT', 'free': '1500', 'locked': '0'},
            ],
          });
        }
        if (path == '/api/v3/ticker/price') {
          return jsonResponse([
            {'symbol': 'BTCUSDT', 'price': '62000'},
            {'symbol': 'ETHUSDT', 'price': '3000'},
          ]);
        }
        final coin = host == 'dapi.binance.com';
        if (path.endsWith('/account')) {
          return jsonResponse({
            'assets': [
              {
                'asset': coin ? 'BTC' : 'USDT',
                'marginBalance': coin ? '.02' : '4500',
              },
            ],
          });
        }
        if (path.endsWith('/balance')) {
          return jsonResponse([
            {'accountAlias': '${isSecondAccount ? 'second' : 'demo'}-$host'},
          ]);
        }
        if (path.endsWith('/positionRisk')) {
          return jsonResponse([
            {
              'symbol': coin ? 'ETHUSD_PERP' : 'BTCUSDT',
              'positionAmt': coin ? '2' : '.05',
              'positionSide': 'LONG',
              'markPrice': coin ? '3000' : '62000',
              'unRealizedProfit': coin ? '.003' : '225',
              'leverage': '3',
              'liquidationPrice': coin ? '2200' : '48000',
            },
          ]);
        }
        if (host.contains('stocktwits') ||
            host.contains('financialmodelingprep')) {
          return http.Response.bytes(await images.readBytes(request.url), 200);
        }
        return http.Response('{}', 404);
      }),
    );
    images.close();
  });
}
