import 'package:assets/widgets/common/action_sheet.dart';
import 'package:assets/ai/feeds/company_agents.dart';
import 'package:assets/widgets/asset/asset_activity_page.dart';
import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/widgets/analysis/analysis_page.dart';
import 'package:assets/widgets/asset/asset_details.dart';
import 'package:flutter/services.dart';
import 'package:assets/widgets/explore/explore_page.dart';

import 'support/pro_fixtures.dart';

import 'package:flutter/foundation.dart';

import 'support/material_finders.dart';

import 'package:assets/services/settings_service.dart';
import 'package:assets/services/demo/demo_portfolio.dart';
import 'package:assets/services/icloud_storage.dart';

import 'dart:io';

import 'package:assets/widgets/stock/stock_card.dart';

import 'package:assets/main.dart';
import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/demo_scope.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async {
    storage = await initializeTestStorage();
    // 避免资源加载跨用例依赖已销毁的 FakeAsync。
    expect(await CompanyAgent.load(), isNotEmpty);
    // 设置写入队列在真实事件循环初始化，不能跨用例保留已销毁 FakeAsync 的 Future。
    await SettingsService.reload();
  });
  tearDownAll(() => storage.deleteSync(recursive: true));

  Future<void> drainStorage(WidgetTester tester) async {
    var idle = 0;
    for (var attempt = 0; attempt < 1000 && idle < 5; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 10));
      idle = IcloudStorage.hasPendingStorageWork ? 0 : idle + 1;
    }
    expect(IcloudStorage.hasPendingStorageWork, isFalse);
  }

  test('钱包视图保存后重新加载，连续切换以最后选择为准', () async {
    await SettingsService.setWalletShowsCrypto(true);
    await SettingsService.reload();
    expect(await SettingsService.walletShowsCrypto(), isTrue);
    await Future.wait([
      for (final value in [false, true, false])
        SettingsService.setWalletShowsCrypto(value),
    ]);
    await SettingsService.reload();
    expect(await SettingsService.walletShowsCrypto(), isFalse);
  });

  testWidgets('手动语言与跟随系统原地切换股票金额格式', (tester) async {
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final device = L10n.deviceLocale;
    final language = L10n.followSystem ? L10n.langSystem : L10n.currentLang;
    addTearDown(() {
      L10n.deviceLocale = device;
      L10n.applyLanguage(language);
    });
    L10n.deviceLocale = const Locale('en', 'US');
    L10n.applyLanguage('zh');
    final sample = DemoPortfolio(DateTime(2026, 12, 23));
    addTearDown(sample.crypto.dispose);
    addTearDown(sample.dividendEstimatesRevision.dispose);
    await tester.pumpWidget(DemoScope(portfolio: sample, child: const MyApp()));
    await tester.pumpAndSettle();
    final prefix = find.textContaining(RegExp(r'^\$\d'));
    final suffix = find.textContaining('\u00a0\$');
    expect(prefix, findsWidgets);
    tester.platformDispatcher.localesTestValue = [const Locale('en', 'DE')];
    await tester.pumpAndSettle();
    expect(prefix, findsWidgets);
    for (final choice in ['de', 'en', L10n.langSystem, 'en', L10n.langSystem]) {
      L10n.applyLanguage(choice);
      await tester.pumpAndSettle();
      expect(choice == 'en' ? prefix : suffix, findsWidgets);
      expect(
        tester
            .widget<FloatingBottomBar>(find.byType(FloatingBottomBar))
            .selectedIndex,
        2,
      );
    }
    tester.platformDispatcher.localesTestValue = [const Locale('en', 'US')];
    await tester.pumpAndSettle();
    expect(prefix, findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('资讯提醒在编辑页上打开，返回保留原页面', (tester) async {
    await setTestPro();
    addTearDown(() => setTestPro(enabled: false));
    const channel = MethodChannel('org.bitlap.assets/widget-navigation');
    final messenger = tester.binding.defaultBinaryMessenger;
    String? pending;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final value = pending;
      pending = null;
      return value;
    });
    await tester.pumpWidget(const MyApp());
    await tester.pump();
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('draft')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    pending = 'explore:feed:opaque';
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('openDestination')),
      null,
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final page = tester.widget<ExplorePage>(find.byType(ExplorePage));
    expect(page.alert, (reports: false, key: 'opaque'));
    expect(page.destinationOnly, isTrue);
    nav.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('draft'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
    await drainStorage(tester);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('钱包视图切换旁可查已删除银行卡的变动，仍有其他资产时也能打开', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final sample = DemoPortfolio(DateTime.now());
    addTearDown(sample.crypto.dispose);
    addTearDown(sample.dividendEstimatesRevision.dispose);
    final active = CashAccount(id: 'active', name: 'Savings', balance: 500);
    await sample.saveAssets([
      active,
      CashAccount(
        id: 'closed',
        institutionId: 'CMB',
        name: 'Closed bank',
        balance: 50,
      ),
    ]);
    await sample.saveAssets([active]);
    await tester.pumpWidget(DemoScope(portfolio: sample, child: const MyApp()));
    await tester.pumpAndSettle();
    final bar = tester.widget<FloatingBottomBar>(
      find.byType(FloatingBottomBar),
    );
    bar.onSelected(3);
    await tester.pumpAndSettle();
    final history = find.byKey(const ValueKey('wallet-all-activity'));
    expect(
      tester.getRect(history).left,
      tester.getRect(find.byKey(const ValueKey('wallet-view'))).right,
    );
    await tester.tap(history);
    await tester.pumpAndSettle();
    final page = find.byType(AssetActivityPage);
    expect(tester.widget<AssetActivityPage>(page).account, isNull);
    expect(
      tester
          .widget<AppFilterDropdown<int>>(find.byType(AppFilterDropdown<int>))
          .value,
      0,
    );
    final filter = tester.widget<AppFilterDropdown<String>>(
      find.byType(AppFilterDropdown<String>),
    );
    expect(
      filter.items.map((it) => it.value),
      containsAll(['active', 'closed']),
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('wallet-view')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('分析页的定期入口定位到钱包中对应的单笔资产', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final sample = DemoPortfolio(DateTime.now());
    addTearDown(sample.crypto.dispose);
    addTearDown(sample.dividendEstimatesRevision.dispose);
    final deposit = (await sample.loadAssets()).whereType<TimeDeposit>().first;
    await tester.pumpWidget(DemoScope(portfolio: sample, child: const MyApp()));
    await tester.pumpAndSettle();
    final bar = tester.widget<FloatingBottomBar>(
      find.byType(FloatingBottomBar),
    );
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingBottomBar),
        matching: find.text(bar.labels[1]),
      ),
    );
    await tester.pumpAndSettle();
    final analysis = tester.widget<AnalysisPage>(
      find.byType(AnalysisPage, skipOffstage: false),
    );
    analysis.onDeposit!(deposit.id);
    await tester.pumpAndSettle();
    expect(
      tester.widget<AssetDetails>(find.byType(AssetDetails)).asset.id,
      deposit.id,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final size in [const Size(390, 844), const Size(1024, 768)]) {
    testWidgets(
      '投研独立入口和钱包切换 $size',
      (tester) async {
        final sample = DemoPortfolio(DateTime(2026, 12, 23));
        addTearDown(sample.crypto.dispose);
        addTearDown(sample.dividendEstimatesRevision.dispose);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(
          DemoScope(portfolio: sample, child: const MyApp()),
        );
        await tester.pumpAndSettle();
        final bar = find.byType(FloatingBottomBar);
        Future<void> open(int i) async {
          final tabs = tester.widget<FloatingBottomBar>(bar);
          expect(tabs.labels[0], L10n.stockResearchLabel);
          await tester.tap(
            find.descendant(of: bar, matching: find.text(tabs.labels[i])),
          );
          await tester.pumpAndSettle();
        }

        expect(find.byKey(const ValueKey('stock-explore')), findsNothing);
        await open(0);
        expect(find.byKey(const ValueKey('latest-report')), findsOneWidget);
        expect(find.byKey(const ValueKey('explore-back')), findsNothing);
        await open(3);
        final button = find.byKey(const ValueKey('wallet-switch'));
        expect(button, findsOneWidget);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(find.text(L10n.t('cryptoSpot')), findsWidgets);
        await open(2);
        await open(3);
        expect(find.text(L10n.t('cryptoSpot')), findsWidgets);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('wallet-cash-0')), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.iOS,
        TargetPlatform.android,
      }),
    );
  }
  testWidgets('更多首项打开投研草稿，取消返回原持仓且不创建智能体', (tester) async {
    final sample = DemoPortfolio(DateTime(2026, 12, 23), seed: 31);
    addTearDown(sample.crypto.dispose);
    addTearDown(sample.dividendEstimatesRevision.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(DemoScope(portfolio: sample, child: const MyApp()));
    await tester.pumpAndSettle();
    final card = tester.widget<StockCard>(find.byType(StockCard).first);
    card.onExpandTap();
    await tester.pumpAndSettle();
    final more = find.text(L10n.t('stockMore')).first;
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    final action = find.text(L10n.t('researchStock'));
    expect(
      tester.getCenter(action).dy,
      lessThan(
        tester.getCenter(find.text(L10n.t('opChangeAssignedAccount'))).dy,
      ),
    );
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('agentName')), findsWidgets);
    expect(find.textContaining(card.stock.symbol), findsWidgets);
    expect(
      tester
          .widget<FloatingBottomBar>(
            find.byType(FloatingBottomBar, skipOffstage: false),
          )
          .selectedIndex,
      0,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FloatingBottomBar>(find.byType(FloatingBottomBar))
          .selectedIndex,
      2,
    );
    expect(
      tester.widget<StockCard>(find.byType(StockCard).first).isExpanded,
      isTrue,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('演示首页启动加密货币查询时同步更新加载状态', (tester) async {
    final sample = DemoPortfolio(DateTime(2026, 12, 23));
    try {
      await tester.pumpWidget(
        DemoScope(portfolio: sample, child: const MyApp()),
      );
      await tester.pumpAndSettle();
      expect(find.byType(FloatingBottomBar), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      sample.crypto.dispose();
      sample.dividendEstimatesRevision.dispose();
    }
  });

  for (final (theme, width, height, inset, scale) in [
    ('light', 390.0, 844.0, 34.0, 1.0),
    ('dark', 390.0, 844.0, 34.0, 2.0),
    ('light', 1024.0, 1366.0, 20.0, 1.0),
    ('dark', 844.0, 390.0, 21.0, 1.0),
    ('light', 375.0, 667.0, 0.0, 1.0),
  ]) {
    testWidgets('真实首页底栏不重复叠加安全区：$width/$height/$inset/$scale', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = Size(width, height);
      tester.view.devicePixelRatio = 1;
      tester.view.viewPadding = FakeViewPadding(bottom: inset);
      tester.view.padding = FakeViewPadding(bottom: inset);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewPadding();
        tester.view.resetPadding();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      AppTheme.apply(theme);
      L10n.applyLanguage('zh');
      await tester.pumpWidget(const MyApp());
      for (var i = 0; i < 25; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }
      final bar = find.byType(FloatingBottomBar);
      final capsule = tester.getRect(
        find.descendant(of: bar, matching: find.byType(ClipRRect)).first,
      );
      final add = tester.getRect(
        findTooltip(
          width >= 600 && height >= 600
              ? BottomAddAction.stock.label
              : AppConfig.btnAdd,
        ),
      );
      final gap = height - capsule.bottom;
      expect(add.bottom, closeTo(capsule.bottom, .1));
      if (inset > 0) {
        expect(gap, greaterThanOrEqualTo(12));
        expect(gap, lessThan(inset));
      } else {
        expect(gap, closeTo(8, .1));
      }
      expect(tester.takeException(), isNull);
      // 先销毁真实首页，再推进时间，清理首页初始化的延迟刷新。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
      await drainStorage(tester);
    });
  }

  for (final (theme, width, scale, reduceMotion) in [
    ('light', 390.0, 1.0, false),
    ('dark', 390.0, 1.0, false),
    ('light', 1024.0, 2.0, false),
    ('dark', 1024.0, 2.0, false),
    ('light', 390.0, 1.0, true),
    ('dark', 390.0, 1.0, true),
  ]) {
    testWidgets('跨页切换不回跳，连点与手势同步：$theme/$width/$scale/$reduceMotion', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = Size(width, 1200);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: reduceMotion);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      });
      AppTheme.apply(theme);
      L10n.applyLanguage('zh');
      await tester.pumpWidget(const MyApp());
      // 等待真实首页的本地数据读取，避免卸载后仍有异步页面更新。
      for (var i = 0; i < 25; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }
      FloatingBottomBar bar() => tester.widget(find.byType(FloatingBottomBar));
      Future<void> select(int index) async {
        final label = bar().labels[index];
        await tester.tap(
          find.descendant(
            of: find.byType(FloatingBottomBar),
            matching: find.text(label),
          ),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }

      Future<void> staysSelected(int index) async {
        for (var frame = 0; frame < 25; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(bar().selectedIndex, index, reason: 'frame $frame');
        }
      }

      await select(3);
      await staysSelected(3);
      await select(1);
      await staysSelected(1);
      final inner = find.byKey(const ValueKey('analysis-pages'));
      double tabIndex() => tester.widget<PageView>(inner).controller!.page!;
      for (final index in [1, 2, 3, 4, 3, 4, 5]) {
        final start = index == 4 && width >= 840
            ? tester.getCenter(find.byKey(const ValueKey('analysisAnnual')))
            : tester.getCenter(inner);
        await tester.dragFrom(
          start,
          Offset(width * (index > tabIndex() ? -.78 : .78), 0),
        );
        await staysSelected(1);
        await tester.pump(const Duration(seconds: 1));
        expect(tabIndex(), closeTo(index, .001));
      }
      await tester.drag(inner, Offset(-width * .78, 0));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(bar().selectedIndex, 2);
      await select(1);
      await staysSelected(1);
      expect(tabIndex(), 0);
      // 已在分析页时，重复点底部分析也回到第一项。
      await tester.drag(inner, Offset(-width * .78, 0));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(tabIndex(), 1);
      await select(1);
      await staysSelected(1);
      expect(tabIndex(), 0);
      tester.widget<PageView>(inner).controller!.jumpToPage(5);
      await tester.pump();
      expect(tabIndex(), 5);
      // 再从最右侧滑进股票。反向拖动一开始就显示总览，
      // 不能先看到上一页的股息记录，再等到主导航切换后重置。
      final appPages = find.byKey(const ValueKey('app-pages'));
      await tester.drag(inner, Offset(-width * .78, 0));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(bar().selectedIndex, 2);
      final returning = await tester.startGesture(tester.getCenter(appPages));
      await returning.moveBy(const Offset(24, 0));
      await returning.moveBy(Offset(width * .32, 0));
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        tester.widget<PageView>(appPages).controller!.page,
        inExclusiveRange(1.5, 2),
      );
      expect(tabIndex(), 0);
      await returning.moveBy(Offset(width * .45, 0));
      await returning.up();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(bar().selectedIndex, 1);
      expect(tabIndex(), 0);
      // 动画中途开始拖动后，按钮应回到手势最终停留的页面。
      await select(3);
      await tester.pump(const Duration(milliseconds: 80));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('app-pages'))),
      );
      await gesture.moveBy(Offset(width * .4, 0));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.up();
      await tester.pump(const Duration(seconds: 1));
      expect(
        bar().selectedIndex,
        tester
            .widget<PageView>(find.byKey(const ValueKey('app-pages')))
            .controller!
            .page!
            .round(),
      );

      // 重复点击正在切入的目标不应让选中项回跳。
      await select(1);
      await staysSelected(1);
      await select(3);
      await tester.pump(const Duration(milliseconds: 40));
      await select(3);
      await staysSelected(3);
      for (var i = 0; i < 15; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }
      final sheet = find.widgetWithText(
        AppActionSheet,
        AssetConfig.titleAddAsset,
      );
      final centerAdd = find.widgetWithText(
        FilledButton,
        AssetConfig.titleAddAsset,
      );
      for (final entry in [
        findTooltip(
          width >= 600 ? AssetConfig.titleAddAsset : AppConfig.btnAdd,
        ),
        centerAdd,
      ]) {
        await tester.tap(entry);
        await tester.pump();
        // 文件锁重试同时需要真实 IO 与测试时钟推进；等待可见结果而非固定帧数。
        for (
          var attempt = 0;
          attempt < 1000 && sheet.evaluate().isEmpty;
          attempt++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 10));
        }
        expect(sheet, findsOneWidget);
        expect(centerAdd, findsNothing);
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.byIcon(Icons.close));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));

        expect(centerAdd, findsOneWidget);
      }
      await select(1);
      await staysSelected(1);
      await select(3);
      await tester.pump(const Duration(milliseconds: 80));
      await select(1);
      await tester.pump(const Duration(milliseconds: 40));
      await select(0);
      await staysSelected(0);

      await tester.drag(
        find.byKey(const ValueKey('app-pages')),
        Offset(-width * .8, 0),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(bar().selectedIndex, 1);
      await tester.drag(
        find.byKey(const ValueKey('app-pages')),
        Offset(width * .8, 0),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(bar().selectedIndex, 0);
      expect(tester.takeException(), isNull);
      // 页面在动画中销毁时，旧的异步回调不能再次更新状态。
      await select(3);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
      await drainStorage(tester);
    });
  }
}
