import 'package:assets/widgets/common/data_load_status.dart';
import 'package:assets/widgets/common/app_glass.dart';

import '../support/material_finders.dart';

import 'dart:async';

import 'package:assets/widgets/common/portfolio_summary_content.dart';
import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/common/empty_state_widget.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';

import '../support/pro_fixtures.dart';

import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/config/stock_config.dart';
import 'package:assets/config/app_config.dart' show AppConfig;
import 'package:assets/widgets/common/currency_selector.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/exchange_rate_notice.dart';
import 'package:assets/widgets/stock/add_stock_sheet.dart';
import 'package:assets/models/crypto/crypto_models.dart';
import 'package:assets/services/crypto/crypto_store.dart';
import 'package:assets/services/exchange_rate_service.dart';
import 'package:assets/widgets/crypto/crypto_page.dart';
import 'package:assets/widgets/crypto/crypto_text.dart';
import 'package:assets/widgets/crypto/add_exchange_sheet.dart';
import 'package:assets/widgets/crypto/exchange_icon.dart';
import 'package:assets/widgets/asset/asset_header.dart';
import 'package:assets/models/asset_account.dart' show TimeDeposit;

import 'crypto_store_test.dart' as fixtures;

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('交易所图标从本地资源加载，保持统一尺寸', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              for (final exchange in CryptoExchange.values)
                ExchangeIcon(exchange),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final icon in find.byType(ExchangeIcon).evaluate()) {
      expect(icon.size, const Size.square(20));
    }
    expect(tester.takeException(), isNull);
  });
  late Directory testDirectory;
  setUpAll(
    () => testDirectory = Directory.systemTemp.createTempSync(
      'iassets-crypto-widgets-',
    ),
  );
  tearDownAll(() => testDirectory.deleteSync(recursive: true));
  setUp(() async {
    await setTestPro();
    AppColors.applyBrightness(Brightness.light);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => testDirectory.path,
        );
  });
  test('连接提示使用前台检查周期，不能用报价缓存时长替代', () {
    final original = L10n.currentLang;
    addTearDown(() => L10n.applyLanguage(original));
    for (final code in L10n.languages.keys) {
      L10n.applyLanguage(code);
      final hint = cryptoRefreshHint();
      expect(
        hint,
        contains(AppConfig.refreshIntervalSec.toString()),
        reason: code,
      );
      expect(hint, isNot(contains('{')), reason: code);
    }
    L10n.applyLanguage(L10n.langZh);
    expect(cryptoRefreshHint(), contains('按需刷新'));
    expect(cryptoRefreshHint(), contains('后台刷新由系统安排'));
  });

  testWidgets('交易所连接读取失败时不能把未知余额显示为零', (tester) async {
    final store = CryptoStore(
      persistence: fixtures.MemoryPersistence()..fail = true,
    );
    addTearDown(store.dispose);
    await store.initialize();
    expect(store.storageError, isNotNull);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CryptoPage(store: store, currency: 'USD'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('cryptoUnknown')), findsOneWidget);
    expect(find.text(r'$0.00'), findsNothing);
    expect(find.byType(EmptyAccountHeader), findsNothing);
    expect(find.text(L10n.t('cryptoEmpty')), findsNothing);
  });

  testWidgets('加密货币首次读取显示加载，切回时保留已加载的账户和估值', (tester) async {
    final now = DateTime.now();
    final reader = fixtures.FakeReader(fixtures.sample(now))
      ..gate = Completer<void>();
    final persistence = fixtures.MemoryPersistence()
      ..connections = jsonEncode([
        fixtures.connection().identified('123').toSecureJson(),
      ]);
    final store = CryptoStore(
      reader: reader,
      persistence: persistence,
      clock: () => now,
    );
    final pager = PageController();
    addTearDown(pager.dispose);
    addTearDown(store.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PageView(
            controller: pager,
            children: [
              CryptoPage(store: store, currency: 'USD'),
              const SizedBox(),
              const SizedBox(),
            ],
          ),
        ),
      ),
    );
    final page = find.byType(CryptoPage);
    final summary = find.byType(PortfolioSummaryContent);
    final empty = find.text(L10n.t('cryptoEmpty'));
    expect(empty, findsNothing);
    expect(summary, findsNothing);
    expect(find.byType(DataLoadStatus), findsOneWidget);

    final firstRefresh = store.refresh();
    await tester.pump();
    expect(store.syncing, isTrue);
    expect(empty, findsNothing);
    expect(tester.widget<PortfolioSummaryContent>(summary).amount, '—');
    expect(find.text('Account'), findsOneWidget);
    expect(find.byType(DataLoadStatus), findsOneWidget);
    expect(find.text(L10n.t('dataReading')), findsNothing);
    expect(find.text(L10n.t('dataRefreshing')), findsNothing);

    reader.gate!.complete();
    await firstRefresh;
    await tester.pumpAndSettle();
    final loadedAmount = tester.widget<PortfolioSummaryContent>(summary).amount;
    expect(loadedAmount, isNot('—'));
    expect(find.text(L10n.t('dataReading')), findsNothing);
    final state = tester.state(page);

    pager.jumpToPage(2);
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    reader.gate = Completer<void>();
    final refresh = store.refresh();
    await tester.pump();
    expect(store.syncing, isTrue);
    pager.jumpToPage(0);
    await tester.pump();
    expect(tester.state(page), same(state));
    expect(find.text('Account'), findsOneWidget);
    expect(
      tester.widget<PortfolioSummaryContent>(summary).amount,
      loadedAmount,
    );
    expect(empty, findsNothing);
    expect(find.byType(DataLoadStatus), findsNothing);
    expect(find.text(L10n.t('dataRefreshing')), findsNothing);
    expect(find.text(L10n.t('dataReading')), findsNothing);
    reader.gate!.complete();
    await refresh;
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('dataRefreshing')), findsNothing);
  });

  testWidgets('多账户的可见组件间距不叠加默认行高，卡片内容行间距为一半', (tester) async {
    final time = DateTime(2026, 12, 10);
    CryptoSnapshot snapshot(String uid) {
      final base = fixtures.sample(time, uid: uid);
      return CryptoSnapshot(
        accountId: uid,
        updatedAt: time,
        balances: base.balances,
        positions: base.positions,
        wallets: [
          CryptoWallet(
            name: 'Spot',
            kind: CryptoWalletKind.spot,
            equityUsd: amount('11'),
          ),
          CryptoWallet(
            name: 'USD-M',
            kind: CryptoWalletKind.futures,
            equityUsd: amount('22'),
          ),
          CryptoWallet(
            name: 'Lead',
            kind: CryptoWalletKind.lead,
            equityUsd: amount('33'),
          ),
        ],
      );
    }

    final reader = fixtures.FakeReader(snapshot('one'));
    final store = CryptoStore(
      reader: reader,
      persistence: fixtures.MemoryPersistence(),
      clock: () => time,
    );
    addTearDown(store.dispose);
    await store.add(
      await store.test(fixtures.connection(id: 'one', key: 'one')),
    );
    reader.snapshot = snapshot('two');
    await store.add(
      await store.test(fixtures.connection(id: 'two', key: 'two')),
    );
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final width in [320.0, 1024.0]) {
      for (final scale in [1.0, 2.0]) {
        tester.view.physicalSize = Size(width, 2200);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(Brightness.light),
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: CryptoPage(store: store, currency: 'USD'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(L10n.exchangeAccount), findsNothing);
        final summary = tester.getRect(find.byType(SummaryCardFrame));
        if (width == 1024 && scale == 1) {
          final first = find.byKey(const ValueKey('account-option-one'));
          expect(tester.getRect(first).right, lessThanOrEqualTo(width / 2));
          expect(findTooltip(L10n.t('opMoreActions')), findsNWidgets(2));
          await tester.tap(first);
          await tester.pumpAndSettle();
          expect(findTooltip(L10n.t('opMoreActions')), findsOneWidget);
          expect(
            tester.getRect(findTooltip(L10n.t('opMoreActions'))).left,
            greaterThan(width / 2),
          );
          expect(find.text(r'$132.00'), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('account-option-null')));
          await tester.pumpAndSettle();
          expect(findTooltip(L10n.t('opMoreActions')), findsNWidgets(2));
          continue;
        }
        final dropdown = tester.getRect(find.byType(AppFilterDropdown<String>));
        final pills = tester.getRect(
          find.widgetWithText(FilterPill, L10n.t('cryptoOverview')),
        );
        expect(dropdown.top - summary.bottom, closeTo(14, .01));
        expect(pills.top - dropdown.bottom, closeTo(14, .01));
        final remove = findTooltip(L10n.t('opMoreActions')).first;
        final trigger = find.byKey(const ValueKey('account-menu-one'));
        expect(tester.getSize(trigger), const Size.square(44));
        expect(tester.getRect(trigger).right, closeTo(width - 12, .01));
        final more = find.descendant(
          of: trigger,
          matching: find.byIcon(Icons.more_horiz),
        );
        expect(tester.getSize(more), const Size.square(24));
        expect(tester.widget<Icon>(more).color, AppColors.accent);
        final account = find
            .ancestor(of: remove, matching: find.byType(Row))
            .first;
        final nameHeight = tester.getRect(find.text('Account').first).height;
        expect(
          tester.getRect(account).height,
          closeTo(nameHeight > 44 ? nameHeight : 44, .01),
        );
        expect(tester.getRect(account).top - pills.bottom, closeTo(8, .01));
        final card = find
            .byWidgetPredicate(
              (widget) =>
                  widget is Container &&
                  widget.decoration is BoxDecoration &&
                  (widget.decoration! as BoxDecoration).borderRadius ==
                      BorderRadius.circular(14),
            )
            .first;
        Rect contentRow(String label, String value) => tester
            .getRect(find.descendant(of: card, matching: find.text(label)))
            .expandToInclude(
              tester.getRect(
                find.descendant(of: card, matching: find.text(value)),
              ),
            );
        final first = contentRow(L10n.t('cryptoBreakdownSpot'), r'$11');
        final second = contentRow(L10n.t('cryptoUsdMarginedWallet'), r'$22');
        final third = contentRow(L10n.t('cryptoAccountEquity'), r'$33');
        expect(first.top - tester.getRect(card).top - .5, closeTo(8, .01));
        expect(second.top - first.bottom, closeTo(4, .01));
        expect(third.top - second.bottom, closeTo(4, .01));
        // 短文案并排时，左右两列的文字行高和留白也相同。
        if (width == 1024 && scale == 1) {
          final label1 = tester.getRect(
            find.descendant(
              of: card,
              matching: find.text(L10n.t('cryptoBreakdownSpot')),
            ),
          );
          final label2 = tester.getRect(
            find.descendant(
              of: card,
              matching: find.text(L10n.t('cryptoUsdMarginedWallet')),
            ),
          );
          final value1 = tester.getRect(
            find.descendant(of: card, matching: find.text(r'$11')),
          );
          final value2 = tester.getRect(
            find.descendant(of: card, matching: find.text(r'$22')),
          );
          expect(label1.height, closeTo(value1.height, .01));
          expect(label2.top - label1.bottom, closeTo(4, .01));
          expect(value2.top - value1.bottom, closeTo(4, .01));
          expect(value1.right, closeTo(value2.right, .01));
          expect(
            tester.getRect(card).right - value1.right - .5,
            closeTo(12, .01),
          );
        }

        expect(
          tester.getRect(card).bottom - third.bottom - .5,
          closeTo(8, .01),
        );
        await tester.tap(find.widgetWithText(FilterPill, L10n.t('cryptoSpot')));
        await tester.pumpAndSettle();
        final spotPill = tester.getRect(
          find.widgetWithText(FilterPill, L10n.t('cryptoSpot')),
        );
        final search = tester.getRect(find.byType(TextField));
        final toggle = tester.getRect(
          find.byKey(const ValueKey('crypto-small-balance-filter')),
        );
        final spotAccount = tester.getRect(
          find
              .ancestor(
                of: findTooltip(L10n.t('opMoreActions')).first,
                matching: find.byType(Row),
              )
              .first,
        );
        expect(search.top - spotPill.bottom, closeTo(14, .01));
        expect(toggle.top - search.bottom, closeTo(8, .01));
        expect(spotAccount.top - toggle.bottom, closeTo(8, .01));
        await tester.tap(
          find.byKey(const ValueKey('crypto-small-balance-filter')),
        );
        await tester.pumpAndSettle();
        expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
        expect(tester.takeException(), isNull);
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('多账户空提示分别在账户之间和最后一个账户的剩余区域居中', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 1200);
    addTearDown(tester.view.reset);
    final time = DateTime.now();
    final reader = fixtures.FakeReader(fixtures.sample(time));
    final store = CryptoStore(
      reader: reader,
      persistence: fixtures.MemoryPersistence(),
      clock: () => time,
    );
    addTearDown(store.dispose);
    for (final id in ['first', 'second']) {
      reader.snapshot = fixtures.sample(time, uid: id);
      await store.add(
        await store.test(
          ExchangeConnection(
            id: id,
            exchange: CryptoExchange.binance,
            name: id,
            apiKey: id,
            secret: 'fixture',
            role: CryptoAccountRole.lead,
            leadMarket: CryptoLeadMarket.spot,
          ),
        ),
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        home: Scaffold(
          body: CryptoPage(store: store, currency: 'USD'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tab = find.widgetWithText(FilterPill, L10n.t('cryptoContracts'));
    await tester.ensureVisible(tab);
    await tester.pumpAndSettle();
    await tester.tap(tab);
    await tester.pumpAndSettle();
    final rows = find.descendant(
      of: find.widgetWithText(
        EmptyStateWidget,
        L10n.t('cryptoSpotLeadNoContracts'),
      ),
      matching: find.byType(Row),
    );
    expect(rows, findsNWidgets(2));
    final headers = findTooltip(L10n.t('opMoreActions'));
    final first = tester.getRect(headers.first);
    final last = tester.getRect(headers.last);
    final bottom =
        1200 - FloatingBottomBar.contentInset(tester.element(rows.last));
    expect(tester.getCenter(rows.first).dx, closeTo(215, .1));
    expect(tester.getCenter(rows.last).dx, closeTo(215, .1));
    expect(
      tester.getCenter(rows.first).dy,
      closeTo((first.bottom + last.top) / 2, .1),
    );
    expect(
      tester.getCenter(rows.last).dy,
      closeTo((last.bottom + bottom) / 2, .1),
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('pull refresh delegates to the host refresh', (tester) async {
    final store = CryptoStore(
      reader: fixtures.FakeReader(fixtures.sample(DateTime.now())),
      persistence: fixtures.MemoryPersistence(),
    );
    addTearDown(store.dispose);
    var refreshes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CryptoPage(
            store: store,
            currency: 'USD',
            onRefresh: () async {
              refreshes++;
            },
          ),
        ),
      ),
    );

    await tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh();
    expect(refreshes, 1);
    expect(store.initialized, isFalse);
  });
  testWidgets(
    'crypto details truncate to eight decimal places across currencies',
    (tester) async {
      tester.view.physicalSize = const Size(320, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      L10n.applyLanguage(L10n.langZh);
      await tester.runAsync(
        () => http.runWithClient(
          () => ExchangeRateService().fetchRates(),
          () => MockClient(
            (_) async => http.Response(
              jsonEncode({
                'result': 'success',
                'rates': {'USD': 1, 'CNY': 6.77},
              }),
              200,
            ),
          ),
        ),
      );
      final time = DateTime.utc(2026, 10, 17);
      final store = CryptoStore(
        reader: fixtures.FakeReader(
          CryptoSnapshot(
            accountId: '123',
            updatedAt: time,
            balances: [
              CryptoBalance(
                asset: 'TINY',
                wallet: 'Spot',
                quantity: amount('0.000000000000000001'),
                available: amount('0.000000000000000001'),
                frozen: amount('0'),
                priceUsd: amount('0.0000000123456789'),
              ),
              CryptoBalance(
                asset: 'UNKNOWN',
                wallet: 'Spot',
                quantity: amount('1'),
                available: amount('0.12000000'),
                frozen: amount('0.88000000'),
              ),
            ],
            positions: [
              CryptoPosition(
                symbol: 'BTCUSDT',
                wallet: 'Futures',
                isLong: true,
                quantity: amount('0.1234567890123456789'),
                unit: 'BTC',
                settlement: 'USDT',
                markPrice: amount('123456.1234567890123456789'),
                unrealizedPnl: amount('-0.1234567890123456789'),
                leverage: amount('20.00000000'),
              ),
            ],
            wallets: [
              CryptoWallet(
                name: 'USD-M',
                kind: CryptoWalletKind.futures,
                equityUsd: amount('123456.1234567890123456789'),
              ),
            ],
          ),
        ),
        persistence: fixtures.MemoryPersistence(),
        clock: () => time,
      );
      addTearDown(store.dispose);
      await store.add(await store.test(fixtures.connection()));
      Future<void> showCurrency(String currency) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(Brightness.light),
            home: Scaffold(
              body: CryptoPage(store: store, currency: currency),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      void expectAccountContentSpacing() {
        expect(find.text(L10n.exchangeAccount), findsNothing);
        final cards = find.byWidgetPredicate(
          (widget) =>
              widget is Container &&
              widget.decoration is BoxDecoration &&
              (widget.decoration! as BoxDecoration).borderRadius ==
                  BorderRadius.circular(14),
        );
        final title = find
            .ancestor(
              of: findTooltip(L10n.t('opMoreActions')),
              matching: find.byType(Row),
            )
            .first;
        expect(
          tester.getTopLeft(cards.first).dy,
          closeTo(tester.getBottomLeft(title).dy + AppLayout.sectionGap, .01),
        );
        if (cards.evaluate().length > 1) {
          expect(
            tester.getTopLeft(cards.at(1)).dy -
                tester.getBottomLeft(cards.first).dy,
            closeTo(AppLayout.listItemGap, .01),
          );
        }
      }

      await showCurrency('USD');
      expectAccountContentSpacing();
      expect(find.text(L10n.t('cryptoUnknown')), findsOneWidget);
      expect(find.text(r'$123,456.12345678'), findsOneWidget);
      await tester.tap(find.text(L10n.t('cryptoSpot')));
      await tester.pumpAndSettle();
      expectAccountContentSpacing();
      expect(find.text('0 TINY'), findsNWidgets(3));
      expect(find.text('1 UNKNOWN'), findsOneWidget);
      expect(find.text('0.12 UNKNOWN'), findsOneWidget);
      expect(find.text('0.88 UNKNOWN'), findsOneWidget);
      expect(find.text(r'$0.00000001'), findsOneWidget);
      expect(find.text(r'$0'), findsOneWidget);
      expect(find.text(L10n.t('cryptoUnknown')), findsNWidgets(3));
      expect(find.text(r'$0.00'), findsNothing);

      await showCurrency('CNY');
      expect(find.text('¥0.00000008'), findsOneWidget);
      expect(find.text('¥0'), findsOneWidget);
      expect(find.text(L10n.t('cryptoUnknown')), findsNWidgets(3));
      await tester.tap(find.text(L10n.t('cryptoContracts')));
      await tester.pumpAndSettle();
      expectAccountContentSpacing();
      expect(find.text('¥835,797.95580246'), findsOneWidget);
      expect(find.text('0.12345678 BTC'), findsOneWidget);
      expect(find.text('123,456.12345678 USDT'), findsOneWidget);
      expect(find.text('-0.12345678 USDT'), findsOneWidget);
      expect(find.text('20×'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  for (final brightness in Brightness.values) {
    testWidgets(
      'long crypto details wrap on a small screen with large text in $brightness',
      (tester) async {
        tester.view.physicalSize = const Size(280, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        L10n.applyLanguage(L10n.langEn);
        AppColors.applyBrightness(brightness);
        const asset = 'VERYLONGTOKENIDENTIFIER';
        const number = '12345678901234567890.12345678';
        const grouped = '12,345,678,901,234,567,890.12345678';
        final time = DateTime.utc(2026, 10, 17);
        final store = CryptoStore(
          reader: fixtures.FakeReader(
            CryptoSnapshot(
              accountId: '123',
              updatedAt: time,
              balances: [
                CryptoBalance(
                  asset: asset,
                  wallet: 'Spot',
                  quantity: amount('${number}9'),
                  available: amount('1.23000000'),
                  frozen: amount('0'),
                  priceUsd: amount('1'),
                ),
              ],
              positions: [
                CryptoPosition(
                  symbol: '${asset}USDT',
                  wallet: 'USD-M',
                  isLong: true,
                  quantity: amount('${number}9'),
                  unit: asset,
                  settlement: 'USDT',
                  markPrice: amount('123.45000000'),
                  unrealizedPnl: amount('-0.12000000'),
                  leverage: amount('20'),
                ),
              ],
              wallets: [
                CryptoWallet(
                  name: 'USD-M',
                  kind: CryptoWalletKind.futures,
                  equityUsd: amount(number),
                ),
              ],
            ),
          ),
          persistence: fixtures.MemoryPersistence(),
          clock: () => time,
        );
        addTearDown(store.dispose);
        await store.add(await store.test(fixtures.connection()));
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: Scaffold(
                body: CryptoPage(store: store, currency: 'USD'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final scrollable = find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first;
        Future<void> showText(String text) async {
          await tester.scrollUntilVisible(
            find.text(text),
            100,
            scrollable: scrollable,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        Future<void> showTab(String key) async {
          tester.state<ScrollableState>(scrollable).position.jumpTo(0);
          await tester.pumpAndSettle();
          await showText(L10n.t(key));
          await tester.tap(find.text(L10n.t(key)));
          await tester.pumpAndSettle();
        }

        void expectWrapped(String text) {
          final finder = find.text(text);
          final paragraph = tester.renderObject<RenderParagraph>(finder);
          final boxes = paragraph.getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: text.length),
          );
          expect(boxes.map((box) => box.top).toSet().length, greaterThan(1));
          for (final box in boxes) {
            expect(box.left, greaterThanOrEqualTo(-0.01));
            expect(box.right, lessThanOrEqualTo(paragraph.size.width + 0.01));
          }
          expect(paragraph.didExceedMaxLines, isFalse);
        }

        await showText(r'$12,345,678,901,234,567,890.12345678');
        expectWrapped(r'$12,345,678,901,234,567,890.12345678');
        await showTab('cryptoSpot');
        await showText('$grouped\n$asset');
        expectWrapped('$grouped\n$asset');
        expect(
          tester.getTopLeft(find.text('$grouped\n$asset')).dy,
          greaterThan(
            tester.getTopLeft(find.text(L10n.t('cryptoQuantity'))).dy,
          ),
        );
        await showText('1.23 $asset');
        await showText('0 $asset');
        await showTab('cryptoContracts');
        await showText('$grouped\n$asset');
        expectWrapped('$grouped\n$asset');
        await showText('123.45 USDT');
        await showText('-0.12 USDT');
        await showText('20×');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  for (final brightness in Brightness.values) {
    for (final lang in [L10n.langZh, L10n.langEn, L10n.langZhHant]) {
      testWidgets(
        'crypto summary distinguishes missing valuations and zero in $lang / $brightness',
        (tester) async {
          tester.view.physicalSize = const Size(320, 1000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          AppColors.applyBrightness(brightness);
          L10n.applyLanguage(lang);
          final time = DateTime.utc(2026, 10, 17);
          final reader = fixtures.FakeReader(
            CryptoSnapshot(
              accountId: '123',
              updatedAt: time,
              balances: [
                CryptoBalance(
                  asset: 'UNKNOWN',
                  wallet: 'Spot',
                  quantity: amount('1'),
                ),
              ],
              positions: [],
              wallets: [
                CryptoWallet(
                  name: 'Spot',
                  kind: CryptoWalletKind.spot,
                  equityUsd: amount('0'),
                ),
                CryptoWallet(
                  name: 'USD-M',
                  kind: CryptoWalletKind.futures,
                  equityUsd: amount('100'),
                ),
              ],
            ),
          );
          final store = CryptoStore(
            reader: reader,
            persistence: fixtures.MemoryPersistence(),
            clock: () => time,
          );
          addTearDown(store.dispose);
          await store.initialize();
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.data(brightness),
              home: Scaffold(
                body: CryptoPage(store: store, currency: 'USD'),
              ),
            ),
          );
          await tester.pumpAndSettle();
          Finder summaryText(String text) => find.descendant(
            of: find.byType(SummaryCardFrame),
            matching: find.text(text),
          );
          expect(summaryText(L10n.t('cryptoUnknown')), findsNothing);
          expect(summaryText(r'$0.00'), findsOneWidget);
          expect(summaryText(L10n.t('cryptoBreakdownSpot')), findsNothing);
          expect(
            find.widgetWithText(EmptyAccountHeader, L10n.t('cryptoAll')),
            findsOneWidget,
          );
          expect(find.byType(FilterPill), findsNothing);
          expect(find.text(L10n.t('cryptoEmpty')), findsOneWidget);

          await store.add(await store.test(fixtures.connection()));
          await tester.pumpAndSettle();
          expect(find.byType(EmptyAccountHeader), findsNothing);
          expect(
            find.widgetWithText(FilterPill, L10n.t('cryptoOverview')),
            findsOneWidget,
          );
          // 现货报价缺失会影响现货与总估值，但合约估值仍然已知。
          expect(summaryText(L10n.t('cryptoUnknown')), findsNWidgets(2));
          expect(summaryText('100.00'), findsOneWidget);
          expect(summaryText('0.00'), findsOneWidget);
          expect(
            tester.getRect(find.byType(ExchangeRateNotice)).top,
            greaterThan(
              tester.getRect(summaryText(L10n.t('cryptoBreakdownSpot'))).bottom,
            ),
          );
          expect(find.text(L10n.t('cryptoIncomplete')), findsNothing);

          reader.snapshot = CryptoSnapshot(
            accountId: '123',
            updatedAt: time,
            balances: [],
            positions: [],
            wallets: [
              CryptoWallet(
                name: 'Spot',
                kind: CryptoWalletKind.spot,
                equityUsd: amount('0'),
              ),
              CryptoWallet(
                name: 'USD-M',
                kind: CryptoWalletKind.futures,
                equityUsd: amount('0'),
              ),
            ],
          );
          expect(await store.refresh(), isTrue);
          await tester.pumpAndSettle();
          expect(summaryText(L10n.t('cryptoUnknown')), findsNothing);
          expect(summaryText(r'$0.00'), findsOneWidget);
          expect(summaryText('0.00'), findsNWidgets(3));
          expect(find.byType(ExchangeRateNotice), findsNothing);

          reader.fail = true;
          expect(await store.refresh(), isFalse);
          await tester.pumpAndSettle();
          expect(summaryText(L10n.t('cryptoUnknown')), findsNothing);
          expect(summaryText(r'$0.00'), findsOneWidget);
          expect(summaryText('0.00'), findsNWidgets(3));
          expect(store.errors, isNotEmpty);
          expect(find.text(L10n.t('cryptoIncomplete')), findsNothing);
          await store.remove(store.connections.single.id);
          await tester.pumpAndSettle();
          expect(find.byType(EmptyAccountHeader), findsOneWidget);
          expect(find.byType(FilterPill), findsNothing);
          expect(summaryText(r'$0.00'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }
  for (final brightness in Brightness.values) {
    for (final lang in [L10n.langZh, L10n.langEn, L10n.langZhHant]) {
      testWidgets(
        'crypto and asset summary fit a narrow phone in $lang / $brightness',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          L10n.applyLanguage(lang);
          AppColors.applyBrightness(brightness);
          final time = DateTime.utc(2026, 10, 17);
          final store = CryptoStore(
            reader: fixtures.FakeReader(fixtures.sample(time)),
            persistence: fixtures.MemoryPersistence(),
            clock: () => time,
          );
          await store.add(await store.test(fixtures.connection()));
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.data(brightness),
              home: Scaffold(
                body: CryptoPage(store: store, currency: 'USD'),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final summaryTitle = find.text(
            "${L10n.t('cryptoAll')} · ${StockConfig.assetTotalAssets}",
          );
          expect(summaryTitle, findsOneWidget);
          final frame = tester.getRect(find.byType(SummaryCardFrame));
          expect(find.byType(CurrencySelectorButton), findsNothing);
          expect(
            tester.getRect(summaryTitle).top - frame.top,
            inInclusiveRange(10.5, 12.5),
          );
          expect(find.byIcon(Icons.visibility_outlined), findsNothing);
          expect(find.byIcon(Icons.visibility_off_outlined), findsNothing);
          expect(find.text('Account'), findsOneWidget);
          expect(
            find.widgetWithText(TextButton, L10n.t('cryptoAdd')),
            findsNothing,
          );
          expect(find.text(updateText(time)), findsNothing);
          for (final key in [
            'cryptoBreakdownFutures',
            'cryptoBreakdownSpot',
            'cryptoBreakdownLead',
          ]) {
            expect(find.text(L10n.t(key)), findsOneWidget);
          }
          Rect categoryValueRect(String label) {
            final column = find
                .ancestor(of: find.text(label), matching: find.byType(Expanded))
                .first;
            return tester.getRect(
              find.descendant(of: column, matching: find.byType(Text)).last,
            );
          }

          final cryptoValueLefts = [
            for (final key in [
              'cryptoBreakdownFutures',
              'cryptoBreakdownSpot',
              'cryptoBreakdownLead',
            ])
              categoryValueRect(L10n.t(key)).left,
          ];
          expect(cryptoValueLefts[0], lessThan(cryptoValueLefts[1]));
          expect(cryptoValueLefts[1], lessThan(cryptoValueLefts[2]));
          final futuresX = tester
              .getTopLeft(find.text(L10n.t('cryptoBreakdownFutures')))
              .dx;
          final spotX = tester
              .getTopLeft(find.text(L10n.t('cryptoBreakdownSpot')))
              .dx;
          final leadX = tester
              .getTopLeft(find.text(L10n.t('cryptoBreakdownLead')))
              .dx;
          expect(futuresX, lessThan(spotX));
          expect(spotX, lessThan(leadX));
          expect(find.text(L10n.t('cryptoScope')), findsNothing);
          expect(find.text(L10n.t('cryptoIncomplete')), findsNothing);
          expect(find.text(L10n.t('cryptoNotes')), findsNothing);
          expect(find.text(cryptoRefreshHint()), findsNothing);

          expect(find.text(r'$1,050.00'), findsAtLeastNWidgets(1));
          expect(tester.takeException(), isNull);
          if (lang == L10n.langZh || lang == L10n.langZhHant) {
            final cryptoAmount = tester.getRect(find.text(r'$1,050.00').first);
            final cryptoLabel = tester.getRect(
              find.text(L10n.t('cryptoBreakdownFutures')),
            );
            final cryptoWidth = tester
                .getSize(find.byType(PortfolioSummaryContent))
                .width;
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.data(brightness),
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: AssetHeader(
                      totalAssets: 1050,
                      currency: 'USD',
                      deposits: [
                        TimeDeposit(
                          id: 'active',
                          principal: 1000,
                          annualRate: 5,
                          startDate: DateTime.now(),
                          durationMonths: 12,
                          currency: 'USD',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final wallet = tester.getRect(find.byType(SummaryCardFrame));
            final walletLabel = tester.getRect(
              find.text(L10n.t('depositMonthlySummary')),
            );
            expect(
              tester.getSize(find.byType(PortfolioSummaryContent)).width,
              cryptoWidth,
            );
            expect(wallet.height, closeTo(frame.height, .01));
            expect(
              walletLabel.top - wallet.top,
              closeTo(cryptoLabel.top - frame.top, .01),
            );
            expect(
              tester.getRect(find.text(r'$1,050.00')).top - wallet.top,
              closeTo(cryptoAmount.top - frame.top, .01),
            );
          }
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.data(brightness),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: const AssetHeader(totalAssets: 100, currency: 'USD'),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text(r'$100.00'), findsOneWidget);
          expect(find.text(StockConfig.assetPositionRatioLabel), findsNothing);
          expect(find.byType(CurrencySelectorButton), findsNothing);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          store.dispose();
        },
      );
    }
  }
  for (final brightness in Brightness.values) {
    testWidgets(
      'connection filter stays on screen and does not change the total in $brightness',
      (tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        L10n.applyLanguage(L10n.langZh);
        AppColors.applyBrightness(brightness);
        final time = DateTime.utc(2026, 10, 17);
        final reader = fixtures.FakeReader(fixtures.sample(time));
        final store = CryptoStore(
          reader: reader,
          persistence: fixtures.MemoryPersistence(),
          clock: () => time,
        );
        addTearDown(store.dispose);
        await store.add(await store.test(fixtures.connection()));
        const longName =
            'This account name is much wider than a narrow phone screen';
        reader.snapshot = fixtures.sample(time, uid: '456', equity: '200');
        await store.add(
          await store.test(
            const ExchangeConnection(
              id: 'b',
              exchange: CryptoExchange.binance,
              name: longName,
              apiKey: 'another-key',
              secret: 'another-secret',
            ),
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: Scaffold(
              body: CryptoPage(store: store, currency: 'USD'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(r'$1,250.00'), findsOneWidget);
        final filterField = find.byType(AppFilterDropdown<String>);
        final fieldRect = tester.getRect(filterField);
        await tester.tap(filterField);
        await tester.pumpAndSettle();
        expect(find.text('Binance · Account'), findsOneWidget);
        final option = find.text('Binance · $longName').last;
        expect(find.byType(ExchangeIcon), findsNWidgets(2));
        expect(tester.widget<Text>(option).maxLines, 1);
        expect(tester.widget<Text>(option).overflow, TextOverflow.ellipsis);
        expect(findTooltip('Binance · $longName'), findsOneWidget);
        final optionRect = tester.getRect(option);
        expect(optionRect.left, greaterThanOrEqualTo(0));
        expect(optionRect.right, lessThanOrEqualTo(320));
        final menuRect = tester.getRect(
          find
              .ancestor(of: option, matching: find.byType(IntrinsicWidth))
              .first,
        );
        expect(menuRect.left, greaterThanOrEqualTo(fieldRect.left - 1));
        expect(menuRect.right, lessThanOrEqualTo(fieldRect.right + 1));
        expect(menuRect.overlaps(fieldRect), isFalse);
        expect(
          tester
              .widget<Material>(
                find
                    .ancestor(of: option, matching: find.byType(Material))
                    .first,
              )
              .color,
          Colors.transparent,
        );
        expect(
          find.ancestor(of: option, matching: find.byType(AppGlass)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.tap(option);
        await tester.pumpAndSettle();
        expect(find.text('Binance · $longName'), findsWidgets);
        expect(find.text(r'$1,250.00'), findsOneWidget);
        expect(find.text(r'$1,050.00'), findsNothing);
        expect(find.text(r'$200'), findsOneWidget);
        expect(find.text('Account'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final brightness in Brightness.values) {
    testWidgets(
      'shared currency, confirmation and stock/crypto form sheets work in $brightness',
      (tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        AppColors.applyBrightness(brightness);
        L10n.applyLanguage(L10n.langZh);
        final time = DateTime.utc(2026, 10, 17);
        final store = CryptoStore(
          reader: fixtures.FakeReader(fixtures.sample(time)),
          persistence: fixtures.MemoryPersistence(),
          clock: () => time,
        );
        await store.add(await store.test(fixtures.connection()));
        var currency = 'USD';
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: StatefulBuilder(
              builder: (context, setState) => Scaffold(
                body: Column(
                  children: [
                    CurrencySelectorButton(
                      currency: currency,
                      onTap: (button) => CurrencySelector.show(
                        context: button,
                        selectedCurrency: currency,
                        onCurrencyChanged: (value) =>
                            setState(() => currency = value),
                      ),
                    ),
                    Expanded(
                      child: CryptoPage(store: store, currency: currency),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(CurrencySelectorButton));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'currency overlay');
        await tester.ensureVisible(find.text('CNY'));
        await tester.tap(find.text('CNY'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'currency changed');
        expect(currency, 'CNY');
        expect(find.byType(CurrencySelectorButton), findsOneWidget);
        final trigger = findTooltip(L10n.t('opMoreActions'));
        await tester.ensureVisible(trigger);
        final anchor = tester.getRect(trigger);
        await tester.tap(trigger);
        await tester.pumpAndSettle();
        expect(find.text(L10n.t('cryptoRemoveConfirm')), findsNothing);
        final remove = find.text(L10n.t('cryptoRemove'));
        final item = tester.getRect(find.byType(PopupMenuItem<String>));
        expect(
          item.bottom <= anchor.top - 4 || item.top >= anchor.bottom + 4,
          isTrue,
        );
        final label = tester.getRect(remove);
        expect(label.left - item.left, closeTo(12, 1));
        expect(item.right - label.right, closeTo(12, 1));
        expect(label.center.dx, closeTo(item.center.dx, .5));
        expect(label.center.dy, closeTo(item.center.dy, .5));
        expect(item.height, greaterThanOrEqualTo(48));
        final removeText = tester.widget<Text>(remove);
        expect(removeText.textAlign, TextAlign.center);
        expect(removeText.style?.fontSize, TextStyles.bodyRegular.fontSize);
        expect(removeText.style?.color, AppColors.danger);
        await tester.tap(remove);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'remove dialog');
        expect(find.text(L10n.t('cryptoRemoveConfirm')), findsOneWidget);
        await tester.tap(find.text(L10n.t('cryptoCancel')));
        await tester.pumpAndSettle();
        expect(store.connections, hasLength(1));
        tester.state<CryptoPageState>(find.byType(CryptoPage)).addConnection();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'form opened');
        expect(find.byType(AppFormSheet), findsOneWidget);
        expect(
          tester.getCenter(find.byIcon(Icons.close)).dx,
          greaterThan(tester.getCenter(find.text(L10n.t('cryptoAdd'))).dx),
        );
        for (final role in [
          CryptoAccountRole.regular,
          CryptoAccountRole.lead,
        ]) {
          expect(
            find.byKey(ValueKey('crypto-role-${role.name}')),
            findsOneWidget,
          );
        }
        expect(find.byKey(const ValueKey('crypto-role-copy')), findsNothing);
        tester.view.viewInsets = const FakeViewPadding(bottom: 240);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byType(TextFormField).last);
        await tester.tap(find.byType(TextFormField).last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.byIcon(Icons.close));
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(find.byType(AppFormSheet), findsNothing);
        showCustomStockSheet(
          tester.element(find.byType(CryptoPage)),
          initialCurrency: 'USD',
          existingSymbols: {},
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'form opened');
        expect(find.byType(AppFormSheet), findsOneWidget);
        expect(
          tester.getCenter(find.byIcon(Icons.close)).dx,
          greaterThan(
            tester.getCenter(find.text(StockConfig.addCustomStock)).dx,
          ),
        );
        final submit = find.widgetWithText(FilledButton, AppConfig.btnSave);
        expect(submit, findsOneWidget);
        await tester.ensureVisible(find.byType(CompactCurrencySelector));
        await tester.pumpAndSettle();
        expect(
          tester.getRect(submit).top,
          greaterThan(
            tester.getRect(find.byType(CompactCurrencySelector)).bottom,
          ),
        );
        expect(
          tester.getSize(find.byType(CompactCurrencySelector)).width,
          lessThan(120),
        );
        final priceInput = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.hintText == StockConfig.customStockPriceHint,
        );
        expect(
          tester.getCenter(find.byType(CompactCurrencySelector)).dy,
          closeTo(tester.getCenter(priceInput).dy, 1),
        );
        expect(
          tester.getRect(find.byType(CompactCurrencySelector)).left,
          greaterThan(tester.getRect(priceInput).right),
        );
        await tester.tap(find.byType(CompactCurrencySelector));
        await tester.pumpAndSettle();
        await tester.tap(find.text('EUR'));
        await tester.pumpAndSettle();
        expect(find.text('EUR'), findsOneWidget);
        tester.view.viewInsets = const FakeViewPadding(bottom: 240);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.getRect(submit).bottom, lessThanOrEqualTo(500));
        await tester.tap(find.byIcon(Icons.close));
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
        store.dispose();
      },
    );
  }
  for (final brightness in Brightness.values) {
    for (final lang in [L10n.langZh, L10n.langEn]) {
      testWidgets(
        'account choices stay inside a narrow $brightness / $lang sheet',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetViewInsets);
          AppColors.applyBrightness(brightness);
          L10n.applyLanguage(lang);
          final store = CryptoStore(
            reader: fixtures.FakeReader(fixtures.sample(DateTime.utc(2026))),
            persistence: fixtures.MemoryPersistence(),
          );
          addTearDown(store.dispose);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.data(brightness),
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => showAddExchangeSheet(context, store),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('crypto-role-lead')));
          await tester.pumpAndSettle();
          for (final key in [
            'crypto-role-regular',
            'crypto-role-lead',
            'crypto-market-spot',
            'crypto-market-futures',
          ]) {
            final rect = tester.getRect(find.byKey(ValueKey(key)));
            expect(rect.left, greaterThanOrEqualTo(0));
            expect(rect.right, lessThanOrEqualTo(320));
          }
          await tester.tap(find.byKey(const ValueKey('crypto-market-spot')));
          await tester.pumpAndSettle();
          tester.view.viewInsets = const FakeViewPadding(bottom: 260);
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byKey(const ValueKey('crypto-market-futures')),
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  for (final brightness in Brightness.values) {
    testWidgets(
      'PnL follows market color preference immediately in $brightness',
      (tester) async {
        AppColors.applyBrightness(brightness);
        AppColors.applyMarketColorPreference(true);
        addTearDown(() => AppColors.applyMarketColorPreference(true));
        L10n.applyLanguage(L10n.langZh);
        tester.view.physicalSize = const Size(600, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final time = DateTime.utc(2026, 10, 17);
        final base = fixtures.sample(time);
        final snapshot = CryptoSnapshot(
          accountId: base.accountId,
          updatedAt: time,
          balances: [],
          wallets: base.wallets,
          positions: [
            CryptoPosition(
              symbol: 'BTCUSDT',
              wallet: 'USD-M',
              isLong: true,
              quantity: amount('1'),
              unit: 'BTC',
              settlement: 'USDT',
              unrealizedPnl: amount('50'),
            ),
            CryptoPosition(
              symbol: 'ETHUSDT',
              wallet: 'USD-M',
              isLong: false,
              quantity: amount('1'),
              unit: 'ETH',
              settlement: 'USDT',
              unrealizedPnl: amount('-10'),
            ),
          ],
        );
        final store = CryptoStore(
          reader: fixtures.FakeReader(snapshot),
          persistence: fixtures.MemoryPersistence(),
          clock: () => time,
        );
        await store.add(await store.test(fixtures.connection()));
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: Scaffold(
              body: CryptoPage(store: store, currency: 'USD'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(L10n.t('cryptoContracts')));
        await tester.pumpAndSettle();
        Color? color(String text) =>
            tester.widget<Text>(find.text(text)).style?.color;
        expect(color('50 USDT'), AppColors.danger);
        expect(color('-10 USDT'), AppColors.success);
        AppColors.applyMarketColorPreference(false);
        await tester.pumpAndSettle();
        expect(color('50 USDT'), AppColors.success);
        expect(color('-10 USDT'), AppColors.danger);
        await tester.pumpWidget(const SizedBox());
        store.dispose();
      },
    );
  }
  for (final tradingRisk in [false, true]) {
    testWidgets(
      'adding (trading risk: $tradingRisk) requires a test; editing invalidates it',
      (tester) async {
        L10n.applyLanguage(L10n.langEn);
        tester.view.physicalSize = const Size(600, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final time = DateTime.utc(2026, 10, 17);
        final store = CryptoStore(
          reader: fixtures.FakeReader(
            fixtures.sample(
              time,
              notices: tradingRisk ? ['tradingPermission'] : [],
            ),
          ),
          persistence: fixtures.MemoryPersistence(),
          clock: () => time,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: AddExchangeSheet(store: store)),
          ),
        );
        await tester.pumpAndSettle();
        FilledButton addButton() => tester.widget<FilledButton>(
          find.byKey(const ValueKey('crypto-save')),
        );
        expect(addButton().onPressed, isNull);
        expect(find.text('Binance'), findsOneWidget);
        expect(find.text('OKX'), findsNothing);
        expect(find.text('Bybit'), findsNothing);
        expect(
          find.byType(DropdownButtonFormField<CryptoExchange>),
          findsNothing,
        );
        expect(find.text(L10n.t('cryptoScope')), findsOneWidget);
        final refreshHint = cryptoRefreshHint();
        expect(refreshHint, contains('background'));
        expect(find.text(refreshHint), findsOneWidget);
        expect(find.text(L10n.t('cryptoNotes')), findsOneWidget);
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'My account');
        await tester.enterText(fields.at(1), 'fake-key');
        await tester.enterText(fields.at(2), 'fake-secret');
        await tester.ensureVisible(find.byType(CheckboxListTile));
        await tester.tap(find.byType(CheckboxListTile));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(L10n.t('cryptoTest')));
        await tester.tap(find.text(L10n.t('cryptoTest')));
        await tester.pumpAndSettle();
        expect(addButton().onPressed, isNotNull);
        if (tradingRisk) {
          expect(
            find.text(L10n.t('cryptoLeadTradingPermission')),
            findsOneWidget,
          );
          expect(find.text(L10n.t('cryptoRiskTestPassed')), findsOneWidget);
        }
        await tester.ensureVisible(fields.at(1));
        await tester.enterText(fields.at(1), 'changed-key');
        await tester.pumpAndSettle();
        expect(addButton().onPressed, isNull);
        expect(store.connections, isEmpty);
        await tester.pumpWidget(const SizedBox());
        store.dispose();
      },
    );
  }
  testWidgets(
    'switching Spot/Futures lead market invalidates test and resets acknowledgement',
    (tester) async {
      L10n.applyLanguage(L10n.langEn);
      tester.view.physicalSize = const Size(600, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final time = DateTime.utc(2026, 10, 17);
      final store = CryptoStore(
        reader: fixtures.FakeReader(fixtures.sample(time)),
        persistence: fixtures.MemoryPersistence(),
        clock: () => time,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AddExchangeSheet(store: store)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('crypto-role-lead')));
      await tester.pumpAndSettle();
      expect(
        find.byType(DropdownButtonFormField<CryptoLeadMarket>),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('crypto-market-futures')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('crypto-market-spot')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('crypto-market-spot')));
      await tester.pumpAndSettle();
      expect(find.text(L10n.t('cryptoScopeBinanceSpotLead')), findsOneWidget);
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Spot portfolio');
      await tester.enterText(fields.at(1), 'fake-key');
      await tester.enterText(fields.at(2), 'fake-secret');
      await tester.ensureVisible(find.byType(CheckboxListTile));
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(L10n.t('cryptoTest')));
      await tester.tap(find.text(L10n.t('cryptoTest')));
      await tester.pumpAndSettle();
      FilledButton addButton() => tester.widget<FilledButton>(
        find.byKey(const ValueKey('crypto-save')),
      );
      expect(addButton().onPressed, isNotNull);
      await tester.ensureVisible(
        find.byKey(const ValueKey('crypto-market-futures')),
      );
      await tester.tap(find.byKey(const ValueKey('crypto-market-futures')));
      await tester.pumpAndSettle();
      expect(addButton().onPressed, isNull);
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        false,
      );
      expect(store.connections, isEmpty);
      await tester.pumpWidget(const SizedBox());
      store.dispose();
    },
  );
}
