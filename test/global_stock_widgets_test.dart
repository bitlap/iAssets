import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/stock_name_service.dart';
import 'package:assets/utils/currency_util.dart';
import 'package:assets/utils/market_util.dart';
import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/dividend/dividend_filter_row.dart';
import 'package:assets/widgets/stock/search_stock_dialog.dart';
import 'package:assets/widgets/stock/stock_list_header.dart';
import 'package:assets/widgets/stock/stock_portfolio_page.dart';
import 'package:assets/widgets/stock/stock_style.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storage;
  setUpAll(() async {
    storage = await initializeTestStorage();
    await SettingsService.getDefaultFeeType();
  });
  tearDownAll(() => storage.deleteSync(recursive: true));
  tearDown(() => L10n.applyLanguage(L10n.langZh));

  testWidgets('从简体切到繁体自动补齐并保存旧持仓英文名，切回不丢失', (tester) async {
    L10n.applyLanguage(L10n.langZh);
    await tester.runAsync(
      () => IcloudStorage.saveStocks(
        [
          stock(symbol: 'AAPL').copyWith(companyName: '苹果'),
          stock(symbol: 'KNOWN').copyWith(englishName: 'Existing name'),
          stock(symbol: 'CUSTOM', custom: true),
        ],
        {
          'AAPL': [trade()],
        },
        {},
      ),
    );
    final key = GlobalKey<StockPortfolioPageState>();
    final requests = <String>[];
    Future<void> waitFor(bool Function() done) async {
      for (var i = 0; i < 1000 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1)),
        );
        await tester.pump();
      }
      expect(done(), isTrue);
    }

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: StockPortfolioPage(key: key)),
          ),
        );
        await waitFor(() => key.currentState!.isLoaded);
        expect(requests, isEmpty);
        expect(key.currentState!.stocks.first.companyName, '苹果');
        L10n.applyLanguage(L10n.langZhHant);
        // 等待持仓更新及存盘完成，再从真实文件读取。
        await waitFor(() => key.currentState!.stocks.first.englishName != null);
        expect(key.currentState!.stocks.first.companyName, 'Apple Inc.');
        await tester.pump();
        var loaded = false;
        final read = IcloudStorage.loadStockSnapshot().whenComplete(
          () => loaded = true,
        );
        await waitFor(() => loaded);
        final saved = await read;
        expect(saved.stocks.first.englishName, 'Apple Inc.');
        expect(saved.stocks.first.originalCompanyName, '苹果');
        expect(saved.stocks.first.currentPrice, 12);
        expect(saved.stocks[1].englishName, 'Existing name');
        expect(saved.stocks.last.shares, 10);
        expect(saved.stocks.last.englishName, isNull);
        expect(saved.operations['AAPL']!.single.shares, 10);
        L10n.applyLanguage(L10n.langZh);
        await tester.pump();
        expect(key.currentState!.stocks.first.companyName, '苹果');
        L10n.applyLanguage(L10n.langEn);
        await tester.pump();
        expect(key.currentState!.stocks.first.companyName, 'Apple Inc.');
        expect(requests, ['AAPL']);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration(seconds: AppConfig.refreshInitialDelaySec));
      },
      () => MockClient((request) async {
        if (request.url.path != '/v1/finance/search') {
          return http.Response('', 404);
        }
        requests.add(request.url.queryParameters['q']!);
        return http.Response(
          jsonEncode({
            'quotes': [
              {
                'symbol': 'AAPL',
                'exchange': 'NMS',
                'quoteType': 'EQUITY',
                'longname': 'Apple Inc.',
              },
            ],
          }),
          200,
        );
      }),
    );
  });

  testWidgets('股票搜索清除按钮显示和隐藏时输入框尺寸保持一致', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final width in [320.0, 1024.0]) {
      tester.view.physicalSize = Size(width, 780);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: SearchStockDialog(onStockAdded: (_, _) {})),
        ),
      );
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      final clear = find.widgetWithIcon(IconButton, Icons.clear).hitTestable();
      final emptyRect = tester.getRect(field);
      expect(clear, findsNothing);
      await tester.enterText(field, 'AAPL');
      await tester.pump();
      expect(clear, findsOneWidget);
      expect(tester.getRect(field), emptyRect);
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(clear, findsNothing);
      expect(tester.getRect(field), emptyRect);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('首次搜索只显示一个居中加载圆环', (tester) async {
    final response = Completer<http.Response>();
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: SearchStockDialog(onStockAdded: (_, _) {})),
        ),
      );
      final field = find.byType(TextField);
      await tester.enterText(field, 'waiting-no-match');
      await tester.pump(
        const Duration(milliseconds: AppConfig.searchDebounceMs + 1),
      );
      final spinner = find.byType(CircularProgressIndicator);
      expect(spinner, findsOneWidget);
      expect(
        tester.getCenter(spinner).dx,
        closeTo(tester.getCenter(find.byType(SearchStockDialog)).dx, 1),
      );
      response.complete(http.Response('{}', 200));
      await tester.pumpAndSettle();
      expect(spinner, findsNothing);
    }, () => MockClient((_) => response.future));
  });

  testWidgets('英文搜索只查询可见行，滚动后补齐新显示的名称', (tester) async {
    L10n.applyLanguage(L10n.langEn);
    final requests = <String>[];
    final namesReady = Completer<void>();
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SearchStockDialog(
                nameService: StockNameService(clock: tester.binding.clock.now),
                onStockAdded: (_, _) {},
              ),
            ),
          ),
        );
        await tester.enterText(find.byType(TextField), 'visible-only');
        await tester.pump(
          Duration(milliseconds: AppConfig.searchDebounceMs + 1),
        );
        Future<void> settleNames() async {
          await tester.pumpAndSettle();
          for (var i = 0; i < 7; i++) {
            await tester.pump(const Duration(seconds: 1));
            await tester.pumpAndSettle();
          }
        }

        await tester.pumpAndSettle();
        expect(requests, contains('VIS0'));
        expect(find.text('VIS0'), findsOneWidget);
        expect(find.text('公司0'), findsNothing);
        expect(find.text('…'), findsWidgets);
        namesReady.complete();
        await settleNames();
        expect(requests, contains('VIS0'));
        expect(requests, isNot(contains('VIS19')));
        expect(find.text('Company VIS0'), findsOneWidget);
        final scroll = find
            .ancestor(
              of: find.byType(TextField),
              matching: find.byType(SingleChildScrollView),
            )
            .first;
        await tester.drag(scroll, const Offset(0, -2500));
        await settleNames();
        expect(requests, contains('VIS19'));
        expect(find.text('Company VIS19'), findsOneWidget);
        expect(requests.toSet(), hasLength(requests.length));
      },
      () => MockClient((request) async {
        if (request.url.host == 'searchapi.eastmoney.com') {
          return http.Response(
            jsonEncode({
              'QuotationCodeTable': {
                'Data': [
                  for (var i = 0; i < 20; i++)
                    {
                      'Code': 'VIS$i',
                      'Name': '公司$i',
                      'SecurityTypeName': '美股',
                      'JYS': 'NASDAQ',
                      'QuoteID': '105.VIS$i',
                    },
                ],
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.url.path == '/v1/finance/search') {
          final code = request.url.queryParameters['q']!;
          requests.add(code);
          await namesReady.future;
          return http.Response(
            jsonEncode({
              'quotes': [
                {
                  'symbol': code,
                  'exchange': 'NMS',
                  'quoteType': 'EQUITY',
                  'longname': 'Company $code',
                },
              ],
            }),
            200,
          );
        }
        if (request.url.host == 'qt.gtimg.cn') {
          return http.Response(
            [for (var i = 0; i < 20; i++) 'v_test$i="1~company~VIS$i~10~0";']
                .join(),
            200,
          );
        }
        return http.Response('', 404);
      }),
    );
  });

  for (final language in [L10n.langZh, L10n.langZhHant, L10n.langEn]) {
    for (final entry in {
      'NASDAQ': ('AAPL', '105', 'USD'),
      'NYSE': ('KO', '106', 'USD'),
      'AMEX': ('SPY', '107', 'USD'),
      'HK': ('00700', '116', 'HKD'),
      '京A': ('920002', '0', 'CNY'),
      '沪A': ('600519', '1', 'CNY'),
      '深A': ('000001', '0', 'CNY'),
      'JPX': ('7203', '176', 'JPY'),
      'KRX': ('005930', '177', 'KRW'),
      'LSE': ('HSBA', '155', 'GBP'),
      'OTCBB': ('NSRGY', '153', 'USD'),
    }.entries) {
      testWidgets('search and add ${entry.key} in $language at 320px', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(320, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        L10n.applyLanguage(language);
        final (code, exchange, currency) = entry.value;
        final names = StockNameService(clock: tester.binding.clock.now);
        var nameRequests = 0;
        StockModel? added;
        OperationRecord? trade;
        final otherMarket = entry.key == 'NASDAQ' ? 'NYSE' : 'NASDAQ';
        final executedAt = entry.key == 'NASDAQ' && language == L10n.langEn
            ? DateTime(2024, 6, 4, 9, 45)
            : null;
        await http.runWithClient(
          () async {
            await tester.pumpWidget(
              MaterialApp(
                home: Scaffold(
                  body: Builder(
                    builder: (context) => TextButton(
                      onPressed: () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => SearchStockDialog(
                          nameService: names,
                          onStockAdded: (stock, record) {
                            added = stock;
                            trade = record;
                          },
                        ),
                      ),
                      child: const Text('Open search'),
                    ),
                  ),
                ),
              ),
            );
            await tester.tap(find.text('Open search'));
            await tester.pumpAndSettle();
            for (final market in MarketUtil.searchMarkets) {
              expect(find.text(MarketUtil.marketLabel(market)), findsOneWidget);
              final pill = tester.widget<FilterPill>(
                find.widgetWithText(FilterPill, MarketUtil.marketLabel(market)),
              );
              expect(pill.color, StockStyle.marketColor(market));
            }
            await tester.tap(find.text(MarketUtil.marketLabel(entry.key)));
            await tester.enterText(find.byType(TextField), '$code-$language');
            await tester.pump(
              Duration(milliseconds: AppConfig.searchDebounceMs + 1),
            );
            await tester.pumpAndSettle();
            expect(find.text(code), findsOneWidget);
            if (language == L10n.langZh) expect(nameRequests, 0);
            if (entry.key == 'NASDAQ') {
              expect(nameRequests, language == L10n.langZh ? 0 : 1);
              expect(
                find.text(language == 'zh' ? '苹果' : 'Apple Inc.'),
                findsOneWidget,
              );
            }
            expect(find.text(AppConfig.btnAdd), findsOneWidget);
            expect(find.text(AppConfig.btnSave), findsNothing);
            expect(
              find.text('${CurrencyUtil.getSymbol(currency)}10.00'),
              findsOneWidget,
            );
            expect(find.text('10.00 $currency'), findsNothing);
            final resultLabel = tester.widget<Text>(
              find.text(MarketUtil.marketLabel(entry.key)).last,
            );
            expect(resultLabel.style!.color, StockStyle.marketColor(entry.key));
            expect(tester.takeException(), isNull);
            // 切换到其他市场时显示空状态，切换回来后恢复搜索结果。
            await tester.tap(find.text(MarketUtil.marketLabel(otherMarket)));
            await tester.pump();
            expect(find.text(code), findsNothing);
            expect(
              find.text(
                StockConfig.searchNotFoundMarket.replaceAll(
                  '{market}',
                  MarketUtil.marketLabel(otherMarket),
                ),
              ),
              findsOneWidget,
            );
            await tester.tap(
              find.text(MarketUtil.marketLabel(entry.key)).first,
            );
            await tester.pump();
            await tester.tap(find.text(code));
            await tester.pumpAndSettle();
            final inputs = find.byType(TextField);
            expect(find.text(currency), findsNothing);
            expect(
              tester.widget<TextField>(inputs.at(1)).controller!.text,
              '10',
            );
            // 搜索输入框仍保留在确认弹窗后方。
            await tester.enterText(inputs.at(1), '10');
            await tester.enterText(inputs.at(2), '2');
            FocusManager.instance.primaryFocus?.unfocus();
            await tester.pumpAndSettle();
            expect(
              find.text(L10n.t('entryExecutionTimePlaceholder')),
              findsOneWidget,
            );
            if (executedAt != null) {
              final field = find.byKey(const ValueKey('trade-execution-time'));
              await tester.ensureVisible(field);
              await tester.pumpAndSettle();
              await tester.tap(field);
              await tester.pumpAndSettle();
              Navigator.of(tester.element(find.byType(DatePickerDialog)))
                  .pop(DateUtils.dateOnly(executedAt));
              await tester.pumpAndSettle();
              Navigator.of(tester.element(find.byType(TimePickerDialog)))
                  .pop(TimeOfDay.fromDateTime(executedAt));
              await tester.pumpAndSettle();
            }
            await tester.tap(find.byKey(const ValueKey('trade-submit')));
            await tester.pumpAndSettle();
            expect(added, isNotNull);
            if (language == L10n.langZh) expect(nameRequests, 0);
            if (entry.key == 'NASDAQ') {
              expect(nameRequests, language == L10n.langZh ? 0 : 1);
              expect(added!.originalCompanyName, '苹果');
              expect(
                added!.englishName,
                language == L10n.langZh ? null : 'Apple Inc.',
              );
              expect(
                added!.companyName,
                language == 'zh' ? '苹果' : 'Apple Inc.',
              );
            }
            expect(added!.marketType, entry.key);
            expect(added!.currency, currency);
            expect(added!.secid, '$exchange.$code');
            expect(added!.totalValue, 20);
            expect(trade!.amount, 10);
            expect(trade!.shares, 2);
            expect(trade!.executedAt, executedAt);
            expect(trade!.operationTime, trade!.date);
            expect(tester.takeException(), isNull);
          },
          () => MockClient((request) async {
            if (request.url.host == 'query1.finance.yahoo.com' &&
                request.url.path == '/v1/finance/search') {
              nameRequests++;
              return http.Response(
                jsonEncode({
                  'quotes': [
                    if (entry.key == 'NASDAQ')
                      {
                        'symbol': code,
                        'exchange': 'NMS',
                        'quoteType': 'EQUITY',
                        'longname': 'Apple Inc.',
                      },
                  ],
                }),
                200,
              );
            }
            if (request.url.host == 'query1.finance.yahoo.com') {
              return http.Response(
                jsonEncode({
                  'chart': {
                    'result': [
                      {
                        'meta': {
                          'symbol': request.url.pathSegments.last,
                          'currency': 'GBp',
                          'regularMarketPrice': 1000,
                          'chartPreviousClose': 1000,
                        },
                      },
                    ],
                  },
                }),
                200,
              );
            }
            if (request.url.host == 'qt.gtimg.cn') {
              expect([
                '沪A',
                '深A',
                'HK',
                'NASDAQ',
                'NYSE',
                'AMEX',
              ], contains(entry.key));
              return http.Response('v_test="1~company~$code~10~0";', 200);
            }
            if (request.url.host == 'logos.stocktwits-cdn.com' ||
                request.url.host == 'images.financialmodelingprep.com') {
              return http.Response('', 404);
            }
            final Object response;
            if (request.url.host == 'searchapi.eastmoney.com') {
              response = {
                'QuotationCodeTable': {
                  'Data': [
                    {
                      'Code': code,
                      'Name': entry.key == 'NASDAQ' ? '苹果' : 'Global company',
                      'SecurityTypeName':
                          {
                            'NASDAQ': '美股',
                            'NYSE': '美股',
                            'AMEX': '美股',
                            'HK': '港股',
                            'JPX': '日股',
                            'KRX': '韩股',
                            'LSE': '英股',
                            'OTCBB': '粉单',
                          }[entry.key] ??
                          entry.key,
                      'JYS': entry.key,
                      'QuoteID': '$exchange.$code',
                    },
                  ],
                },
              };
            } else {
              response = {
                'data': {
                  'diff': [
                    {
                      'f12': code,
                      'f13': int.parse(exchange),
                      'f1': 2,
                      'f2': entry.key == 'LSE' ? 100000 : 1000,
                      'f3': 10,
                    },
                  ],
                },
              };
            }
            return http.Response(
              jsonEncode(response),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        );
      });
    }

    testWidgets(
      'portfolio and dividend filters expose every market in $language',
      (tester) async {
        L10n.applyLanguage(language);
        String? selected;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  StockListHeader(
                    heldMarkets: MarketUtil.holdingMarkets.toSet(),
                    sortColumn: 'name',
                    sortAscending: true,
                    onColumnTap: (_) {},
                    filterMarket: null,
                    onMarketChanged: (market) => selected = market,
                  ),
                  DividendFilterRow(
                    filterMarket: null,
                    onScopeChanged: (_) {},
                    onFilterChanged: (market) => selected = market,
                  ),
                ],
              ),
            ),
          ),
        );
        final header = find.byType(StockListHeader);
        final headerScroll = find.descendant(
          of: header,
          matching: find.byType(Scrollable),
        );
        for (final market in MarketUtil.holdingMarkets) {
          final option = find.descendant(
            of: header,
            matching: find.text(MarketUtil.marketLabel(market)),
          );
          await tester.scrollUntilVisible(
            option,
            120,
            scrollable: headerScroll,
          );
          await tester.pumpAndSettle();
          final pill = tester.widget<FilterPill>(
            find.ancestor(of: option, matching: find.byType(FilterPill)),
          );
          expect(pill.color, StockStyle.marketColor(market));
          await tester.tap(option);
          expect(selected, market);
        }
        final menu = find.byType(AppFilterDropdown<String>);
        final scope = find.byType(AppFilterDropdown<PositionScope>);
        expect(scope, findsOneWidget);
        expect(tester.getSize(menu), tester.getSize(scope));
        final items = tester.widget<AppFilterDropdown<String>>(menu).items;
        expect(items.map((item) => item.value), [
          null,
          ...MarketUtil.holdingMarkets,
        ]);
        for (final item in items) {
          final text = item.child as Text;
          expect(text.style?.color, isNull);
          expect(
            text.data,
            item.value == null
                ? StockConfig.dividendAllMarkets
                : MarketUtil.marketLabel(item.value!),
          );
        }
        await tester.tap(menu);
        await tester.pumpAndSettle();
        await tester.tap(find.text(MarketUtil.marketLabel('NYSE')).last);
        await tester.pumpAndSettle();
        expect(selected, 'NYSE');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
