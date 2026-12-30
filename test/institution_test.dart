import 'dart:convert';
import 'dart:ui' as ui;

import 'package:assets/config/asset_config.dart';
import 'package:assets/config/institution.dart';
import 'package:assets/config/institution_picker_names.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/asset_activity.dart';
import 'package:assets/services/serde/converters.dart';
import 'package:assets/services/serde/reliable_asset_store.dart';
import 'package:assets/widgets/asset/asset_card.dart';
import 'package:assets/widgets/asset/asset_dialogs.dart';
import 'package:assets/widgets/asset/institution_picker.dart';
import 'package:assets/widgets/common/app_borders.dart';
import 'package:assets/widgets/common/record_card_frame.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:assets/widgets/common/empty_state_widget.dart';
import 'package:assets/widgets/common/sliver_empty_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => L10n.applyLanguage('zh'));
  test(
    'every institution has a unique ID and decodable bundled artwork',
    () async {
      final paths = Institution.all.map((item) => item.path).toSet();
      expect(
        Institution.all.map((item) => item.id).toSet(),
        hasLength(Institution.all.length),
      );
      expect(Institution.markets, hasLength(10));
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      expect(
        manifest
            .listAssets()
            .where((path) => path.startsWith('assets/institutions/'))
            .toSet(),
        paths,
      );
      for (final path in paths) {
        final data = await rootBundle.load(path);
        if (path.endsWith('.svg')) {
          final picture = await vg.loadPicture(
            SvgBytesLoader(Uint8List.sublistView(data)),
            null,
          );
          expect(picture.size.isEmpty, isFalse, reason: path);
          picture.picture.dispose();
        } else {
          final codec = await ui.instantiateImageCodec(
            Uint8List.sublistView(data),
          );
          final frame = await codec.getNextFrame();
          expect(frame.image.width, greaterThanOrEqualTo(512), reason: path);
          expect(frame.image.height, greaterThanOrEqualTo(512), reason: path);
          frame.image.dispose();
          codec.dispose();
        }
      }
    },
  );
  test('offline names, aliases, markets and recent choices', () {
    for (final e in {
      '招行': 'CMB',
      'inMotion': 'CNCBI',
      '香港滙豐': 'HSBCHK',
      '微信支付': 'WECHATPAY',
      'WeChat Pay HK': 'WECHATPAYHK',
      '支付寶香港': 'ALIPAYHK',
      'ZA Bank': 'ZA',
      '大象銀行': 'ELE',
      'Alipay': 'ALIPAY',
    }.entries) {
      expect(Institution.search(e.key).first.id, e.value, reason: e.key);
    }
    expect(
      Institution.search('數字銀行', market: 'HK').map((i) => i.id),
      containsAll(['ZA', 'WELAB', 'ELE', 'ANTHK']),
    );
    expect(Institution.search('inMotion', market: 'MO'), isEmpty);
    expect(
      Institution.recent([
        for (final (i, id) in [
          'CMB',
          'CITI',
          'ZA',
          'BOC',
          'ALIPAY',
          'ZA',
          null,
          'unknown',
        ].indexed)
          CashAccount(
            id: '$i',
            institutionId: id,
            updatedAt: DateTime(2026, 1, i + 1),
          ),
      ]).map((i) => i.id),
      ['ZA', 'ALIPAY', 'BOC', 'CITI'],
    );
    for (final lang in L10n.translations.keys) {
      L10n.applyLanguage(lang);
      for (final code in Institution.markets) {
        expect(Institution.region(code), isNot('assetRegion$code'));
        expect(
          Institution.search(Institution.region(code))
              .where((i) => i.market == code),
          isNotEmpty,
          reason: '$lang $code',
        );
      }
    }
  });
  test('全部及各地区按英文副标题排序，切换语言不影响顺序', () {
    expect(Institution.all.take(5).map((item) => item.id), [
      'ABN',
      'ABC',
      'ABCMO',
      'AJBELL',
      'ALIPAY',
    ]);
    for (final lang in L10n.languages.keys) {
      L10n.applyLanguage(lang);
      for (final filter in [null, ...Institution.markets]) {
        final items = Institution.search('  ', market: filter);
        final titles = items
            .map((item) => item.secondary.toLowerCase())
            .toList();
        expect(
          titles,
          orderedEquals(titles.toList()..sort()),
          reason: '$lang $filter',
        );
      }
    }
  });

  test('日语使用本地标题和英文副标题，保留资产卡片名称', () {
    L10n.applyLanguage('ja');
    for (final item in Institution.all.where((item) => item.market == 'JP')) {
      expect(item.primary, isNot(item.en), reason: item.id);
      expect(item.secondary, item.en);
      expect(Institution.label(item.id), item.primary);
      expect(Institution.search(item.primary).first, item);
    }
    expect(Institution.label('MIZUHO'), 'みずほ銀行');
    expect(Institution.label('NOMURA'), '野村證券');
    expect(Institution.label('WECHATPAY'), 'ウィーチャットペイ');
    expect(Institution.search('三菱ＵＦＪ銀行').first.id, 'MUFG');
    expect(Institution.search('キャピタルワン').first.id, 'CAP1');
    expect(Institution.search('美国合众银行').first.id, 'USB');
    final bank = Institution.find('USB')!;
    expect(bank.primary, 'USバンク');
    expect(bank.secondary, 'U.S. Bank');
    expect(bank.displayName, 'U.S. Bank');
  });

  test('31 种语言均提供机构标题、地区、固定英文副标题，列表用语不写入资产名', () {
    final ids = Institution.all.map((i) => i.id).toSet();
    expect(ids, hasLength(231));
    expect(institutionPickerNames.keys, unorderedEquals(L10n.languages.keys));
    expect(Institution.all.where((i) => i.isWallet), hasLength(12));
    for (final entry in L10n.translations.entries) {
      final lang = entry.key;
      final titles = institutionPickerNames[lang]!;
      expect(titles.keys, unorderedEquals(ids), reason: lang);
      expect(titles.values.toSet(), hasLength(ids.length), reason: lang);
      L10n.applyLanguage(lang);
      for (final code in Institution.markets) {
        final key = 'assetRegion$code';
        expect(entry.value[key], isNotNull, reason: '$lang $key');
        expect(Institution.region(code), entry.value[key]);
      }
      for (final key in [
        'institutionBankType',
        'institutionWalletType',
        'institutionBrokerType',
      ]) {
        expect(entry.value[key], isNotNull, reason: '$lang $key');
      }
      for (final item in Institution.all) {
        expect(item.primary, titles[item.id]);
        expect(item.primary.trim(), isNotEmpty);
        expect(item.primary, isNot(contains(' · ')));
        expect(item.primary, isNot(item.secondary), reason: '$lang ${item.id}');
        expect(item.secondary, item.en);
        expect(item.displayName, switch (lang) {
          'zh' => item.shortZh ?? item.zh,
          'zh_Hant' => item.shortHant ?? item.hant,
          _ => item.localizedNames[lang] ?? item.en,
        });
      }
      for (final id in ['ABC', 'ALIPAY', 'IBKR', 'ICBC', 'BEA', 'CNCBI']) {
        final item = Institution.find(id)!;
        expect(
          Institution.search(item.primary).first,
          item,
          reason: '$lang $id',
        );
      }
    }
    for (final (language, id, name) in [
      ('zh', 'CCBASIA', '中国建设银行（亚洲）'),
      ('zh_Hant', 'CCBMO', '中國建設銀行（澳門）'),
      ('zh', 'PAYPAL', '贝宝'),
      ('ko', 'CMB', '자오상은행'),
      ('ja', 'AJBELL', 'AJベル'),
      ('ja', 'ALLY', 'アライ銀行'),
      ('fr', 'AJBELL', 'AJ Bell (Royaume-Uni)'),
      ('fr', 'BOC', 'Banque de Chine'),
      ('ar', 'ALIPAY', 'أليباي'),
      ('ja', 'CITICS', '中信証券'),
      ('ja', 'ABCMO', '中国農業銀行（マカオ）'),
      ('en', 'ALLY', 'Ally'),
      ('de', 'FUTU', 'Futu-Broker'),
    ]) {
      L10n.applyLanguage(language);
      expect(Institution.find(id)!.primary, name);
      expect(Institution.search(name).first.id, id);
    }
  });

  test('非拉丁文字界面的标题保留本地文字，品牌缩写与数字可混排', () {
    for (final (lang, script) in [
      ('zh', 'Han'),
      ('zh_Hant', 'Han'),
      ('ja', 'Han|Hiragana|Katakana'),
      ('ko', 'Hangul'),
      ('ru', 'Cyrillic'),
      ('uk', 'Cyrillic'),
      ('ar', 'Arabic'),
      ('he', 'Hebrew'),
      ('hi', 'Devanagari'),
      ('bn', 'Bengali'),
      ('th', 'Thai'),
      ('el', 'Greek'),
    ]) {
      final pattern = RegExp(
        script.split('|').map((s) => '\\p{Script=$s}').join('|'),
        unicode: true,
      );
      for (final entry in institutionPickerNames[lang]!.entries) {
        expect(entry.value, matches(pattern), reason: '$lang ${entry.key}');
      }
    }
  });

  test('所有机构按所在地区合并筛选，保留跨语言搜索', () {
    final brokers = Institution.all.where((item) => item.isBrokerage);
    expect(brokers, hasLength(48));
    expect(
      brokers.map((item) => item.id),
      containsAll(['IBKR', 'USMART', 'FUTU']),
    );
    expect(
      brokers.map((item) => item.market).toSet(),
      containsAll(['CN', 'HK', 'US', 'SG', 'UK', 'JP', 'EU', 'CA', 'AU']),
    );
    for (final market in Institution.markets) {
      final items = Institution.search('', market: market);
      expect(
        items,
        orderedEquals(Institution.all.where((i) => i.market == market)),
        reason: market,
      );
    }
    expect(
      Institution.search('', market: 'HK').map((item) => item.id),
      containsAll(['ALIPAYHK', 'ANTHK', 'USMART', 'FUTU']),
    );
    expect(Institution.search('盈透', market: 'HK'), isEmpty);
    expect(Institution.search('盈透', market: 'US').single.id, 'IBKR');
    expect(
      Institution.search('证券', market: 'HK'),
      orderedEquals(brokers.where((item) => item.market == 'HK')),
    );
    for (final e in {
      '盈透': 'IBKR',
      'IBKR': 'IBKR',
      'Interactive Brokers': 'IBKR',
      '盈立': 'USMART',
      'uSMART': 'USMART',
      '富途': 'FUTU',
      '富途牛牛': 'FUTU',
      '香港富途': 'FUTU',
      '長橋證券': 'LONGPORT',
      '涨乐财富通': 'HTSC',
      '嘉信理财': 'SCHWAB_BROKER',
      '嘉信银行': 'SCHWAB',
      'moomoo': 'MOOMOO',
      'Trading 212': 'T212',
    }.entries) {
      expect(Institution.search(e.key).first.id, e.value, reason: e.key);
    }
    for (final e in {
      '香港券商': 'HK',
      '美股券商': 'US',
      '新加坡证券': 'SG',
      '英國券商': 'UK',
      '中国券商': 'CN',
    }.entries) {
      expect(
        Institution.search(e.key),
        brokers.where((item) => item.market == e.value),
        reason: e.key,
      );
    }
    for (final lang in L10n.translations.keys) {
      L10n.applyLanguage(lang);
      expect(
        Institution.search(L10n.t('institutionBrokers')),
        brokers,
        reason: lang,
      );
    }
  });

  testWidgets('香港列表合并银行、钱包和证券，清空搜索仍保留地区', (tester) async {
    L10n.applyLanguage('zh');
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        home: Scaffold(
          body: InstitutionField(
            value: null,
            recent: const [],
            onChanged: (id) => selected = id,
          ),
        ),
      ),
    );
    await tester.tap(find.text(L10n.t('institutionChoose')));
    await tester.pumpAndSettle();
    final filters = find.byType(FilterPill);
    expect(filters, findsNWidgets(Institution.markets.length + 1));
    expect(find.text('其他'), findsNothing);
    expect(L10n.t('institutionChoose'), '选择银行、钱包或证券');
    await tester.tap(find.widgetWithText(FilterPill, '香港'));
    await tester.pumpAndSettle();
    expect(
      find.text('香港 (${Institution.search('', market: 'HK').length})'),
      findsOneWidget,
    );
    expect(find.text('支付宝香港'), findsOneWidget);
    expect(find.text('蚂蚁银行（香港）'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'usmart');
    await tester.pumpAndSettle();
    expect(find.text('盈立证券'), findsOneWidget);
    expect(find.text('支付宝香港'), findsNothing);
    await tester.tap(find.byIcon(Icons.cancel_outlined));
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<FilterPill>(filters)
          .singleWhere((item) => item.selected)
          .label,
      '香港',
    );
    expect(find.text('支付宝香港'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '盈立');
    await tester.pumpAndSettle();
    await tester.tap(find.text('盈立证券'));
    await tester.pumpAndSettle();
    expect(selected, 'USMART');
    expect(find.byType(AppFormSheet), findsNothing);
  });

  test('legacy, all types, backup and cloud snapshots, renewals and edits', () {
    final legacy = CashAccount(
      id: 'cash',
      name: 'Travel',
      balance: 101,
      categoryId: 'custom',
    );
    expect(legacy.toJson(), isNot(contains('institutionId')));
    final cash = CashAccount.fromJson({
      ...legacy.toJson(),
      'institutionId': 'ZA',
    });
    final term = TimeDeposit(
      id: 'td',
      institutionId: 'CCB',
      principal: 100,
      startDate: DateTime(2024),
      autoRenew: true,
    );
    expect(term.renewedThrough(DateTime(2026)).institutionId, 'CCB');
    final assets = <AssetBase>[
      cash,
      term,
      WealthProduct(id: 'wp', institutionId: 'IBKR'),
      CurrentAccount(id: 'cur', institutionId: 'future'),
      ProvidentFundAccount(id: 'pf', institutionId: 'CNCBI'),
    ];
    final json = assetsToJson(assets);
    expect(assetsToJson(assetsFromJson(json)), json);
    final changes = AssetActivity.changes([legacy], [cash]);
    expect(changes.single.action, 'edit');
    expect(changes.single.after?['institutionId'], 'ZA');
    expect(
      AssetActivity.changes([cash], [legacy]).single.before?['institutionId'],
      'ZA',
    );
    expect(AssetActivity.changes([cash], [cash]), isEmpty);
    final snapshot = AssetSnapshot(assets, changes, {'custom': 'Travel'});
    final restored = AssetSnapshot.fromEntities(
      jsonDecode(jsonEncode(snapshot.entities)),
    );
    expect(restored.state, snapshot.state);
    expect(jsonEncode(restored.state), isNot(contains('.jpg')));
  });
  testWidgets('机构选填框在两种主题下选中前后都使用资产输入框底色和边框', (tester) async {
    final original = AppColors.isDark ? Brightness.dark : Brightness.light;
    addTearDown(() => AppColors.applyBrightness(original));
    for (final brightness in Brightness.values) {
      AppColors.applyBrightness(brightness);
      final expected = appInputDecoration();
      for (final id in [null, 'ABC', 'ALIPAY', 'FUTU']) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: Scaffold(
              body: InstitutionField(
                value: id,
                recent: const [],
                onChanged: (_) {},
              ),
            ),
          ),
        );
        final field = tester.widget<InputDecorator>(
          find.byType(InputDecorator),
        );
        expect(field.decoration.filled, isTrue);
        expect(field.decoration.fillColor, expected.fillColor);
        expect(field.decoration.enabledBorder, expected.enabledBorder);
      }
    }
  });
  testWidgets('picker cancel, search, edit and remove keep amount and name', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    L10n.applyLanguage('zh');
    var asset = CashAccount(id: 'cash', name: '备用金', balance: 200);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                asset =
                    await showCashAssetDialog(
                      context,
                      cash: asset,
                      defaultCurrency: 'USD',
                      assetCount: 1,
                    ) ??
                    asset;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String text) async {
      final f = find.text(text).first;
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap('open');
    await tap(L10n.t('institutionChoose'));
    final filters = find.byType(FilterPill);
    expect(filters, findsNWidgets(Institution.markets.length + 1));
    expect(tester.widget<FilterPill>(filters.first).label, L10n.t('marketAll'));
    expect(tester.widget<FilterPill>(filters.first).selected, isTrue);
    await tap('美国');
    final pills = tester.widgetList<FilterPill>(filters);
    expect(pills.singleWhere((pill) => pill.selected).label, '美国');
    for (final pill in pills) {
      expect(pill.color, isNull);
      expect(pill.selectionColor, isNull);
    }
    await tester.enterText(find.byType(TextField).last, 'inMotion');
    await tester.pumpAndSettle();
    final empty = find.widgetWithText(
      EmptyStateWidget,
      L10n.t('institutionEmpty'),
    );
    expect(empty, findsOneWidget);
    final area = tester.widget<SliverEmptyState>(find.byType(SliverEmptyState));
    final group = tester.getRect(find.byWidget(area.child));
    final scroll = tester.getRect(
      find.descendant(
        of: find.byType(InstitutionPicker),
        matching: find.byType(CustomScrollView),
      ),
    );
    final results = Rect.fromLTRB(
      scroll.left,
      tester.getBottomLeft(filters.last).dy + 12,
      scroll.right,
      tester.getTopLeft(find.byWidget(area.footer!)).dy,
    );
    expect(
      tester.getBottomLeft(find.byWidget(area.footer!)).dy,
      closeTo(scroll.bottom, .01),
    );
    expect(group.center.dx, closeTo(results.center.dx, .01));
    expect(group.center.dy, closeTo(results.center.dy, .01));
    await tap(L10n.t('institutionSearchAll'));
    await tap('中信银行（国际）');
    expect(find.text('中信银行国际'), findsWidgets);
    await tap('中信银行国际');
    await tester.enterText(find.byType(TextField).last, 'WeChat');
    await tester.pumpAndSettle();
    final picker = find.byType(AppFormSheet).last;
    final close = find.descendant(
      of: picker,
      matching: find.byIcon(Icons.close),
    );
    expect(
      tester.getCenter(close).dx,
      greaterThan(tester.getCenter(picker).dx),
    );
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(find.byType(AppFormSheet), findsOneWidget);
    expect(find.text('中信银行国际'), findsWidgets);
    await tap(AssetConfig.categorySave);
    expect(asset.institutionId, 'CNCBI');
    await tap('open');
    await tap('中信银行国际');
    await tester.tap(find.widgetWithText(FilterPill, '香港'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<FilterPill>(filters)
          .singleWhere((item) => item.selected)
          .label,
      '香港',
    );
    await tester.enterText(find.byType(TextField).last, 'FUTU');
    await tester.pumpAndSettle();
    await tap('富途证券');
    expect(
      tester.getBottomLeft(find.text(L10n.t('institutionRemove'))).dy,
      closeTo(
        tester.getBottomLeft(find.text(L10n.t('institutionOptional'))).dy,
        1,
      ),
    );
    await tap(AssetConfig.categorySave);
    expect(asset.institutionId, 'FUTU');
    expect(asset.name, '备用金');
    expect(asset.balance, 200);
    await tap('open');
    await tap(L10n.t('institutionRemove'));
    await tap(AssetConfig.categorySave);
    expect(asset.institutionId, isNull);
    expect(asset.name, '备用金');
    expect(asset.balance, 200);
  });
  testWidgets('短标题操作只占所需宽度，隐藏前后输入框保持原位', (tester) async {
    const label = 'Trading label';
    const inputKey = ValueKey('test-field-input');
    final showAction = ValueNotifier(true);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 260,
            child: ValueListenableBuilder(
              valueListenable: showAction,
              builder: (_, visible, _) => AppFormFieldGroup(
                label: label,
                action: AppFormFieldAction(
                  label: 'Clear',
                  visible: visible,
                  onTap: () => showAction.value = false,
                ),
                child: const SizedBox(key: inputKey, height: 44),
              ),
            ),
          ),
        ),
      ),
    );
    final title = tester.getRect(find.text(label));
    final clear = find.text('Clear').hitTestable();
    final action = tester.getRect(clear);
    final input = find.byKey(inputKey);
    final inputRect = tester.getRect(input);
    expect(title.height, closeTo(action.height, .01));
    expect(inputRect.top - title.bottom, closeTo(AppFormSpacing.label, .01));
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(clear, findsNothing);
    expect(tester.getRect(input), inputRect);
    await tester.pumpWidget(const SizedBox());
    showAction.dispose();
  });

  testWidgets('账户与资产机构清除后保持标题和输入框间距', (tester) async {
    L10n.applyLanguage('zh');
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final width in [320.0, 1024.0]) {
      tester.view.physicalSize = Size(width, 640);
      for (final trading in [true, false]) {
        final selection = ValueNotifier<String?>('FUTU');
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ValueListenableBuilder(
                valueListenable: selection,
                builder: (_, value, _) => InstitutionField(
                  value: value,
                  recent: const [],
                  trading: trading,
                  onChanged: (value) => selection.value = value,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final label = find.text(L10n.t('institutionOptional'));
        final input = find.byType(InputDecorator);
        final clear = find
            .text(L10n.t(trading ? 'clearInstitution' : 'institutionRemove'))
            .hitTestable();
        final labelBottom = tester.getRect(label).bottom;
        final inputTop = tester.getRect(input).top;
        expect(inputTop - labelBottom, closeTo(AppFormSpacing.label, .01));
        expect(tester.getRect(clear).bottom, closeTo(labelBottom, .01));
        await tester.tap(clear);
        await tester.pumpAndSettle();
        expect(selection.value, isNull);
        expect(clear, findsNothing);
        expect(tester.getRect(label).bottom, closeTo(labelBottom, .01));
        expect(tester.getRect(input).top, closeTo(inputTop, .01));
        await tester.pumpWidget(const SizedBox());
        selection.dispose();
      }
    }
  });
  testWidgets('短资产名后紧跟竖线和银行，剩余空间留在菜单前', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    L10n.applyLanguage('zh');
    for (final width in [320.0, 390.0, 1024.0]) {
      tester.view.physicalSize = Size(width, 600);
      for (final brightness in Brightness.values) {
        AppColors.applyBrightness(brightness);
        for (final id in ['CMB', 'ALIPAYHK', null]) {
          final bank = Institution.find(id);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.data(brightness),
              home: Scaffold(
                body: AssetCardFrame(
                  institution: bank,
                  name: '备用金',
                  colorSeed: 'x',
                  currency: 'CNY',
                  amount: '¥100.00',
                  onTap: () {},
                  trailing: const Icon(Icons.more_horiz, size: 20),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final divider = find.byType(VerticalDivider);
          final icon = find.byType(InstitutionIcon);
          final menu = tester.getRect(find.byIcon(Icons.more_horiz));
          if (bank == null) {
            expect(divider, findsNothing);
            expect(icon, findsNothing);
            expect(
              tester.getRect(find.text('CNY')).right,
              closeTo(menu.left, 1),
            );
            continue;
          }
          expect(find.text('¥100.00'), findsOneWidget);
          expect(find.text('CNY'), findsNothing);
          final title = tester.getRect(find.text('备用金'));
          final line = tester.getRect(divider);
          final logo = tester.getRect(icon);
          final label = tester.getRect(find.text(bank.displayName));
          expect(line.left, closeTo(title.right, 1));
          expect(logo.left, closeTo(line.right, 1));
          expect(label.left, closeTo(logo.right + 6, 1));
          expect(label.center.dy, closeTo(title.center.dy, 1));
          expect(
            menu.right,
            closeTo(width - RecordCardFrame.padding - AppBorders.width, .01),
          );
          expect(menu.left, greaterThan(label.right));
        }
      }
    }
  });

  testWidgets('compact RTL and large text keep label and asset on one line', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final lang in ['ar', 'zh_Hant', 'en']) {
      L10n.applyLanguage(lang);
      final item = Institution.find('CNCBI')!;
      for (final brightness in Brightness.values) {
        AppColors.applyBrightness(brightness);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: Directionality(
              textDirection: L10n.isRtl ? TextDirection.rtl : TextDirection.ltr,
              child: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                child: Scaffold(
                  body: AssetCardFrame(
                    institution: item,
                    name: 'Travel savings and emergency fund',
                    colorSeed: 'x',
                    currency: 'USD',
                    amount: r'$123,456.00',
                    onTap: () {},
                    trailing: const Icon(Icons.more_horiz),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester.getCenter(find.text(item.displayName)).dy,
          closeTo(
            tester.getCenter(find.textContaining('Travel savings')).dy,
            1,
          ),
        );
        expect(find.text(r'$123,456.00'), findsOneWidget);
        expect(find.text('USD'), findsNothing);
        expect(find.byType(InstitutionIcon), findsOneWidget);
      }
    }
  });

  testWidgets('地区文字在选中和未选中行保持末端对齐', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final lang in ['zh', 'ar']) {
      L10n.applyLanguage(lang);
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(lang),
          builder: (_, child) => Directionality(
            textDirection: L10n.isRtl ? TextDirection.rtl : TextDirection.ltr,
            child: child!,
          ),
          home: Scaffold(
            body: InstitutionField(
              value: 'ABC',
              recent: const [],
              onChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.tap(find.byType(InstitutionIcon));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      double regionEdge(String id) {
        final item = Institution.find(id)!;
        final name = find.descendant(
          of: find.byType(AppFormSheet),
          matching: find.text(item.primary),
        );
        final row = find.ancestor(of: name, matching: find.byType(Row)).first;
        final rect = tester.getRect(
          find.descendant(
            of: row,
            matching: find.text(Institution.region(item.market)),
          ),
        );
        return L10n.isRtl ? rect.left : rect.right;
      }

      expect(
        regionEdge('ABCMO'),
        closeTo(regionEdge('ABC'), .01),
        reason: lang,
      );
      expect(regionEdge('ABN'), closeTo(regionEdge('ABC'), .01), reason: lang);
    }
  });

  testWidgets(
    'all localized pickers fit narrow screens with the keyboard visible',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final lang in L10n.languages.keys) {
        L10n.applyLanguage(lang);
        final brightness = L10n.isRtl ? Brightness.dark : Brightness.light;
        AppColors.applyBrightness(brightness);
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(lang),
            theme: AppTheme.data(brightness),
            builder: (context, child) => Directionality(
              textDirection: L10n.isRtl ? TextDirection.rtl : TextDirection.ltr,
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.6),
                  disableAnimations: true,
                ),
                child: child!,
              ),
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: InstitutionField(
                  value: 'CNCBI',
                  recent: Institution.all.take(4).toList(),
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byType(InstitutionIcon).first);
        await tester.pumpAndSettle();
        expect(find.text(L10n.t('marketAll')), findsOneWidget, reason: lang);
        tester.view.viewInsets = const FakeViewPadding(bottom: 280);
        await tester.enterText(find.byType(TextField), 'inMotion');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: lang);
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
        expect(find.byType(AppFormSheet), findsNothing, reason: lang);
        expect(find.byType(InstitutionField), findsOneWidget, reason: lang);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
      }
    },
  );
}
