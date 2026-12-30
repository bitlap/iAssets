import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/asset/asset_movement_sheet.dart';
import 'package:assets/widgets/common/record_card_frame.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/summary_metric.dart';
import 'package:assets/widgets/asset/wallet_account.dart';
import 'package:assets/models/asset_activity.dart';
import 'package:assets/widgets/asset/currency_distribution.dart';
import 'package:assets/utils/currency_util.dart';
import 'package:assets/services/settings_service.dart';

import 'support/core_fixtures.dart';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/services/demo/demo_portfolio.dart';
import 'package:assets/widgets/asset/assets_page.dart';
import 'package:assets/widgets/asset/wallet_card.dart';
import 'package:assets/widgets/common/demo_scope.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final storage = await initializeTestStorage();
    addTearDown(() => storage.deleteSync(recursive: true));
  });
  test('同机构按原币合计，转账按历史快照归属双方', () {
    CashAccount cash(String id, String? bank, [String currency = 'USD']) =>
        CashAccount(
          id: id,
          institutionId: bank,
          name: 'Same',
          balance: 21,
          currency: currency,
        );
    final a = cash('1', 'CMB'), b = cash('2', 'CMB'), c = cash('3', 'CHASE');
    final accounts = WalletAccount.group([
      a,
      b,
      c,
      cash('4', null),
      cash('5', null),
    ]);
    expect(accounts, hasLength(4));
    expect(accounts.first.valuation('CNY'), (currency: 'USD', balance: 42.0));
    final transfer = AssetActivity(
      id: 't',
      assetId: a.id,
      action: 'transfer',
      time: DateTime.now(),
      before: a.toJson(),
      after: a.toJson(),
      destinationAfter: c.toJson(),
      destinationBefore: c.toJson(),
      movementAmount: '5',
    );
    expect(
      accounts.where((w) => w.includes(transfer)),
      orderedEquals(accounts.take(2)),
    );
    final deletion = AssetActivity(
      id: 'd',
      assetId: 'old',
      action: 'delete',
      time: DateTime.now(),
      before: cash('old', 'CMB').toJson(),
    );
    expect(accounts.where((w) => w.includes(deletion)).single, accounts.first);
    expect(WalletAccount.group([b]).single.id, accounts.first.id);
  });
  test('按同币种合计的折算价值选择账户币种，全部资产按选中币种汇总', () {
    CashAccount cash(String id, String code, double amount) => CashAccount(
      id: id,
      institutionId: 'CMB',
      currency: code,
      balance: amount,
    );
    final usd = cash('1', 'USD', 100);
    final cny = cash('2', 'CNY', 420);
    final cny2 = cash('3', 'CNY', 350);
    final hkd = cash('4', 'HKD', 80);
    final one = WalletAccount.group([cny, usd]).single;
    expect(one.valuation('CNY'), (currency: 'USD', balance: 160.0));
    final many = WalletAccount.group([usd, cny, cny2, hkd]).single;
    expect(many.valuation('USD'), (currency: 'CNY', balance: 1540.0));
    expect(many.valuation('XXX'), many.valuation('USD'));
    expect(
      WalletAccount.group([hkd, cny2, cny, usd]).single.valuation('EUR'),
      many.valuation('USD'),
    );
    final tied = WalletAccount.group([usd, cash('5', 'CNY', 700)]).single;
    expect(tied.valuation('USD'), (currency: 'USD', balance: 200.0));
    expect(tied.valuation('CNY'), (currency: 'CNY', balance: 1400.0));
    expect(
      WalletAccount.group([usd, cash('6', 'XXX', 50)]).single
          .valuation('USD')
          .balance
          .isNaN,
      isTrue,
    );
  });
  test('钱包显示偏好在重新读取设置后保留', () async {
    const values = {
      'groups': '["banks","other","brokerage"]',
      'items.banks': '["b","a"]',
      'view': 'list',
      'face.institution:CMB': 'jade',
    };
    await SettingsService.saveWalletPreferences({
      ...values,
      'banks': 'Savings',
      'brokerage': 'Trading',
      'other': 'Travel',
    });
    await SettingsService.reload();
    expect(await SettingsService.walletPreferences(), values);
  });

  testWidgets('窄屏大字和从右到左的布局可以显示长名称与金额', (tester) async {
    for (final list in [true, false]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                child: SizedBox(
                  width: 300,
                  child: WalletCard(
                    asset: CashAccount(
                      id: 'other',
                      name: 'Cash',
                      institutionId: 'CMB',
                    ),
                    name: 'A very long bank account name',
                    amount: 'HKD 10,000,000.00',
                    categoryCountLabel: 'Asset categories · 1',
                    assetCountLabel: 'Asset count · 1',
                    onTap: () {},
                    face: WalletFace.ruby,
                    list: list,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    }
  });

  test('按机构区分证券、银行和其他，不根据资产名称推断', () {
    WalletGroup classify(String? id) =>
        WalletGroup.of(CashAccount(id: 'x', name: 'Bank', institutionId: id));
    expect(classify('IBKR'), WalletGroup.brokerage);
    expect(classify('CMB'), WalletGroup.banks);
    for (final id in ['WECHATPAY', 'unknown', null]) {
      expect(classify(id), WalletGroup.other);
    }
  });
  testWidgets('卡片与列表展示同一批资产，大类名称固定，管理模式可以返回', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1600);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final demo = DemoPortfolio(DateTime.now(), seed: 42);
    addTearDown(demo.crypto.dispose);
    await demo.saveAssets([
      CashAccount(
        id: 'broker',
        institutionId: 'IBKR',
        name: 'Cash',
        balance: 100,
      ),
      CashAccount(
        id: 'bank',
        institutionId: 'CMB',
        name: 'Salary',
        balance: 320,
      ),
      CashAccount(
        id: 'savings',
        institutionId: 'CMB',
        name: 'Savings deposit',
        balance: 150,
      ),
      CashAccount(id: 'other', name: 'Travel', balance: 215),
    ]);
    await tester.pumpWidget(
      DemoScope(
        portfolio: demo,
        child: const MaterialApp(
          home: Scaffold(
            body: AssetsPage(wallet: true, stockTotalValue: 0, currency: 'USD'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder keyed(String key) => find.byKey(ValueKey(key));
    void verifyCounts() {
      expect(
        find.text(L10n.t('assetCountLabel').replaceAll('{count}', '2')),
        findsOneWidget,
      );
      expect(
        find.text(L10n.t('assetCountLabel').replaceAll('{count}', '1')),
        findsNWidgets(2),
      );
      expect(find.textContaining('Salary'), findsNothing);
      expect(find.textContaining('Savings deposit'), findsNothing);
    }

    expect(find.byType(WalletCard), findsNWidgets(3));
    verifyCounts();
    expect(find.byType(RecordCardFrame), findsNothing);
    await tester.tap(keyed('wallet-view'));
    await tester.pumpAndSettle();
    verifyCounts();
    expect(find.byType(RecordCardFrame), findsNWidgets(3));
    expect(
      find.descendant(
        of: keyed('wallet-bank'),
        matching: find.byType(RecordCardFrame),
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widgetList<WalletCard>(find.byType(WalletCard))
          .every((c) => c.list),
      isTrue,
    );
    for (final group in WalletGroup.values) {
      expect(find.text(L10n.t(group.label)), findsOneWidget);
      expect(keyed('rename-${group.name}'), findsNothing);
    }
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    expect(
      (await demo.loadAssets()).where((a) => a.id == 'bank').single.name,
      'Salary',
    );
    await tester.tap(keyed('wallet-manage'));
    await tester.pumpAndSettle();
    expect(find.byType(WalletCard), findsNothing);
    expect(
      find.descendant(
        of: keyed('section_cash'),
        matching: find.byType(RecordCardFrame),
      ),
      findsOneWidget,
    );
    if (keyed('asset_bank').evaluate().isEmpty) {
      await tester.tap(keyed('section_cash'));
      await tester.pumpAndSettle();
    }
    final handle = find.descendant(
      of: keyed('asset_bank'),
      matching: find.byIcon(Icons.drag_indicator),
    );
    expect(tester.widget<Icon>(handle).color, AppColors.iconMuted);
    final frame = find.ancestor(
      of: handle,
      matching: find.byType(RecordCardFrame),
    );
    expect(tester.widget<RecordCardFrame>(frame).accent, isNull);
    expect(
      find.ancestor(
        of: handle,
        matching: find.byType(ReorderableDragStartListener),
      ),
      findsNothing,
    );
    expect(
      find.ancestor(
        of: handle,
        matching: find.byType(ReorderableDelayedDragStartListener),
      ),
      findsOneWidget,
    );
    await tester.tap(keyed('wallet-manage'));
    await tester.pumpAndSettle();
    await tester.tap(keyed('wallet-bank'));
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('walletDetails')), findsOneWidget);
    expect(
      find.descendant(
        of: keyed('wallet-bank'),
        matching: find.text(
          L10n.t('walletCategoryCount').replaceAll('{count}', '1'),
        ),
      ),
      findsOneWidget,
    );
    expect(keyed('wallet-member-savings'), findsOneWidget);
    expect(
      find.descendant(
        of: keyed('wallet-member-savings'),
        matching: find.byType(RecordCardFrame),
      ),
      findsOneWidget,
    );
    expect(keyed('wallet-member-broker'), findsNothing);
    expect(find.byIcon(Icons.palette_outlined), findsOneWidget);
    await tester.tap(keyed('walletFace'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CircleAvatar).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(L10n.t('assetCategorySave')).last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<WalletCard>(keyed('wallet-bank')).face,
      WalletFace.values.last,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    final row = find.descendant(
      of: keyed('wallet-bank'),
      matching: find.byType(RecordCardFrame),
    );
    final rowFrame = tester.widget<Container>(
      find.descendant(of: row, matching: find.byType(Container)).first,
    );
    expect((rowFrame.decoration as BoxDecoration).color, AppColors.surface);
    await tester.tap(keyed('wallet-bank'));
    await tester.pumpAndSettle();
    await tester.tap(keyed('walletFace'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(L10n.t('marketHoursReset')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(L10n.t('assetCategorySave')).last);
    await tester.pumpAndSettle();
    final restored = tester.widget<WalletCard>(keyed('wallet-bank'));
    expect(restored.face, WalletFace.forId(restored.asset.institutionId));
    await tester.tap(keyed('wallet-member-bank'));
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('assetEdit')), findsOneWidget);
    await tester.tap(find.text(L10n.t('movementTitle')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AssetMovementSheet>(find.byType(AssetMovementSheet))
          .initialAsset
          .id,
      'bank',
    );
  });
  testWidgets('钱包单独计价，两级拖动顺序在卡片与列表之间共享', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(410, 1700);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final demo = DemoPortfolio(DateTime.now(), seed: 42);
    addTearDown(demo.crypto.dispose);
    await demo.saveAssets([
      CashAccount(
        id: 'a',
        institutionId: 'IBKR',
        name: 'Trading',
        currency: 'USD',
        balance: 10,
      ),
      CashAccount(
        id: 'b',
        institutionId: 'CMB',
        name: 'Savings',
        currency: 'USD',
        balance: 20,
      ),
      CashAccount(
        id: 'c',
        institutionId: 'CCB',
        name: 'Salary',
        currency: 'USD',
        balance: 30,
      ),
      CashAccount(id: 'd', name: 'Other', currency: 'USD', balance: 40),
    ]);
    await tester.pumpWidget(
      DemoScope(
        portfolio: demo,
        child: const MaterialApp(
          home: Scaffold(
            body: AssetsPage(
              wallet: true,
              stockTotalValue: 500,
              cryptoTotalValue: 200,
              cryptoIncomplete: true,
              currency: 'USD',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder key(String id) => find.byKey(ValueKey('wallet-$id'));
    double y(String id) => tester.getTopLeft(key(id)).dy;
    Future<void> drag(String from, String to) async {
      final gesture = await tester.startGesture(tester.getCenter(key(from)));
      await tester.pump(const Duration(milliseconds: 650));
      final target = tester.getCenter(key(to));
      final initial = tester.getCenter(key(from));
      for (var step = 1; step <= 10; step++) {
        await gesture.moveTo(Offset.lerp(initial, target, step / 10)!);
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.pump(const Duration(milliseconds: 350));
      await gesture.up();
      await tester.pumpAndSettle();
    }

    final summary = find.byType(SummaryCardFrame);
    expect(
      find.descendant(of: summary, matching: find.text(L10n.t('walletTotal'))),
      findsOneWidget,
    );
    expect(
      find.descendant(of: summary, matching: find.byType(SummaryMetric)),
      findsNothing,
    );
    expect(find.text(CurrencyUtil.formatMoney(100, 'USD')), findsOneWidget);
    expect(find.text(L10n.t('cryptoTitle')), findsNothing);
    expect(find.byIcon(Icons.tune), findsNothing);
    expect(find.byIcon(Icons.category_outlined), findsOneWidget);
    await drag('group-banks', 'group-brokerage');
    expect(y('b'), lessThan(y('a')));
    await drag('b', 'c');
    expect(y('c'), lessThan(y('b')));
    await tester.tap(key('view'));
    await tester.pumpAndSettle();
    expect(y('c'), lessThan(y('b')));
    expect(y('b'), lessThan(y('a')));
    await drag('b', 'c');
    expect(y('b'), lessThan(y('c')));
    await drag('b', 'a');
    expect(y('b'), lessThan(y('c')));
    await drag('group-banks', 'group-other');
    expect(y('d'), lessThan(y('b')));
    await tester.tap(key('view'));
    await tester.pumpAndSettle();
    expect(y('d'), lessThan(y('b')));
    expect(y('b'), lessThan(y('c')));
    await tester.tap(find.text(L10n.t('assetPositionRatioLabel')));
    await tester.pumpAndSettle();
    final sheet = tester.widget<CurrencyDistribution>(
      find.byType(CurrencyDistribution),
    );
    expect(sheet.total, 100);
    expect(sheet.incomplete, isFalse);
    expect(sheet.groups.single.converted, 100);
    expect(sheet.groups.single.stocks, isEmpty);
    expect((await demo.loadAssets()).map((a) => a.id), ['a', 'b', 'c', 'd']);
  });

  testWidgets('宽屏选中首张卡，单笔明细可转存，换卡关闭上一笔详情', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(820, 1100);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final demo = DemoPortfolio(DateTime.now(), seed: 42);
    addTearDown(demo.crypto.dispose);
    await demo.saveAssets([
      TimeDeposit(
        id: 'due',
        institutionId: 'CMB',
        name: 'Deposit',
        principal: 100,
        startDate: DateTime(2020),
      ),
      CashAccount(
        id: 'next',
        institutionId: 'CHASE',
        name: 'Next',
        balance: 200,
      ),
    ]);
    await tester.pumpWidget(
      DemoScope(
        portfolio: demo,
        child: const MaterialApp(
          home: Scaffold(
            body: AssetsPage(wallet: true, stockTotalValue: 0, currency: 'USD'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder key(String id) => find.byKey(ValueKey('wallet-$id'));
    WalletCard selected() => tester
        .widgetList<WalletCard>(find.byType(WalletCard))
        .singleWhere((card) => card.selected);
    expect(key('more'), findsNothing);
    expect(key('collapse'), findsNothing);
    expect(find.byTooltip(L10n.t('walletFace')), findsOneWidget);
    expect(selected().asset.id, 'due');
    await tester.tap(key('member-due'));
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('depositRollover')), findsOneWidget);
    await tester.tap(key('next'));
    await tester.pumpAndSettle();
    expect(selected().asset.id, 'next');
    expect(key('member-next'), findsOneWidget);
    expect(find.text(L10n.t('depositRollover')), findsNothing);
    await tester.tap(key('view'));
    await tester.pumpAndSettle();
    expect(selected().asset.id, 'next');
    expect(selected().list, isTrue);
    tester.view.physicalSize = const Size(320, 780);
    await tester.pumpAndSettle();
    expect(key('member-next'), findsNothing);
    expect(
      tester
          .widgetList<WalletCard>(find.byType(WalletCard))
          .any((card) => card.selected),
      isFalse,
    );
  });

  testWidgets('整张卡面可见，最近变动可原地展开全部再收起', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 920);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final demo = DemoPortfolio(DateTime.now(), seed: 42);
    addTearDown(demo.crypto.dispose);
    for (var i = 1; i <= 5; i++) {
      await demo.saveAssets([
        CashAccount(id: 'first', name: 'A', currency: 'USD', balance: 10),
        CashAccount(
          id: 'sample',
          name: 'B',
          currency: 'USD',
          balance: i.toDouble(),
        ),
      ]);
    }
    await tester.pumpWidget(
      DemoScope(
        portfolio: demo,
        child: const MaterialApp(
          home: Scaffold(
            body: AssetsPage(wallet: true, stockTotalValue: 0, currency: 'USD'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder key(String id) => find.byKey(ValueKey('wallet-$id'));
    await tester.tap(key('sample'));
    await tester.pumpAndSettle();
    final card = tester.widget<WalletCard>(key('sample'));
    expect(card.previous, isNull);
    expect(tester.getTopLeft(key('sample')).dy, greaterThanOrEqualTo(16));
    final rows = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key as ValueKey<String>).value.startsWith('wallet-activity-'),
    );
    expect(rows, findsNWidgets(3));
    for (final count in [5, 3]) {
      await tester.ensureVisible(key('toggle-recent'));
      await tester.pumpAndSettle();
      await tester.tap(key('toggle-recent'));
      await tester.pumpAndSettle();
      expect(rows, findsNWidgets(count));
    }
  });

  testWidgets('多币种账户从单笔明细进入分类和资产变动', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 860);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final demo = DemoPortfolio(DateTime.now(), seed: 42);
    addTearDown(demo.crypto.dispose);
    await demo.saveAssets([
      CashAccount(
        id: 'one',
        institutionId: 'CMB',
        currency: 'USD',
        name: 'A',
        balance: 100,
      ),
      CashAccount(
        id: 'two',
        institutionId: 'CMB',
        currency: 'CNY',
        name: 'B',
        balance: 700,
      ),
    ]);
    await tester.pumpWidget(
      DemoScope(
        portfolio: demo,
        child: const MaterialApp(
          home: Scaffold(
            body: AssetsPage(wallet: true, stockTotalValue: 0, currency: 'USD'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder key(String id) => find.byKey(ValueKey('wallet-$id'));
    final route = ModalRoute.of(tester.element(key('one')));
    final before = tester.getTopLeft(key('one'));
    await tester.tap(key('one'));
    await tester.pumpAndSettle();
    expect(ModalRoute.of(tester.element(key('member-one'))), same(route));
    expect(key('history'), findsOneWidget);
    expect(key('more'), findsNothing);
    expect(key('collapse'), findsOneWidget);
    expect(find.byTooltip(L10n.t('walletFace')), findsOneWidget);
    await tester.timedDrag(
      key('one'),
      const Offset(0, 150),
      const Duration(milliseconds: 350),
    );
    await tester.pumpAndSettle();
    expect(key('member-one'), findsNothing);
    await tester.tap(key('one'));
    await tester.pumpAndSettle();
    await tester.tap(key('collapse'));
    await tester.pumpAndSettle();
    expect(key('member-one'), findsNothing);
    expect(tester.getTopLeft(key('one')), before);
    await tester.tap(key('one'));
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('movementTitle')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('wallet-member-one')));
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('assetCategoryMove')), findsOneWidget);
    expect(find.text(L10n.t('movementTitle')), findsOneWidget);
    expect(find.text(L10n.t('depositRollover')), findsNothing);
  });
  testWidgets('长列表拖到底边时自动滚动，离开原卡片后仍能松手排序', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 700);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final demo = DemoPortfolio(DateTime.now(), seed: 42);
    addTearDown(demo.crypto.dispose);
    await demo.saveAssets([
      for (var i = 0; i < 40; i++)
        CashAccount(
          id: 'id$i',
          name: 'Account $i',
          currency: 'USD',
          balance: 10,
        ),
    ]);
    await tester.pumpWidget(
      DemoScope(
        portfolio: demo,
        child: const MaterialApp(
          home: Scaffold(
            body: AssetsPage(wallet: true, stockTotalValue: 0, currency: 'USD'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final first = find.byKey(const ValueKey('wallet-id0'));
    final lower = find.byKey(const ValueKey('wallet-id3'));
    final initial = tester.getTopLeft(lower);
    await tester.tap(lower);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(lower).dy, lessThan(initial.dy));
    expect(
      find.byKey(const ValueKey('wallet-member-id3')).hitTestable(),
      findsOneWidget,
    );
    final open = tester.getTopLeft(lower);
    await tester.timedDrag(
      lower,
      const Offset(0, 50),
      const Duration(milliseconds: 350),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(lower).dy, closeTo(open.dy, .5));
    final next = find.byKey(const ValueKey('wallet-id4'));
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('wallet-member-id3')), findsNothing);
    expect(
      find.byKey(const ValueKey('wallet-member-id4')).hitTestable(),
      findsOneWidget,
    );
    await tester.timedDrag(
      next,
      const Offset(0, 165),
      const Duration(milliseconds: 350),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('wallet-member-id4')), findsNothing);
    expect(tester.getTopLeft(lower), initial);
    final start = tester.getCenter(first);
    final scroll = Scrollable.of(tester.element(first)).position;
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 620));
    await gesture.moveTo(const Offset(160, 692));
    for (var i = 0; i < 66; i++) {
      await tester.pump(const Duration(milliseconds: 110));
    }
    expect(scroll.pixels, greaterThan(650));
    await gesture.moveTo(const Offset(160, 410));
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.moveTo(const Offset(160, 405));
    await tester.pump(const Duration(milliseconds: 150));
    await gesture.up();
    await tester.pumpAndSettle();
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('wallet-id1')), findsOneWidget);
    expect(first, findsNothing);
  });
}
