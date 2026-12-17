import 'dart:io';
import 'package:assets/config/app_config.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/services/pro_service.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/main.dart' as app;
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:assets/widgets/common/demo_scope.dart';
import 'package:assets/widgets/stock/company_action_notice.dart';
import 'package:assets/widgets/stock/stock_list_header.dart';
import 'package:assets/widgets/stock/stock_portfolio_page.dart';
import 'package:assets/widgets/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets(
    'first use, practice dividend, exit and reopen',
    (tester) async {
      if (!const bool.fromEnvironment('GUIDE_CAPTURE')) {
        fail('Dedicated empty simulator only');
      }
      final dir = await getApplicationDocumentsDirectory();
      await SettingsService.setSyncSettings(false);
      L10n.applyLanguage('zh');
      AppConfig.appVersion = (await PackageInfo.fromPlatform()).version;
      final originalPro = ProService.instance.isPro;
      Future<void> wait([int ms = 680]) async {
        await tester.pump();
        await Future<void>.delayed(Duration(milliseconds: ms));
        await tester.pump();
      }

      Future<void> capture(String name) async {
        await wait(350);
        final marker = File('${dir.path}/guide-ready');
        await marker.writeAsString(name, flush: true);
        for (var i = 0; i < 100 && await marker.exists(); i++) {
          await wait(100);
        }
      }

      Future<void> tap(Finder f) async {
        expect(f, findsWidgets);
        await tester.tap(f.first);
        await wait();
      }

      Future<void> tab(String text) => tap(
        find.descendant(
          of: find.byType(FloatingBottomBar),
          matching: find.text(text),
        ),
      );
      Future<void> openSettings() async {
        await tap(find.byKey(const ValueKey('home-actions-menu')));
        await tap(find.text('系统设置'));
        await tester.scrollUntilVisible(
          find.text('使用指南'),
          300,
          scrollable: find
              .descendant(
                of: find.byType(SettingsPage),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await wait();
      }

      for (final theme in ['light', 'dark']) {
        AppTheme.apply(theme);
        await tester.pumpWidget(app.MyApp(key: UniqueKey(), firstUse: true));
        await wait(1400);
        await capture('$theme-guide');
        await tap(find.text('演示组合'));
        await wait(1500);
        await capture('$theme-stock');
        PrivacyService.instance.hideAmounts.value = true;
        await capture('$theme-privacy');
        expect(find.text('••••'), findsWidgets);
        PrivacyService.instance.hideAmounts.value = false;
        await wait();
        final state = tester.state<StockPortfolioPageState>(
          find.byType(StockPortfolioPage).last,
        );
        int receipts() =>
            state.dividendRecords.values.expand((rows) => rows).length;
        final before = receipts();
        // 随机仓位会改变按市值排序后的位置，先缩小范围，确保当天的公告已构建。
        await tap(
          find.descendant(
            of: find.byType(StockListHeader),
            matching: find.text(L10n.t('marketNASDAQ')),
          ),
        );
        final due = find.byWidgetPredicate(
          (w) =>
              w is CompanyActionNotice &&
              w.item.id.startsWith('dividend/') &&
              DateUtils.isSameDay(w.item.date, DateTime.now()),
        );
        await tester.ensureVisible(due.first);
        await wait();
        await tap(due);
        await capture('$theme-detail');
        await tap(find.text('登记到账'));
        await capture('$theme-register');
        await tap(find.text('保存'));
        await wait(2000);
        expect(receipts(), before + 1);
        await tab('分析');
        await capture('$theme-calendar');
        await tab('数字币');
        await capture('$theme-crypto');
        await tab('资产');
        await capture('$theme-assets');
        await tap(find.text('退出并清除').hitTestable());
        await capture('$theme-exit');
        await wait(1900);
        expect(find.byType(DemoScope), findsNothing);
        expect((await IcloudStorage.loadStockSnapshot()).stocks, isEmpty);
        expect((await IcloudStorage.loadAssets()).isEmpty, isTrue);
        await openSettings();
        await capture('$theme-settings');
        await tap(find.text('使用指南'));
        await wait();
        await capture('$theme-reopen');
        await tap(find.text('添加现金'));
        await wait();
        await capture('$theme-cash');
        await tester.pumpWidget(const SizedBox.shrink());
        await wait();
      }
      // An existing account must stay intact when the guide is reopened.
      final existing = CashAccount(
        id: 'guide-existing',
        name: 'Personal',
        balance: 42,
      );
      await IcloudStorage.saveAssets([existing], requireSuccess: true);
      final originalActivity = await IcloudStorage.loadAssetActivity();
      await tester.pumpWidget(app.MyApp(key: UniqueKey(), firstUse: true));
      await wait(1500);
      expect(find.text('开始使用 iAssets'), findsNothing);
      await openSettings();
      await tap(find.text('使用指南'));
      await tap(find.text('演示组合'));
      final portfolio = tester
          .widget<DemoScope>(find.byType(DemoScope))
          .portfolio;
      expect(
        (await portfolio.loadStockSnapshot()).dividends.values,
        everyElement(hasLength(5)),
      );
      await tab('资产');
      expect(find.text('Personal'), findsNothing);
      await portfolio.saveAssets([]);
      await tap(find.text('退出并清除').hitTestable());
      await wait();
      final cash = (await IcloudStorage.loadAssets()).single as CashAccount;
      expect(cash.id, existing.id);
      expect(cash.balance, 42);
      expect(
        (await IcloudStorage.loadAssetActivity()).map((e) => e.id),
        originalActivity.map((e) => e.id),
      );
      expect(ProService.instance.isPro, originalPro);
      expect(await SettingsService.getDefaultCurrency(), isNull);
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
