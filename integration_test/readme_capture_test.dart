import 'dart:convert';
import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/main.dart' as app;
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/crypto/crypto_models.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/deposit_reminders.dart';
import 'package:assets/widgets/asset/reminder_page.dart';
import 'package:assets/services/serde/closed_position.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/utils/center_toast.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:intl/intl.dart';
import 'package:assets/services/dividend_announcement_service.dart';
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
import 'package:assets/widgets/analysis/analysis_page.dart';
import 'package:assets/utils/logo_cacher.dart';

/// 只由 scripts/capture_readme.py 在专用模拟器运行，不连接真实交易所。
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('采集八个白色展示页面：简体、英文与繁体', (tester) async {
    if (!const bool.fromEnvironment('IASSETS_README_CAPTURE')) {
      fail('请使用专用 README 截图脚本');
    }
    const captureLanguage = String.fromEnvironment('IASSETS_README_LANGUAGE');
    binding.testTextInput.register();
    // Never request real notification permissions or schedule demo deposits.
    var reminders = (ReminderSettings()..enabled = true).encode();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DepositReminders.channel, (call) async {
          if (call.method == 'read') return reminders;
          if (call.method == 'write') reminders = call.arguments;
          return true;
        });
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
    const originalNames = {'AAPL': '苹果', 'MSFT': '微软', 'NVDA': '英伟达'};
    const englishNames = {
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
          name: 'Binance 01',
          apiKey: 'demo-no-real-key',
          secret: 'demo-no-real-secret',
          accountId: 'demo',
        );
        const secondConnection = ExchangeConnection(
          id: 'readme-second',
          exchange: CryptoExchange.binance,
          name: 'Binance 02',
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
          for (final symbol in originalNames.keys)
            StockModel(
              symbol: symbol,
              companyName: originalNames[symbol]!,
              englishName: englishNames[symbol]!,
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
                date: DateTime(now.year - 1, 12, 10),
                type: StockConfig.opBuyType,
                description: '',
                action: TradeAction.open,
                amount: s.currentPrice * .9,
                shares: 20,
              ),
            ],
        };
        // 持仓与已平仓示例分开，年度统计展示实际到账筛选及逐月分布。
        final dividends = {
          for (final (index, stock) in stocks.indexed)
            stock.symbol: [
              for (var month = index + 1; month <= now.month; month += 3)
                if (DateTime(now.year, month, 5).isBefore(now))
                  DividendRecord(
                    date: DateTime(now.year, month, 5),
                    amount: [.25, .83, .12][index],
                    shares: stock.shares,
                    taxRate: .1,
                    currency: stock.currency,
                  ),
            ],
        };
        final apple = stocks.first;
        final previous = ClosedPosition(
          stock: apple.copyWith(
            shares: 0,
            totalValue: 0,
            profitLossAmount: 0,
            profitLossPercent: 0,
          ),
          operations: [
            for (final sell in [true, false])
              OperationRecord(
                date: DateTime(now.year - 1, sell ? 11 : 2, 12),
                type: sell ? StockConfig.opSellType : StockConfig.opBuyType,
                description: '',
                action: sell ? TradeAction.close : TradeAction.open,
                amount: sell ? 200 : 185,
                shares: 10,
              ),
          ],
          dividends: [
            DividendRecord(
              date: DateTime(now.year - 1, 11, 20),
              amount: .25,
              shares: 10,
              currency: apple.currency,
            ),
          ],
        );
        await IcloudStorage.commitStocks(
          stocks,
          operations,
          dividends,
          closed: [previous],
        );
        Future<void> seedAssets(String language) async {
          String name(String zh, String hant, String en) =>
              language == L10n.langZh
              ? zh
              : language == L10n.langZhHant
              ? hant
              : en;
          await IcloudStorage.saveAssets([
            CashAccount(
              id: 'readme-cash',
              name: name('日常现金', '日常現金', 'Daily cash'),
              currency: 'USD',
              balance: 8500,
            ),
            CashAccount(
              id: 'readme-reserve',
              name: name('备用金', '備用金', 'Reserve'),
              currency: 'USD',
              balance: 12000,
            ),
            TimeDeposit(
              id: 'readme-deposit',
              name: name('定期存款', '定期存款', 'Fixed deposit'),
              currency: 'USD',
              principal: 25000,
              annualRate: 3.5,
              startDate: DateTime(now.year, now.month - 2, 1),
              durationMonths: 12,
            ),
            TimeDeposit(
              id: 'readme-deposit-eur',
              name: name('旅行储蓄', '旅行儲蓄', 'Travel fund'),
              currency: 'EUR',
              principal: 6000,
              annualRate: 2.1,
              startDate: DateTime(now.year, now.month - 5, 12),
              durationMonths: 6,
            ),
            CurrentAccount(
              id: 'readme-bank',
              name: name('银行账户', '銀行帳戶', 'Bank account'),
              currency: 'CNY',
              balance: 50000,
            ),
          ], restoredActivity: []);
        }

        await seedAssets(
          captureLanguage.isEmpty ? L10n.langZh : captureLanguage,
        );
        await IcloudStorage.saveIntradayProfitHistory([
          for (var i = 0; i < 18; i++)
            ProfitSnapshot(
              time: now.subtract(Duration(minutes: (18 - i) * 12)),
              totalProfit: 650 + i * 31 + (i % 3) * 18,
            ),
        ]);
        // 使用同一真实图标源预热演示缓存，避免首次联网加载中的占位画面。
        await LogoCacher.cacheLocalImageBytes(
          'NASDAQ:MSFT',
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAMAAACdt4HsAAAAIGNIUk0AAHomAACAhAAA+gAAAIDoAAB1MAAA6mAAADqYAAAXcJy6UTwAAAEmUExURf/////+/v729P708f/8+/3++/f77/j88v7//vePcfVyTfV0T/Z4U/7Z0ePyypzKO5nJNpjINK3TXfNPIPNRIvNVKP7PxdzvvIO9CX+7A366APNTJfNXKv7QxtzvvYS+DIG8BvNSJIG8BfRbMP7Rx93vv4e/Ev/Zzv/Qwv/SxP/y7/X77t3uv9ztvdvtvePxyvr+/8ft/rnp/rvp/uz5///67f/twP/tvv/tvf/wyv/+++/5/jq58win8Auo8BGq8bvo///uvP+9FP+8Dv+7C//JPf/77zW38wKl8AWm8ASm8Lnn///tuv+6B/+6CP+5Bf/HN//HODO28wCk8Ljn///tuf+4Av/HNf/67/L6/lzF9cfs///xyP/SXv/78v7///r9/////o4SLnYAAAABYktHRACIBR1IAAAAB3RJTUUH6gQCCC4hbf+0xQAAACV0RVh0ZGF0ZTpjcmVhdGUAMjAyNi0wNC0wMlQwMzo1NDozNCswMDowMK8TV/UAAAAldEVYdGRhdGU6bW9kaWZ5ADIwMjQtMDgtMDJUMTg6MjM6MDArMDA6MDDbNkVxAAAAKHRFWHRkYXRlOnRpbWVzdGFtcAAyMDI2LTA0LTAyVDA4OjQ2OjMzKzAwOjAwbk5ARgAAAOVJREFUWMPtzOdagQEYBuAvMysUGZERESFlZe8RWQ0j8/xPosuv7/l+vZefXO99ALcgMMbO1IVMLqFQqiTUl0Qg02h1QG+4MpqA+VpNBHLtjQVYb212B3CaVVSgs9wBl/ve4wUOEwccnGLgOwT+4wK91QUeAsFHD7AbqUARCqOnSPQ5BuIJJRG8JF/RWyqdyYLce54ICsVSGVSqtXoDNFttKuh0e6KPcn/Q+ByKRuPjgt4hGGIw4YCDEwmmX11Q+v5pjsDvbE4Ei+W0A4p/q9Z4IpqtN0SwXRQkdvk2mm/2AmPsTP0DSiTcRgUcuoMAAAAASUVORK5CYII=',
          ),
        );
        await LogoCacher.cacheLocalImageBytes(
          'NASDAQ:AAPL',
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAAAAACPAi4CAAAAIGNIUk0AAHomAACAhAAA+gAAAIDoAAB1MAAA6mAAADqYAAAXcJy6UTwAAAACYktHRAD/h4/MvwAAAAd0SU1FB+oEAggcOOTkSHQAAAAldEVYdGRhdGU6Y3JlYXRlADIwMjYtMDQtMDJUMDM6NTQ6MjMrMDA6MDCmHmnlAAAAJXRFWHRkYXRlOm1vZGlmeQAyMDI0LTA4LTAyVDE4OjIzOjEzKzAwOjAwJnRfcgAAACh0RVh0ZGF0ZTp0aW1lc3RhbXAAMjAyNi0wNC0wMlQwODoyODo1NiswMDowMAxlnJYAAAHbSURBVFjDY2AYBaNgFDAwMDAwE6OIR/bHHwrsEMs7eMOAAv02R/7/f69Pvn6H+////78mQbZ+2TP/////P5ORbAPq/v////+NNdn6RS/8////XyP5DjD/+P//7ym8ZOhkFhTnZ2RgcP3162IaK6OAhBALDoXYHSfi5aXO+ena3oNMXg8vsjs7qfD8uL19yyuiDXCrs2BmYGBg+Pfg5FUGHSs5BgYGBoZ/p1u2/ifK9YxJr/9jBe+yWYgyIPj9fxzgpQUx+tVu4NSfykWMAZ249H+MJMoDUtdwGdBHXHJy/45D/1MtrOqZ0AU0OHCYfPo2cQbgzLi3fxNnABsuA74zEGcAzsQmQqQBn3AZoMtLnAFPcBmgb0KcAbe/4jCAN5cbmzBGvfA7CIdnGVT/Hv1HhAHfzPRwGMBkKXQVZwghgag//3GCSzaEw4Bh/3Xchgu9J8KA5ytwG7DiKhFeYFC4jssHd9SJ0c/AkIUjFP7kEqefgXcjdgM2EF0/6N/Gpv+WLrH6GRgCsZTLL32xKsXeQrnxyIyfgYHh783tm/bfYhRmZmBgeFiwAatSXOWcUZol2+31O5//Z2AQdgrT+nN85nkGkgxgYBRief8LymYV+Pf+H8MoGAWjYJgDAG9jk/Sy1LAkAAAAAElFTkSuQmCC',
          ),
        );
        await LogoCacher.cacheLocalImageBytes(
          'NASDAQ:NVDA',
          base64Decode(
            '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',
          ),
        );
        app.main();
        // 公告服务显式注入演示响应；原生触摸回调不会继承 HTTP 测试 zone。
        final dividendService = DividendAnnouncementService(
          client: MockClient((request) async {
            final usDate = DateFormat('MM/dd/yyyy');
            return jsonResponse({
              'data': {
                'dividends': {
                  'rows': [
                    {
                      'type': 'Cash',
                      'amount': r'$0.50',
                      'currency': 'USD',
                      'declarationDate': usDate.format(
                        now.subtract(const Duration(days: 20)),
                      ),
                      'exOrEffDate': usDate.format(
                        now.subtract(const Duration(days: 5)),
                      ),
                      'paymentDate': usDate.format(now),
                    },
                  ],
                },
              },
            });
          }),
        );
        addTearDown(dividendService.dispose);
        for (
          var i = 0;
          i < 200 && find.byType(StockPortfolioPage).evaluate().isEmpty;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
        }
        await tester.pumpAndSettle();
        await tester.pumpWidget(app.MyApp(dividendService: dividendService));
        await tester.pumpAndSettle();
        // 首张股票图也必须完成演示行情请求，不能把初始未知时间当作稳定画面。
        final stockState = tester.state<StockPortfolioPageState>(
          find.byType(StockPortfolioPage),
        );
        for (
          var i = 0;
          i < 200 && stockState.stocks.length != stocks.length;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
        }
        expect(stockState.stocks, hasLength(stocks.length));
        expect(stockState.closedPositions.single.id, previous.id);
        await stockState.refreshData();
        await tester.pumpAndSettle();
        expect(stockState.lastRefreshedAt, isNotNull);
        // 刷新提示由计时器关闭，首帧动画结束时它仍会遮住持仓卡片。
        await Future<void>.delayed(CenterToast.duration);
        await tester.pumpAndSettle();
        expect(find.text(L10n.t('operationCompleted')), findsNothing);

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

        AppTheme.apply('light');
        await SettingsService.setThemeMode('light');
        for (final (language, prefix) in [
          (L10n.langZh, 'zh'),
          (L10n.langEn, 'en'),
          (L10n.langZhHant, 'zh-hant'),
        ]) {
          if (captureLanguage.isNotEmpty && captureLanguage != prefix) continue;
          await seedAssets(language);
          IcloudStorage.dataRevision.value++;
          L10n.applyLanguage(language);
          await SettingsService.setPreferredLanguage(language);
          await tester.pumpAndSettle();
          await navigation(0);
          final expectedNames = language == L10n.langZh
              ? originalNames
              : englishNames;
          for (final stock in stockState.stocks) {
            expect(stock.companyName, expectedNames[stock.symbol]);
          }
          expect(find.text(expectedNames['MSFT']!), findsWidgets);
          await capture('$prefix-light-stocks');
          await navigation(1);
          await capture('$prefix-light-crypto');
          await navigation(2);
          final cash = find.byKey(const ValueKey('section_cash'));
          if (find
              .descendant(
                of: cash,
                matching: find.byIcon(Icons.keyboard_arrow_down),
              )
              .evaluate()
              .isNotEmpty) {
            await tester.tap(cash);
            await tester.pumpAndSettle();
          }
          await capture('$prefix-light-assets');
          await tester.tap(find.byIcon(Icons.help_outline).hitTestable().first);
          await tester.pumpAndSettle();
          await tester.tap(find.text(L10n.t('fxCurrency')));
          await tester.pumpAndSettle();
          await capture('$prefix-light-currency');
          Navigator.of(tester.element(find.text(L10n.t('fxCurrency')))).pop();
          await tester.pumpAndSettle();
          final navigator = Navigator.of(tester.element(cash));
          navigator.push(
            MaterialPageRoute<void>(builder: (_) => const ReminderPage()),
          );
          await tester.pumpAndSettle();
          expect(find.text(L10n.t('reminderLead')), findsWidgets);
          await capture('$prefix-light-reminders');
          navigator.pop();
          await tester.pumpAndSettle();
          tester
              .widget<FloatingBottomBar>(find.byType(FloatingBottomBar))
              .onSelected(0);
          await tester.pumpAndSettle();
          await Future<void>.delayed(const Duration(milliseconds: 900));
          await tester.pumpAndSettle();
          for (final (label, scene) in [
            ('analysisCalendar', 'analysis-calendar'),
            ('analysisAnnual', 'analysis-annual'),
            ('analysisHoldings', 'analysis-holdings'),
          ]) {
            final filter = find.widgetWithText(FilterPill, L10n.t(label));
            await tester.ensureVisible(filter);
            await tester.tap(filter);
            await tester.pumpAndSettle();
            final scroll = tester
                .state<ScrollableState>(
                  find
                      .descendant(
                        of: find.byType(AnalysisPage),
                        // 只重置正文，避免把横向标签栏滚回起点后截断当前标签。
                        matching: find.byWidgetPredicate(
                          (widget) =>
                              widget is Scrollable &&
                              widget.axisDirection == AxisDirection.down,
                        ),
                      )
                      .first,
                )
                .position;
            scroll.jumpTo(0);
            await capture('$prefix-light-$scene');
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
        if (host == 'api.nasdaq.com') {
          final usDate = DateFormat('MM/dd/yyyy');
          return jsonResponse({
            'data': {
              'dividends': {
                'rows': [
                  {
                    'type': 'Cash',
                    'amount': r'$0.50',
                    'currency': 'USD',
                    'declarationDate': usDate.format(
                      now.subtract(const Duration(days: 20)),
                    ),
                    'exOrEffDate': usDate.format(
                      now.subtract(const Duration(days: 5)),
                    ),
                    'paymentDate': usDate.format(now),
                  },
                ],
              },
            },
          });
        }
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
                    'Name': englishNames[symbol],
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
          fields[1] = englishNames[symbol]!;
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
