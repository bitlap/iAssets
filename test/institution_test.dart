import 'dart:convert';
import 'dart:ui' as ui;

import 'package:assets/config/asset_config.dart';
import 'package:assets/config/institution.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/models/asset_activity.dart';
import 'package:assets/services/serde/converters.dart';
import 'package:assets/services/serde/reliable_asset_store.dart';
import 'package:assets/widgets/asset/asset_card.dart';
import 'package:assets/widgets/asset/asset_dialogs.dart';
import 'package:assets/widgets/asset/institution_picker.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:flutter/material.dart';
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
      expect(Institution.all.map((item) => item.id).toSet(), hasLength(183));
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
    expect(Institution.search('', market: 'HK').take(9).map((i) => i.id), [
      'CNCBI',
      'CMBWLB',
      'ANTHK',
      'ELE',
      'WELAB',
      'ZA',
      'CCBASIA',
      'ALIPAYHK',
      'WECHATPAYHK',
    ]);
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
          Institution.search(
            Institution.region(code),
          ).where((i) => i.market == code),
          isNotEmpty,
          reason: '$lang $code',
        );
      }
    }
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
      WealthProduct(id: 'wp', institutionId: 'CMB'),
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
    await tap(L10n.t('institutionRemove'));
    await tap(AssetConfig.categorySave);
    expect(asset.institutionId, isNull);
    expect(asset.name, '备用金');
    expect(asset.balance, 200);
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
                    amount: '123,456.00',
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
        expect(find.text('USD'), findsOneWidget);
        expect(find.byType(InstitutionIcon), findsOneWidget);
      }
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
