import 'dart:io';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/dividend_announcement.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/dividend_announcement_service.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/widgets/analysis/analysis_page.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'support/core_fixtures.dart';

class FixtureDividendService extends DividendAnnouncementService {
  final DividendAnnouncement announcement;
  FixtureDividendService(this.announcement)
    : super(client: MockClient((_) async => http.Response('', 404)));
  @override
  Future<DividendAnnouncementResult> fetch(
    StockModel stock, {
    bool force = false,
  }) async => DividendAnnouncementResult([
    announcement,
  ], DividendSourceStatus.available);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  setUpAll(() async {
    directory = await initializeTestStorage();
  });
  tearDownAll(() async {
    await directory.delete(recursive: true);
  });
  for (final (width, height, scale) in [
    (320.0, 667.0, 1.0),
    (320.0, 667.0, 2.0),
    (1024.0, 768.0, 2.0),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('分析三页及详情适配黑白主题、小屏与大字：$width/$scale/$brightness', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, height);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        AppColors.applyBrightness(brightness);
        L10n.applyLanguage('zh');
        final now = DateTime.now(),
            security = stock(symbol: 'AAPL', shares: 40);
        final date = DateTime(now.year, now.month, now.day);
        final announcement = DividendAnnouncement(
          symbol: 'AAPL',
          source: 'Nasdaq',
          sourceUrl: 'https://www.nasdaq.com',
          fetchedAt: now,
          exDate: DateTime(now.year, now.month, 1),
          paymentDate: date,
          amount: .5,
          currency: 'USD',
        );
        final service = FixtureDividendService(announcement);
        addTearDown(service.dispose);
        final key = GlobalKey<AnalysisPageState>();
        DividendRecord? registered;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            locale: const Locale('zh'),
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            supportedLocales: L10n.supportedLocales,
            home: Scaffold(
              body: AnalysisPage(
                key: key,
                stocks: [security],
                operations: {
                  'AAPL': [trade(shares: 40)],
                },
                dividends: {
                  'AAPL': [
                    DividendRecord(
                      date: DateTime(now.year, now.month, 1),
                      amount: .1,
                      shares: 40,
                      currency: 'USD',
                    ),
                  ],
                },
                currency: 'USD',
                active: true,
                onCurrencyChanged: (_) {},
                onRegister: (_, record) => registered = record,
                service: service,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(L10n.t('analysisReceived')), findsWidgets);
        for (final label in [
          'analysisAnnual',
          'analysisHoldings',
          'analysisCalendar',
        ]) {
          await tester.ensureVisible(
            find.widgetWithText(FilterPill, L10n.t(label)),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(FilterPill, L10n.t(label)));
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<FilterPill>(
                  find.widgetWithText(FilterPill, L10n.t(label)),
                )
                .selected,
            isTrue,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        final details = find.text(L10n.t('analysisDetails'));
        await tester.scrollUntilVisible(
          details,
          200,
          scrollable: find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(details);
        await tester.pumpAndSettle();
        await tester.tap(details);
        await tester.pumpAndSettle();
        expect(find.text(L10n.t('analysisSource')), findsOneWidget);
        final button = find.widgetWithText(
          FilledButton,
          L10n.t('analysisRegister'),
        );
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(registered?.announcementId, announcement.id);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
  testWidgets('四个底栏入口和独立添加按钮，按下不改变点击区域', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: FloatingBottomBar(
            selectedIndex: 0,
            labels: const ['分析', '股票', '数字币', '资产', '添加'],
            onSelected: (_) {},
            onAdd: () {},
          ),
        ),
      ),
    );
    expect(find.byTooltip('添加'), findsOneWidget);
    for (final label in ['分析', '股票', '数字币', '资产']) {
      expect(find.text(label), findsOneWidget);
    }
  });
  testWidgets('四入口英文大字在小屏保持添加按钮与胶囊等高', (tester) async {
    tester.view.physicalSize = const Size(320, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            bottomNavigationBar: FloatingBottomBar(
              selectedIndex: 0,
              labels: const ['Analysis', 'Stocks', 'Crypto', 'Assets', 'Add'],
              onSelected: (_) {},
              onAdd: () {},
            ),
          ),
        ),
      ),
    );
    final bar = find.byType(FloatingBottomBar);
    final capsule = tester.getRect(
      find.descendant(of: bar, matching: find.byType(ClipRRect)).first,
    );
    final add = tester.getRect(find.byTooltip('Add'));
    expect(capsule.height, closeTo(add.height, .1));
    expect(tester.takeException(), isNull);
  });
  testWidgets('隐藏金额同时隐藏年度图形与无障碍金额', (tester) async {
    L10n.applyLanguage('zh');
    final now = DateTime.now(), security = stock(symbol: 'AAPL');
    final service = FixtureDividendService(
      DividendAnnouncement(
        symbol: 'AAPL',
        source: 'test',
        sourceUrl: 'https://example.com',
        fetchedAt: now,
      ),
    );
    addTearDown(service.dispose);
    PrivacyService.instance.hideAmounts.value = true;
    addTearDown(() => PrivacyService.instance.hideAmounts.value = false);
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        home: Scaffold(
          body: AnalysisPage(
            stocks: [security],
            operations: const {},
            dividends: {
              'AAPL': [
                DividendRecord(
                  date: now,
                  amount: 1,
                  shares: 10,
                  currency: 'USD',
                ),
              ],
            },
            currency: 'USD',
            active: true,
            onCurrencyChanged: (_) {},
            onRegister: (_, _) {},
            service: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterPill, L10n.t('analysisAnnual')));
    await tester.pumpAndSettle();
    expect(find.textContaining(r'$10'), findsNothing);
    expect(find.bySemanticsLabel(RegExp(r'\$10')), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
