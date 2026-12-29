import 'package:assets/widgets/stock/stock_header_card.dart';
import 'package:assets/widgets/analysis/analysis_tabs.dart';

import 'package:flutter/services.dart' show PlatformException;

import 'dart:convert';
import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/main.dart' as app;
import 'package:assets/services/demo/demo_portfolio.dart';
import 'package:assets/services/exchange_rate_service.dart';
import 'package:assets/widgets/common/demo_scope.dart';
import 'package:assets/services/deposit_reminders.dart';
import 'package:assets/widgets/asset/reminder_page.dart';
import 'package:assets/widgets/asset/institution_picker.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/stock/stock_portfolio_page.dart';
import 'package:assets/widgets/stock/stock_card.dart';
import 'package:assets/widgets/stock/closed_positions_page.dart';
import 'package:material_ui/material_ui.dart';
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
  const overviewOnly = bool.fromEnvironment('IASSETS_OVERVIEW_ONLY');
  const stockPages = bool.fromEnvironment('IASSETS_STOCK_PAGES');
  const review = bool.fromEnvironment('IASSETS_DEMO_REVIEW');
  testWidgets(stockPages ? '采集未选中股票的持仓和平仓列表' : '采集演示组合与展示页面', (tester) async {
    if (!const bool.fromEnvironment('IASSETS_README_CAPTURE')) {
      fail('请使用专用 README 截图脚本');
    }
    const captureLanguage = String.fromEnvironment('IASSETS_README_LANGUAGE');
    var androidSurfaceReady = false;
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
    const seed = int.fromEnvironment('IASSETS_DEMO_SEED', defaultValue: -1);
    expect(seed, isNonNegative);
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
        await ExchangeRateService().fetchRates();
        Future<void> capture(String name, {bool inlineHistory = false}) async {
          FocusManager.instance.primaryFocus?.unfocus();
          for (final r in tester.allRenderObjects) {
            r.markNeedsPaint();
          }
          await tester.pumpAndSettle();
          await Future<void>.delayed(const Duration(milliseconds: 600));
          await tester.pump();
          expect(tester.takeException(), isNull, reason: name);
          debugPrint('CAPTURE: $name');
          if (Platform.isAndroid) {
            if (!androidSurfaceReady) {
              await binding.convertFlutterSurfaceToImage();
              androidSurfaceReady = true;
              await tester.pumpAndSettle();
            }
            // Android PixelCopy can time out while the emulator is compositing.
            // Retry only ERROR_TIMEOUT. Never accept a partial screenshot.
            for (int attempt = 0; ; attempt++) {
              try {
                await binding.takeScreenshot(name);
                break;
              } on PlatformException catch (e) {
                if (attempt >= 3 ||
                    !e.code.contains('Could not copy the pixels') ||
                    e.message != 'result was 2') {
                  rethrow;
                }
                await Future<void>.delayed(Duration(seconds: attempt + 1));
                await tester.pumpAndSettle();
              }
            }
            return;
          }
          final request = File('${directory.path}/ui-capture-request.json');
          final ack = File('${directory.path}/readme-ack-$name');
          if (ack.existsSync()) ack.deleteSync();
          await request.writeAsString(
            jsonEncode({
              'name': name,
              'ackPrefix': 'readme-ack-',
              'inlineHistory': inlineHistory,
            }),
            flush: true,
          );
          for (var i = 0; i < 600 && !ack.existsSync(); i++) {
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
          expect(ack.existsSync(), isTrue, reason: name);
          ack.deleteSync();
          await request.delete();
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
          L10n.applyLanguage(language);
          await SettingsService.setPreferredLanguage(language);

          final demo = DemoPortfolio(now, seed: seed);
          try {
            await tester.pumpWidget(
              DemoScope(
                key: UniqueKey(),
                portfolio: demo,
                child: const app.MyApp(),
              ),
            );
            await tester.pumpAndSettle();
            if (!overviewOnly) {
              final stockState = tester.state<StockPortfolioPageState>(
                find.byType(StockPortfolioPage),
              );
              final snapshot = await demo.loadStockSnapshot();
              expect(stockState.stocks, hasLength(snapshot.stocks.length));
              expect(
                stockState.closedPositions,
                hasLength(snapshot.closed.length),
              );
              expect(stockState.lastRefreshedAt, now);
              for (final stock in stockState.stocks.where((s) => !s.isCustom)) {
                expect(
                  stock.companyName,
                  language == L10n.langZh
                      ? stock.originalCompanyName
                      : stock.englishName,
                );
              }
              final cards = tester.widgetList<StockCard>(
                find.byType(StockCard),
              );
              expect(cards, isNotEmpty);
              expect(cards.every((c) => !c.isExpanded), isTrue);
              expect(find.byType(StockDetails), findsNothing);
              final inlineHistory = find
                  .byType(ClosedPositionsPage)
                  .evaluate()
                  .isNotEmpty;
              if (inlineHistory) {
                expect(
                  find.byKey(const ValueKey('closed-positions')),
                  findsNothing,
                );
                expect(find.text(L10n.t('closedPositions')), findsOneWidget);
                expect(find.text(L10n.t('closedDetails')), findsNothing);
              }
              final explore = find.byKey(const ValueKey('stock-explore'));
              expect(explore.hitTestable(), findsOneWidget);
              expect(
                tester.getCenter(explore).dx,
                greaterThan(tester.getCenter(find.byType(StockHeaderCard)).dx),
              );
              await capture(
                '$prefix-light-stocks',
                inlineHistory: inlineHistory,
              );
              if (inlineHistory) debugPrint('STOCK_HISTORY_INLINE');
              if ((stockPages || review) && !inlineHistory) {
                await tester.tap(
                  find.byKey(const ValueKey('closed-positions')),
                );
                await tester.pumpAndSettle();
                expect(find.byType(ClosedPositionsPage), findsOneWidget);
                expect(find.text(L10n.t('closedPositions')), findsOneWidget);
                expect(find.text(L10n.t('closedDetails')), findsNothing);
                await capture('$prefix-light-closed-positions');
                Navigator.of(tester.element(find.byType(ClosedPositionsPage)))
                    .pop();
                await tester.pumpAndSettle();
              }
              if (stockPages) continue;
              await navigation(1);
              await capture('$prefix-light-crypto');
              if (review) {
                for (final (label, scene) in [
                  ('cryptoSpot', 'crypto-balances'),
                  ('cryptoContracts', 'crypto-positions'),
                ]) {
                  final tab = find.widgetWithText(FilterPill, L10n.t(label));
                  await tester.tap(tab);
                  await tester.pumpAndSettle();
                  expect(tester.widget<FilterPill>(tab).selected, isTrue);
                  await capture('$prefix-light-$scene');
                }
              }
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
              // Keep bank, wallet and brokerage examples in the visible cash rows.
              final visible = tester.widgetList<InstitutionIcon>(
                find.byType(InstitutionIcon).hitTestable(),
              );
              expect(
                visible.map((icon) => icon.item.id),
                containsAll(['CHASE', 'WECHATPAY', 'FUTU']),
              );
              await capture('$prefix-light-assets');
              if (review && !inlineHistory) {
                final history = find.byKey(const ValueKey('asset-activity'));
                final navigator = Navigator.of(tester.element(cash));
                await tester.tap(history);
                await tester.pumpAndSettle();
                await capture('$prefix-light-asset-activity');
                navigator.pop();
                await tester.pumpAndSettle();
              }
              if (review) {
                await tester.tap(
                  find
                      .text(StockConfig.assetPositionRatioLabel)
                      .hitTestable()
                      .first,
                );
                await tester.pumpAndSettle();
                await tester.tap(find.text(L10n.t('fxCurrency')));
                await tester.pumpAndSettle();
                await capture('$prefix-light-currency');
                Navigator.of(tester.element(find.text(L10n.t('fxCurrency'))))
                    .pop();
                await tester.pumpAndSettle();
                final navigator = Navigator.of(tester.element(cash));
                navigator.push(
                  MaterialPageRoute<void>(
                    builder: (_) => ReminderPage(
                      loadDeposits: () async => [
                        for (final term in await demo.loadDepositTerms())
                          if (term.current && !term.paid) term.deposit,
                      ],
                    ),
                  ),
                );
                await tester.pumpAndSettle();
                expect(find.text(L10n.t('reminderLead')), findsWidgets);
                await capture('$prefix-light-reminders');
                navigator.pop();
                await tester.pumpAndSettle();
              }
            }
            tester
                .widget<FloatingBottomBar>(find.byType(FloatingBottomBar))
                .onSelected(0);
            await tester.pumpAndSettle();
            await Future<void>.delayed(const Duration(milliseconds: 900));
            await tester.pumpAndSettle();
            final tab = find.widgetWithText(
              AnalysisTab,
              L10n.t('cryptoOverview'),
            );
            await tester.tap(tab);
            await tester.pumpAndSettle();
            expect(tester.widget<AnalysisTab>(tab).selected, isTrue);
            final loading = find.byWidgetPredicate(
              (w) => const [
                ValueKey('overview-total-loading'),
                ValueKey('overview-trend-loading'),
                ValueKey('overview-daily-loading'),
                ValueKey('overview-allocation-loading'),
              ].contains(w.key),
            );
            for (var i = 0; i < 100 && loading.evaluate().isNotEmpty; i++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
            expect(loading, findsNothing);
            expect(
              find.byKey(const ValueKey('overview-trend')),
              findsOneWidget,
            );
            expect(find.byKey(const ValueKey('stock-explore')), findsNothing);
            await capture('$prefix-light-overview');
            if (overviewOnly) continue;
            for (final (label, scene) in [
              ('analysisCalendar', 'analysis-calendar'),
              if (review) ('analysisAnnual', 'analysis-annual'),
              ('assetForecast', 'analysis-forecast'),
              if (review) ('dividendOverviewTitle', 'analysis-dividends'),
            ]) {
              final filter = find.widgetWithText(AnalysisTab, L10n.t(label));
              // 长译文只滚动标签栏，避免外层页面跟着翻页。
              if (filter.hitTestable().evaluate().isEmpty) {
                final strip = find
                    .ancestor(
                      of: filter,
                      matching: find.byWidgetPredicate(
                        (w) =>
                            w is Scrollable &&
                            axisDirectionToAxis(w.axisDirection) ==
                                Axis.horizontal,
                      ),
                    )
                    .first;
                await tester
                    .state<ScrollableState>(strip)
                    .position
                    .ensureVisible(tester.renderObject(filter), alignment: .5);
                await tester.pumpAndSettle();
              }
              await tester.tap(filter);
              await tester.pumpAndSettle();
              expect(
                tester.widget<AnalysisTab>(filter).selected,
                isTrue,
                reason: scene,
              );
              if (scene == 'analysis-forecast') {
                final ready = find.text(L10n.t('forecastCompare'));
                for (int i = 0; i < 100 && ready.evaluate().isEmpty; i++) {
                  await tester.pump(const Duration(milliseconds: 100));
                }
                expect(ready, findsOneWidget);
                await tester.pumpAndSettle();
              }
              final scrolls = tester.stateList<ScrollableState>(
                find.descendant(
                  of: find.byType(AnalysisPage),
                  matching: find.byWidgetPredicate(
                    (w) =>
                        w is Scrollable &&
                        w.axisDirection == AxisDirection.down,
                  ),
                ),
              );
              expect(scrolls, isNotEmpty, reason: scene);
              for (final scroll in scrolls) {
                scroll.position.jumpTo(0);
              }
              await capture('$prefix-light-$scene');
            }
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpAndSettle();
            demo.crypto.dispose();
          }
        }
      },
      () => MockClient((request) async {
        final host = request.url.host;
        if (host == 'open.er-api.com') {
          return jsonResponse({
            'result': 'success',
            'time_last_update_unix': now.millisecondsSinceEpoch ~/ 1000,
            'rates': rates,
          });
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
