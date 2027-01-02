import 'package:assets/widgets/asset/wallet_bank_cards.dart';
import 'package:assets/widgets/asset/institution_picker.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:assets/widgets/common/app_filter_dropdown.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/asset/asset_movement_sheet.dart';
import 'package:assets/widgets/common/record_card_frame.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/portfolio_summary_content.dart';
import 'package:assets/widgets/common/summary_metric.dart';
import 'package:assets/widgets/asset/wallet_account.dart';
import 'package:assets/models/asset_activity.dart';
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
      'members.institution:CMB': '["two","one"]',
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
    const categories =
        'Investment Product · Demand Deposit · Certificate of deposit (CD)';
    for (final (list, long) in [(true, false), (false, false), (false, true)]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                child: SizedBox(
                  width: 300,
                  child: SingleChildScrollView(
                    child: WalletCard(
                      asset: CashAccount(
                        id: 'other',
                        name: 'Cash',
                        institutionId: 'CMB',
                      ),
                      name: 'A very long bank account name',
                      amount: 'HKD 10,000,000.00',
                      categoryLabel: long ? categories : 'Cash',
                      lastFour: '0012',
                      assetCountLabel: 'Assets × 1',
                      onTap: () {},
                      face: WalletFace.ruby,
                      list: list,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (long) {
        final label = find.text(categories);
        final text = tester.widget<Text>(label);
        expect(text.maxLines, isNull);
        expect(text.overflow, isNot(TextOverflow.ellipsis));
        expect(tester.getSize(label).height, greaterThan(48));
        expect(
          tester.getBottomLeft(label).dy,
          lessThan(tester.getBottomLeft(find.byType(WalletCard)).dy),
        );
      }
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
  test('同银行分卡归集，历史按转账两端的卡片快照筛选', () {
    CashAccount cash(String id, String? card) => CashAccount(
      id: id,
      name: 'Cash',
      currency: 'USD',
      institutionId: 'CMB',
      walletCardId: card,
      balance: 30,
    );
    final a = cash('a', null),
        b = cash('b', 'pay'),
        c = cash('c', 'pay'),
        d = cash('d', 'travel');
    final accounts = WalletAccount.group(
      [a, b, c, d].map((v) => AssetBase.fromJson(v.toJson())),
    );
    expect(accounts, hasLength(3));
    expect(accounts[1].valuation('USD').balance, 60);
    final transfer = AssetActivity(
      id: 't',
      assetId: a.id,
      action: 'transfer',
      time: DateTime.now(),
      before: a.toJson(),
      after: a.toJson(),
      destinationBefore: b.toJson(),
      destinationAfter: b.toJson(),
    );
    expect(accounts.where((v) => v.includes(transfer)), [
      accounts[0],
      accounts[1],
    ]);
    expect(accounts[1].owns(a.toJson()), isFalse);
  });

  test('默认卡按空白标识复用，不覆盖旧卡，编辑时保留归属', () {
    CashAccount cash(String id, String? card) =>
        CashAccount(id: id, institutionId: 'CMB', walletCardId: card);
    WalletBankCards draft(List<AssetBase> assets) => WalletBankCards(assets, {
      'alias.institution:CMB': 'Payroll',
      'digits.institution:CMB': '0826',
    }, (_, _, _) async {});
    final original = cash('salary', null);
    final first = draft([original])..selectBank('CMB');
    expect(first.cardId, isNotNull);
    expect(first.valid, isTrue);
    final blank = cash('blank', first.cardId);
    final next = draft([original, blank])..selectBank('CMB');
    expect(next.cardId, blank.walletCardId);
    next.initialize('CMB', null);
    expect(next.cardId, isNull);
    next.selectBank('ICBC');
    expect(next.cardId, isNull);
    next.selectBank('CMB');
    expect(next.cardId, isNull);
  });

  testWidgets('同银行新增卡片并复用，多卡时默认归入无标识卡，禁止重复标识', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1500);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final demo = DemoPortfolio(DateTime.now(), seed: 42);
    addTearDown(demo.crypto.dispose);
    await demo.saveAssets([
      CashAccount(
        id: 'original',
        institutionId: 'CMB',
        name: 'Old',
        balance: 100,
      ),
    ]);
    await tester.pumpWidget(
      DemoScope(
        portfolio: demo,
        child: const MaterialApp(
          home: Scaffold(body: AssetsPage(currency: 'USD')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder key(String value) => find.byKey(ValueKey(value));
    AppSheetForm form() =>
        tester.widget<AppSheetForm>(find.byType(AppSheetForm));
    Future<void> add(String name) async {
      tester
          .state<AssetsPageState>(find.byType(AssetsPage))
          .onAddAsset(AssetType.cash);
      await tester.pumpAndSettle();
      tester
          .widget<InstitutionField>(find.byType(InstitutionField))
          .onChanged('CMB');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).first, name);
      await tester.enterText(find.byType(EditableText).last, '50');
      await tester.pumpAndSettle();
    }

    Future<void> choose(String value) async {
      await tester.tap(key('wallet-card-picker'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining(value).last);
      await tester.pumpAndSettle();
    }

    await add('New card');
    await choose(L10n.t('walletAddCard'));
    expect(form().confirmEnabled, isFalse);
    await tester.enterText(key('wallet-digits'), '0082');
    await tester.pumpAndSettle();
    expect(form().confirmEnabled, isTrue);
    await form().onConfirm();
    await tester.pumpAndSettle();
    final assets = await demo.loadAssets();
    final card = assets.singleWhere((a) => a.name == 'New card');
    expect(card.walletCardId, isNotNull);
    expect(
      tester.widget<WalletCard>(key('wallet-${card.id}')).lastFour,
      '0082',
    );
    await add('Default');
    expect(form().confirmEnabled, isTrue);
    expect(find.text(L10n.t('walletDefaultCard')), findsOneWidget);
    await form().onConfirm();
    await tester.pumpAndSettle();
    expect(
      (await demo.loadAssets())
          .singleWhere((a) => a.name == 'Default')
          .walletCardId,
      isNull,
    );
    await add('Another');
    expect(form().confirmEnabled, isTrue);
    await choose(L10n.t('walletAddCard'));
    await tester.enterText(key('wallet-digits'), '0082');
    await tester.pumpAndSettle();
    expect(form().confirmEnabled, isFalse);
    expect(find.text(L10n.t('walletCardConflict')), findsOneWidget);
    await tester.enterText(key('wallet-alias'), 'Payroll');
    await tester.pumpAndSettle();
    expect(form().confirmEnabled, isTrue);
    final picker = key('wallet-card-picker');
    await tester.tap(picker);
    await tester.pumpAndSettle();
    final option = find.textContaining('•••• 0082').last;
    final row = find.ancestor(of: option, matching: find.byType(Row)).first;
    expect(
      find.descendant(of: row, matching: find.byType(InstitutionIcon)),
      findsOneWidget,
    );
    await tester.tap(option);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: picker, matching: find.byType(InstitutionIcon)),
      findsNothing,
    );
    expect(
      find.descendant(of: picker, matching: find.byType(Text)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: picker, matching: find.textContaining('•••• 0082')),
      findsOneWidget,
    );
    await form().onConfirm();
    await tester.pumpAndSettle();
    final accounts = WalletAccount.group(await demo.loadAssets());
    expect(accounts, hasLength(2));
    expect(accounts.last.assets.map((a) => a.name), ['New card', 'Another']);
  });
  testWidgets('新增资产同时置顶账户和明细，保留原有明细顺序', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1600);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final demo = DemoPortfolio(DateTime.now(), seed: 42);
    addTearDown(demo.crypto.dispose);
    await demo.saveAssets([
      CashAccount(
        id: 'icbc',
        institutionId: 'ICBC',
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
          home: Scaffold(body: AssetsPage(currency: 'USD')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder keyed(String key) => find.byKey(ValueKey(key));

    double top(String id) => tester.getTopLeft(keyed('wallet-$id')).dy;
    expect(top('icbc'), lessThan(top('bank')));
    final page = tester.state<AssetsPageState>(find.byType(AssetsPage));
    page.onAddAsset(AssetType.cash);
    await tester.pumpAndSettle();
    tester
        .widget<InstitutionField>(find.byType(InstitutionField))
        .onChanged('CMB');
    await tester.enterText(find.byType(EditableText).first, 'New');
    await tester.enterText(find.byType(EditableText).last, '120');
    await tester.pumpAndSettle();
    final form = tester.widget<AppSheetForm>(find.byType(AppSheetForm));
    expect(form.confirmEnabled, isTrue);
    await form.onConfirm();
    await tester.pumpAndSettle();
    final added = (await demo.loadAssets()).singleWhere((a) => a.name == 'New');
    expect(top('bank'), lessThan(top('icbc')));
    await tester.tap(keyed('wallet-bank'));
    await tester.pumpAndSettle();
    expect(top('member-${added.id}'), lessThan(top('member-bank')));
    expect(top('member-bank'), lessThan(top('member-savings')));
  });
  testWidgets('钱包明细保留本地化分类，即使名称相同或以分类开头', (tester) async {
    final initial = L10n.currentLang;
    addTearDown(() => L10n.applyLanguage(initial));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      final category = L10n.t('wealthProduct');
      expect(category.trim(), isNotEmpty);
      if (language == L10n.langZh) expect(category, '理财产品');
      if (language == L10n.langZhHant) expect(category, '理財產品');
      if (language == L10n.langEn) expect(category, 'Investment Product');
      final demo = DemoPortfolio(DateTime.now(), seed: 42);
      addTearDown(demo.crypto.dispose);
      await demo.saveAssets([
        WealthProduct(
          id: 'fund',
          name: category,
          institutionId: 'CHASE',
          shares: 100,
          nav: 1,
        ),
        WealthProduct(
          id: 'second',
          name: '$category · USD',
          institutionId: 'CHASE',
          shares: 25,
          nav: 1,
        ),
      ]);
      await tester.pumpWidget(
        DemoScope(
          key: UniqueKey(),
          portfolio: demo,
          child: const MaterialApp(
            home: Scaffold(body: AssetsPage(currency: 'USD')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('wallet-fund')));
      await tester.pumpAndSettle();
      for (final id in ['fund', 'second']) {
        final row = find.byKey(ValueKey('wallet-member-$id'));
        expect(
          find.descendant(of: row, matching: find.text(category)),
          findsNWidgets(id == 'fund' ? 2 : 1),
          reason: language,
        );
      }
      expect(tester.takeException(), isNull, reason: language);
    }
  });

  testWidgets('卡片与列表展示同一批资产，大类名称固定，添加资产不进入分类管理', (tester) async {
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
          home: Scaffold(body: AssetsPage(currency: 'USD')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder keyed(String key) => find.byKey(ValueKey(key));
    void verifyCounts() {
      expect(find.text("${L10n.t('tabAsset')} × 2"), findsOneWidget);
      expect(find.text("${L10n.t('tabAsset')} × 1"), findsNWidgets(2));
      expect(find.textContaining('Salary'), findsNothing);
      expect(find.textContaining('Savings deposit'), findsNothing);
    }

    expect(find.byType(WalletCard), findsNWidgets(3));
    verifyCounts();
    expect(find.byType(RecordCardFrame), findsNothing);
    double titleGap(WalletGroup group, String id) {
      expect(tester.getSize(keyed('wallet-group-${group.name}')).height, 44);
      return tester.getTopLeft(keyed('wallet-$id')).dy -
          tester.getBottomLeft(find.text(L10n.t(group.label))).dy;
    }

    void verifySpacing() {
      final toggle = tester.getRect(keyed('wallet-view'));
      expect(toggle.size, const Size.square(44));
      final history = tester.getRect(keyed('wallet-all-activity'));
      expect(history.size, const Size.square(44));
      expect(history.right, 390 - 12);
      expect(history.center.dy, toggle.center.dy);
      expect(history.left, toggle.right);
      expect(
        tester.getSize(
          find.descendant(
            of: keyed('wallet-all-activity'),
            matching: find.byIcon(Icons.history),
          ),
        ),
        const Size.square(24),
      );
      expect(
        tester.getSize(
          find.descendant(
            of: keyed('wallet-view'),
            matching: find.byType(Icon),
          ),
        ),
        const Size.square(24),
      );
      final filter = tester.getRect(keyed('wallet-account-filter'));
      expect(filter.left, 16);
      expect(filter.right, 390 - 16);
      final header = tester.getRect(find.byType(SummaryCardFrame));
      expect(filter.top - header.bottom, closeTo(14, .01));
      final first = tester.getRect(
        find.text(L10n.t(WalletGroup.brokerage.label)),
      );
      final bank = tester.getRect(find.text(L10n.t(WalletGroup.banks.label)));
      final above = first.top - filter.bottom;
      expect(above, greaterThan(0));
      expect(
        tester.getTopLeft(keyed('wallet-broker')).dy - first.bottom,
        closeTo(above, .01),
      );
      expect(
        bank.top - tester.getBottomLeft(keyed('wallet-broker')).dy,
        closeTo(above, .01),
      );
      expect(
        tester.getTopLeft(keyed('wallet-bank')).dy - bank.bottom,
        closeTo(above, .01),
      );
      expect(
        toggle.center.dy,
        tester.getCenter(keyed('wallet-group-brokerage')).dy,
      );
      final gap = titleGap(WalletGroup.brokerage, 'broker');
      expect(titleGap(WalletGroup.banks, 'bank'), closeTo(gap, 0.01));
      expect(titleGap(WalletGroup.other, 'other'), closeTo(gap, 0.01));
    }

    verifySpacing();
    final filter = keyed('wallet-account-filter');
    final summary = find.byType(PortfolioSummaryContent);
    String amount() => tester.widget<PortfolioSummaryContent>(summary).amount;
    final original = amount();
    Future<void> select(String? id) async {
      final dropdown = tester.widget<AppFilterDropdown<String>>(filter);
      final option = dropdown.items
          .singleWhere((item) => item.value == id)
          .child;
      await tester.tap(filter);
      await tester.pumpAndSettle();
      if (id != null) {
        final bank = find.byWidget(option);
        final icon = find.descendant(
          of: bank,
          matching: find.byType(InstitutionIcon),
        );
        expect(tester.widget<InstitutionIcon>(icon).item.id, 'CMB');
        expect(tester.getSize(icon), const Size.square(20));
        await tester.tap(
          find.ancestor(of: bank, matching: find.byType(PopupMenuItem<int>)),
        );
      } else {
        await tester.tap(find.text((option as Text).data!).last);
      }
      await tester.pumpAndSettle();
      expect(amount(), original);
      expect(
        find.text(PortfolioSummaryContent.allAccountsTitle),
        findsOneWidget,
      );
    }

    await select('institution:CMB');
    expect(
      tester.getCenter(keyed('wallet-view')).dy,
      tester.getCenter(keyed('wallet-group-banks')).dy,
    );
    expect(find.byType(WalletCard), findsOneWidget);
    expect(keyed('wallet-bank'), findsOneWidget);
    expect(keyed('wallet-broker'), findsNothing);
    await tester.tap(keyed('wallet-view'));
    await tester.pumpAndSettle();
    expect(find.byType(RecordCardFrame), findsOneWidget);
    expect(keyed('wallet-bank'), findsOneWidget);
    await select(null);
    verifySpacing();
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
    expect(keyed('wallet-manage'), findsNothing);
    tester.state<AssetsPageState>(find.byType(AssetsPage)).showAddAssetPicker();
    await tester.pumpAndSettle();
    expect(keyed('wallet-manage'), findsNothing);
    expect(find.text('管理分类'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final reveal = tester
        .state<AssetsPageState>(find.byType(AssetsPage))
        .revealAsset('bank');
    await tester.pumpAndSettle();
    await reveal;
    expect(find.text('Salary'), findsWidgets);
    expect(keyed('wallet-done'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(keyed('wallet-bank'));
    await tester.pumpAndSettle();
    expect(find.text(L10n.t('walletDetails')), findsOneWidget);
    expect(
      find.descendant(
        of: keyed('wallet-bank'),
        matching: find.text(
          tester.widget<WalletCard>(keyed('wallet-bank')).categoryLabel,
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
    final alias = keyed('wallet-alias');
    final digits = keyed('wallet-digits');
    final fields = tester
        .widgetList<TextField>(find.byType(TextField))
        .toList();
    fields.first.onChanged!('Payroll');
    fields.last.onChanged!('6234');
    await tester.pump();
    expect(find.textContaining('Payroll'), findsWidgets);
    expect(find.textContaining('•••• 6234'), findsOneWidget);
    await tester.enterText(alias, 'Payroll');
    await tester.enterText(digits, '123456789012');
    await tester.pumpAndSettle();
    expect(find.text('123456789012'), findsNothing);
    await tester.enterText(digits, '0021');
    await tester.pumpAndSettle();
    expect(find.textContaining('•••• 0021'), findsOneWidget);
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
    expect(find.textContaining('Payroll'), findsOneWidget);
    expect(find.textContaining('•••• 0021'), findsOneWidget);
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
    expect(find.text('0021'), findsOneWidget);
    await tester.enterText(alias, '');
    await tester.enterText(digits, '');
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
          home: Scaffold(body: AssetsPage(currency: 'USD')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder key(String id) => find.byKey(ValueKey('wallet-$id'));
    double y(String id) => tester.getTopLeft(key(id)).dy;
    Future<void> drag(String from, String to) async {
      final initial = tester.getCenter(key(from));
      final size = tester.getSize(key(from));
      final gesture = await tester.startGesture(initial);
      await tester.pump(const Duration(milliseconds: 650));
      final feedback = key('drag-feedback');
      expect(feedback, findsOneWidget);
      if (!from.startsWith('group-')) {
        expect(tester.getSize(feedback), size);
        expect(
          find.descendant(of: feedback, matching: find.byType(WalletCard)),
          findsOneWidget,
        );
      }
      final target = tester.getCenter(key(to));
      final lifted = tester.getCenter(feedback);
      for (var step = 1; step <= 10; step++) {
        await gesture.moveTo(Offset.lerp(initial, target, step / 10)!);
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        tester.getCenter(feedback).dy - lifted.dy,
        closeTo(target.dy - initial.dy, 1),
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(feedback, findsNothing);
    }

    final summary = find.byType(SummaryCardFrame);
    expect(
      find.descendant(
        of: summary,
        matching: find.text(PortfolioSummaryContent.allAccountsTitle),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: summary, matching: find.byType(SummaryMetric)),
      findsNothing,
    );
    expect(find.text(CurrencyUtil.formatMoney(100, 'USD')), findsOneWidget);
    expect(find.text(L10n.t('cryptoTitle')), findsNothing);
    expect(find.byIcon(Icons.tune), findsNothing);
    expect(find.byIcon(Icons.category_outlined), findsNothing);
    await drag('group-banks', 'group-brokerage');
    expect(y('b'), lessThan(y('a')));
    final collapsed = tester.getSize(key('b'));
    await tester.tap(key('b'));
    await tester.pumpAndSettle();
    final expanded = tester.getSize(key('b'));
    expect(expanded.height, greaterThan(collapsed.height));
    final lift = await tester.startGesture(tester.getCenter(key('b')));
    await tester.pump(const Duration(milliseconds: 650));
    expect(tester.getSize(key('drag-feedback')), expanded);
    await lift.up();
    await tester.pumpAndSettle();
    expect(key('drag-feedback'), findsNothing);
    expect(tester.getSize(key('b')), expanded);
    await tester.tap(key('b'));
    await tester.pumpAndSettle();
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
    expect(find.text(L10n.t('assetPositionRatioLabel')), findsNothing);
    expect(
      tester
          .widget<PortfolioSummaryContent>(find.byType(PortfolioSummaryContent))
          .onHelp,
      isNull,
    );
    await tester.tap(find.text(PortfolioSummaryContent.allAccountsTitle));
    await tester.pumpAndSettle();

    expect((await demo.loadAssets()).map((a) => a.id), ['a', 'b', 'c', 'd']);
  });

  void verifyDetailSpacing(WidgetTester tester, String id) {
    final details = find.text(L10n.t('walletAssets'));
    final recent = find.text(L10n.t('walletRecent'));
    final card = tester.getRect(find.byKey(ValueKey('wallet-$id')).last);
    final member = tester.getRect(find.byKey(ValueKey('wallet-member-$id')));
    final activity = tester.getRect(
      find
          .byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key as ValueKey<String>).value.startsWith(
                  'wallet-activity-',
                ),
          )
          .first,
    );
    final upper = tester.getRect(details);
    final lower = tester.getRect(recent);
    expect(
      upper.top - card.bottom,
      closeTo(lower.top - (member.bottom - AppLayout.listItemGap), .01),
    );
    expect(
      member.top - upper.bottom,
      closeTo(activity.top - lower.bottom, .01),
    );
  }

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
          home: Scaffold(body: AssetsPage(currency: 'USD')),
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
    verifyDetailSpacing(tester, 'due');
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
    tester
        .widget<AppFilterDropdown<String>>(key('account-filter'))
        .onChanged('institution:CMB');
    await tester.pumpAndSettle();
    expect(selected().asset.id, 'due');
    expect(key('member-due'), findsOneWidget);
    expect(key('next'), findsNothing);
    expect(key('all-activity').hitTestable(), findsOneWidget);
    expect(
      tester.getRect(key('all-activity')).left,
      tester.getRect(key('view')).right,
    );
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
          home: Scaffold(body: AssetsPage(currency: 'USD')),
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
    verifyDetailSpacing(tester, 'sample');
    for (final count in [5, 3]) {
      await tester.ensureVisible(key('toggle-recent'));
      await tester.pumpAndSettle();
      await tester.tap(key('toggle-recent'));
      await tester.pumpAndSettle();
      expect(rows, findsNWidgets(count));
    }
    await tester.ensureVisible(key('collapse'));
    await tester.pumpAndSettle();
    await tester.tap(key('collapse'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(key('view'));
    await tester.pumpAndSettle();
    await tester.tap(key('view'));
    await tester.pumpAndSettle();
    await tester.tap(key('sample'));
    await tester.pumpAndSettle();
    verifyDetailSpacing(tester, 'sample');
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
          home: Scaffold(body: AssetsPage(currency: 'USD')),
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
    expect(tester.getSize(key('collapse')), const Size.square(44));
    expect(
      tester.getSize(key('collapse')),
      tester.getSize(find.byKey(const ValueKey('walletFace'))),
    );
    final one = key('member-one'), two = key('member-two');
    final memberSize = tester.getSize(one);
    final start = tester.getCenter(one);
    final target = tester.getCenter(two);
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 650));
    expect(tester.getSize(key('drag-feedback')), memberSize);
    await gesture.moveTo(target);
    await tester.pump(const Duration(milliseconds: 150));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(key('drag-feedback'), findsNothing);
    expect(tester.getCenter(two).dy, lessThan(tester.getCenter(one).dy));
    expect((await demo.loadAssets()).map((a) => a.id), ['one', 'two']);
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
    expect(key('drag-feedback'), findsNothing);
    expect(tester.getCenter(two).dy, lessThan(tester.getCenter(one).dy));
    await tester.tap(key('collapse'));
    await tester.pumpAndSettle();
    expect(key('member-one'), findsNothing);
    expect(tester.getTopLeft(key('one')), before);
    await tester.tap(key('view'));
    await tester.pumpAndSettle();
    await tester.tap(key('one'));
    await tester.pumpAndSettle();
    expect(key('drag-feedback'), findsNothing);
    expect(tester.getCenter(two).dy, lessThan(tester.getCenter(one).dy));
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(key('view'));
    await tester.pumpAndSettle();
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
          home: Scaffold(body: AssetsPage(currency: 'USD')),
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
