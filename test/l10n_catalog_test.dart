import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;

import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/l10n/android_strings.dart';
import 'package:assets/config/asset_config.dart';
import 'package:assets/config/stock_config.dart';
import 'package:assets/models/calculator_models.dart';
import 'package:assets/utils/currency_util.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/summary_metric.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:assets/widgets/asset/asset_header.dart';
import 'package:assets/widgets/asset/wallet_card.dart';
import 'package:assets/models/asset_account.dart';
import 'package:assets/widgets/stock/stock_header_card.dart';
import 'package:assets/widgets/stock/stock_card.dart';

import 'support/core_fixtures.dart';

import 'package:assets/widgets/common/app_number_field.dart';
import 'package:assets/widgets/common/section_title.dart';

void main() {
  setUpAll(() => initializeDateFormatting());
  tearDown(() => L10n.applyLanguage(L10n.langZh));

  test('AI research names match Pro and App Store copy in every language', () {
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      final title = L10n.t('exploreTitle');
      final copy = File('release-copy/app_store/$language.txt')
          .readAsLinesSync();
      expect(L10n.t('proFeatures'), contains(title), reason: language);
      expect(
        copy.where((line) => line.contains(title) && line.contains('Pro')),
        hasLength(1),
        reason: language,
      );
      expect(
        L10n.stockResearchLabel,
        language == L10n.langZhHant ? 'AI 投研' : title,
        reason: language,
      );
    }
  });

  test('literal translation calls never refer to missing keys', () {
    final pattern = RegExp(r'''L10n\.t\(['"]([^'"\$]+)['"]\)''');
    final catalog = {
      ...L10n.translations[L10n.langEn]!,
      ...androidTranslations[L10n.langEn]!,
    };
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart') || file.path.contains('/l10n/')) {
        continue;
      }
      for (final match in pattern.allMatches(file.readAsStringSync())) {
        expect(
          catalog,
          contains(match.group(1)),
          reason: '${file.path}: ${match.group(1)}',
        );
      }
    }
  });

  test('Android catalogs preserve keys, arguments and English fallback', () {
    final english = androidTranslations[L10n.langEn]!;
    final arguments = RegExp(r'\{\w+\}');
    for (final language in L10n.languages.keys) {
      final table = androidTranslations[language];
      if (table != null) {
        expect(table.keys, unorderedEquals(english.keys), reason: language);
      }
      for (final entry in english.entries) {
        final text = androidText(language, entry.key, entry.key)!;
        expect(text.trim(), isNotEmpty, reason: '$language/${entry.key}');
        expect(
          arguments.allMatches(text).map((m) => m.group(0)),
          unorderedEquals(
            arguments.allMatches(entry.value).map((m) => m.group(0)),
          ),
          reason: '$language/${entry.key}',
        );
        if (table == null) expect(text, entry.value, reason: language);
      }
    }
    expect(androidText('zh', 'internalPro', 'internalPro'), '内测 Pro');
    expect(androidText('zh_Hant', 'internalPro', 'internalPro'), '內測 Pro');
    expect(androidText('en', 'unknownKey', 'unchanged'), isNull);
  });

  test('all catalogs have every key and preserve dynamic arguments', () {
    expect(L10n.languages.length, 31);
    expect(L10n.translations.keys, unorderedEquals(L10n.languages.keys));
    final english = L10n.translations[L10n.langEn]!;
    final arguments = RegExp(r'\{\w+\}');
    for (final language in L10n.languages.keys) {
      final table = L10n.translations[language]!;
      expect(table.keys, unorderedEquals(english.keys), reason: language);
      for (final entry in english.entries) {
        final text = table[entry.key]!;
        if (entry.value.isNotEmpty) {
          expect(text.trim(), isNotEmpty, reason: '$language/${entry.key}');
        }
        expect(
          arguments.allMatches(text).map((m) => m.group(0)),
          unorderedEquals(
            arguments.allMatches(entry.value).map((m) => m.group(0)),
          ),
          reason: '$language/${entry.key}',
        );
        expect(text, isNot(contains('ZXQ')), reason: '$language/${entry.key}');
      }
    }
  });

  test(
    'financial quantities follow locale plural rules and current action labels',
    () {
      for (final language in L10n.languages.keys) {
        L10n.applyLanguage(language);
        for (final count in [0, 1, 2, 3, 5, 11, 21]) {
          for (final text in [
            AssetConfig.monthDuration(count),
            L10n.counted('dividendRecordCount', count),
          ]) {
            expect(text, isNot(contains('{')), reason: '$language/$count');
            expect(text, isNot(contains('durationMonths')), reason: language);
            expect(
              text,
              isNot(contains('dividendRecordCount')),
              reason: language,
            );
          }
        }
        expect(
          StockConfig.recordsEmptyDivHint,
          contains(StockConfig.opDividend),
          reason: language,
        );
        expect(
          StockConfig.dividendOverviewEmptyHint,
          contains(StockConfig.opDividend),
          reason: language,
        );
        expect(StockConfig.recordsEmptyDivHint, isNot(contains('{action}')));
      }
      L10n.applyLanguage('en');
      expect(AssetConfig.monthDuration(1), '1 month');
      expect(AssetConfig.monthDuration(12), '12 months');
      L10n.applyLanguage('ru');
      expect(AssetConfig.monthDuration(1), '1 месяц');
      expect(AssetConfig.monthDuration(3), '3 месяца');
      expect(AssetConfig.monthDuration(12), '12 месяцев');
      expect(L10n.counted('dividendRecordCount', 3), 'записи о дивидендах');
      L10n.applyLanguage('pl');
      expect(AssetConfig.monthDuration(3), '3 miesiące');
      expect(AssetConfig.monthDuration(12), '12 miesięcy');
      L10n.applyLanguage('ja');
      expect(AssetConfig.monthDuration(1), '1か月');
    },
  );

  test('加密货币导航和小组件名称一致，Pro 说明指向交易所资产', () {
    const titles = {
      'zh': '加密货币',
      'zh_Hant': '加密貨幣',
      'en': 'Crypto',
      'ja': '暗号資産',
      'vi': 'Tiền mã hóa',
    };
    final wrongMeaning = RegExp(
      r'cryptograph|criptograf|criptográfic|crittografic|kryptografic|κρυπτογράφ|encriptação|حسابات التشفير|บัญชีการเข้ารหัสลับ|salaukseen|暗号口座|tiền điện tử',
      caseSensitive: false,
    );
    for (final entry in L10n.translations.entries) {
      final code = entry.key;
      final text = entry.value;
      expect(text['widgetCrypto'], text['cryptoTitle'], reason: code);
      expect(
        text['proFeatures'],
        contains(text['institutionWalletType']!),
        reason: code,
      );
      if (titles.containsKey(code)) {
        expect(text['cryptoTitle'], titles[code], reason: code);
      }
      expect(
        text['proFeatures'],
        contains(text['proBenefitCrypto']!),
        reason: code,
      );
      for (final key in [
        'proFeatures',
        'proCryptoTitle',
        'proCryptoDescription',
        'proBenefitCrypto',
        'proBenefitCryptoDetail',
        'proHeroSubtitle',
        'proReasonCrypto',
      ]) {
        expect(text[key], isNot(matches(wrongMeaning)), reason: '$code $key');
      }
    }
  });

  test('stock modules and lead portfolios keep their financial meaning', () {
    for (final entry in L10n.translations.entries) {
      final table = entry.value;
      expect(table['homeStockHeader'], table['tabStock'], reason: entry.key);
      expect(
        table['proBenefitCustom'],
        table['addCustomStock'],
        reason: entry.key,
      );
      expect(
        table['feeHelpRate'],
        contains(table['feeValueLabel']!),
        reason: entry.key,
      );
    }
    const wrongLeadTerms = {
      'fr': ['prospects'],
      'ro': ['clienți potențiali'],
      'ar': ['الرصاص'],
      'tr': ['potansiyel müşteri'],
      'ru': ['потенциальных клиентов'],
      'uk': ['потенційних клієнтів'],
      'sv': ['potentiella kunder'],
      'id': ['prospek'],
      'he': ['לידים'],
    };
    for (final language in wrongLeadTerms.entries) {
      for (final entry in L10n.translations[language.key]!.entries) {
        if (!entry.key.startsWith('crypto')) continue;
        for (final wrong in language.value) {
          expect(
            entry.value.toLowerCase(),
            isNot(contains(wrong)),
            reason: '${language.key}/${entry.key}',
          );
        }
      }
    }
    expect(L10n.translations['ja']!['fieldBalance'], '残高');
    expect(L10n.translations['de']!['fieldBalance'], 'Guthaben');
    expect(L10n.translations['fr']!['assetExchangeRate'], 'Taux de change');
    expect(L10n.translations['ko']!['cryptoLeverage'], '레버리지');
  });

  test('deposit principal uses financial terms rather than school titles', () {
    const financialPrincipal = {
      'ja': '元金',
      'ko': '원금',
      'fr': 'Capital',
      'de': 'Anlagebetrag',
      'id': 'Pokok',
      'ms': 'Pokok',
      'vi': 'Tiền gốc',
      'he': 'קרן',
      'ru': 'Сумма вклада',
      'uk': 'Сума вкладу',
      'hi': 'मूलधन',
    };
    for (final entry in financialPrincipal.entries) {
      final table = L10n.translations[entry.key]!;
      expect(table['fieldPrincipal'], entry.value, reason: entry.key);
    }
    expect(L10n.translations['ja']!['durationMonths'], '{m}か月');
    expect(
      L10n.translations['ms']!['assetCategoryValueDeposit'],
      'Pokok + Faedah',
    );
    expect(L10n.translations['ko']!['toastInvalidRate'], contains('이율'));
  });

  test('交易表单和资产操作记录的新增文案不使用英文回退', () {
    final english = L10n.translations[L10n.langEn]!;
    final keys = english.keys.where(
      (key) => key.startsWith('entry') || key.startsWith('activity'),
    );
    expect(keys.length, 52);
    expect(keys, contains('entryDividendReferenceHint'));
    for (final language in L10n.languages.keys) {
      if (language == L10n.langEn) continue;
      final table = L10n.translations[language]!;
      for (final key in keys) {
        // 法语和丹麦语的「备注」本身也写作 Note，属于同形词。
        if (key == 'activityNote' && {'fr', 'da'}.contains(language)) {
          expect(table[key], 'Note');
          continue;
        }
        expect(table[key], isNot(english[key]), reason: '$language/$key');
      }
    }
  });

  test(
    'every language resolves from system locale and explicit preference',
    () {
      for (final entry in L10n.languages.entries) {
        expect(L10n.resolveSystemLang(entry.value.locale), entry.key);
        L10n.deviceLocale = const Locale('zz');
        L10n.applyLanguage(entry.key);
        expect(L10n.currentLang, entry.key);
        expect(L10n.currentLocale, entry.value.locale);
        expect(
          Intl.defaultLocale,
          entry.key == L10n.langZhHant
              ? 'zh_TW'
              : entry.value.locale.toString(),
        );
        L10n.deviceLocale = entry.value.locale;
        L10n.applyLanguage(L10n.langSystem);
        expect(L10n.currentLang, entry.key);
      }
      L10n.applyLanguage('unknown');
      expect(L10n.currentLang, L10n.langEn);
    },
  );

  test(
    'Portuguese regions and legacy language aliases resolve consistently',
    () {
      for (final region in ['BR', 'AO', 'MZ']) {
        expect(L10n.resolveSystemLang(Locale('pt', region)), 'pt_BR');
      }
      expect(L10n.resolveSystemLang(const Locale('pt')), 'pt_BR');
      expect(L10n.resolveSystemLang(const Locale('pt', 'PT')), 'pt_PT');
      for (final entry in {'no': 'nb', 'iw': 'he', 'in': 'id'}.entries) {
        expect(L10n.resolveSystemLang(Locale(entry.key)), entry.value);
      }
    },
  );

  test('retired preferences and device locales fall back to English', () {
    expect(L10n.normalizePreference(null), L10n.langSystem);
    for (final code in ['fa', 'fil', 'tl']) {
      expect(L10n.languages, isNot(contains(code)));
      expect(L10n.normalizePreference(code), L10n.langEn);
      expect(L10n.resolveSystemLang(Locale(code)), L10n.langEn);
      L10n.applyLanguage(code);
      expect(L10n.currentLang, L10n.langEn);
      expect(L10n.isRtl, isFalse);
    }
  });

  test('financial displays and dates follow each language', () {
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      final symbols = NumberFormat.decimalPattern(L10n.intlLocale).symbols;
      expect(
        CurrencyUtil.formatDecimal(-1234.56),
        '${symbols.MINUS_SIGN}1234${symbols.DECIMAL_SEP}56',
        reason: language,
      );
      expect(
        CurrencyUtil.formatRate(1.2345),
        '1${symbols.DECIMAL_SEP}2345',
        reason: language,
      );
      expect(
        '0.03'.allMatches(L10n.t('feeValueHint')),
        hasLength(2),
        reason: language,
      );
      expect(
        formatRefreshTime(DateTime(2026, 11, 8, 9, 7)),
        DateFormat.yMd(L10n.intlLocale)
            .add_jm()
            .format(DateTime(2026, 11, 8, 9, 7)),
      );
    }
    L10n.applyLanguage('fr');
    expect(formatRefreshTime(DateTime(2026, 11, 8, 9, 7)), '08/11/2026 09:07');
  });

  test('decimal keyboards accept Arabic/Persian digits without changing stored format', () {
    L10n.applyLanguage('de');
    const formatter = LocalizedDecimalInputFormatter();
    for (final text in [
      '١٢٫٣٤',
      '۱۲٫۳۴',
      '१२.३४',
      '১২.৩৪',
      '๑๒.๓๔',
      '１２.３４',
      '12.34',
    ]) {
      final value = TextEditingValue(
        text: text,
        selection: const TextSelection.collapsed(offset: 5),
      );
      final result = formatter.formatEditUpdate(TextEditingValue.empty, value);
      expect(result.text, '12.34');
      expect(result.selection.baseOffset, 5);
      expect(double.parse(result.text), 12.34);
    }
    const previous = TextEditingValue(text: '12.34');
    expect(
      formatter.formatEditUpdate(
        previous,
        const TextEditingValue(text: '12,3,4'),
      ),
      previous,
    );
  });

  testWidgets('portfolio cards fit a narrow screen in every language', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      await tester.pumpWidget(
        MaterialApp(
          locale: L10n.currentLocale,
          supportedLocales: L10n.supportedLocales,
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  AnimatedHomeHeader(
                    onSelectCurrency: (_) {},
                    page: 0,
                    stockTitle: L10n.t('tabStock'),
                    cryptoTitle: L10n.t('cryptoTitle'),
                    assetTitle: L10n.t('tabAsset'),
                    onBackup: () {},
                    onSettings: () {},
                    onPrivacy: () {},
                  ),
                  StockHeaderCard(
                    selectedCurrency: 'USD',
                    totalAssets: 100,
                    totalMarketValue: 100,
                    totalCost: 80,
                    totalProfit: 20,
                    totalRealizedPL: 0,
                    totalProfitPercent: 25,
                    todayProfit: 10,
                    todayProfitPercent: 10,
                    holdingDividends: HoldingDividends(
                      items: [
                        HoldingDividendItem(
                          marketValue: 100,
                          trailingReceived: 10,
                          stock: stock(),
                          byCurrency: const {
                            'CNY': (original: 864197.46, converted: 123456.78),
                          },
                        ),
                      ],
                    ),
                    totalSellAmount: 0,
                  ),
                  AssetHeader(totalAssets: 100, currency: 'USD'),
                  StockCard(
                    stock: stock(),
                    isExpanded: true,
                    onExpandTap: () {},
                    onRecordTap: (_) {},
                    onAdd: () {},
                    onReduce: () {},
                    onDividend: () {},
                    onMoreTap: (_) {},
                  ),
                  for (final list in [false, true])
                    WalletCard(
                      asset: CashAccount(id: 'cash', currency: 'USD'),
                      name: 'Savings',
                      amount: CurrencyUtil.formatMoney(1234567, 'USD'),
                      categoryLabel: AssetConfig.cash,
                      assetCountLabel: AssetConfig.assetCountLabel.replaceAll(
                        '{count}',
                        '1',
                      ),
                      face: WalletFace.ruby,
                      list: list,
                      onTap: () {},
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final metrics = find.descendant(
        of: find.byType(StockHeaderCard),
        matching: find.byType(SummaryMetric),
      );
      expect(metrics, findsNWidgets(3), reason: language);
      final columns = tester.widgetList<SummaryMetric>(metrics).toList();
      expect(columns.last.label, StockConfig.assetTotalDividends);
      final width = tester.getSize(metrics.first).width;
      final amountTop = tester
          .getTopLeft(find.byWidget(columns.first.value))
          .dy;
      final percentTop = tester
          .getTopLeft(find.byWidget(columns.first.secondary!))
          .dy;
      for (final metric in columns) {
        expect(
          tester.getSize(find.byWidget(metric)).width,
          closeTo(width, .01),
        );
        expect(
          tester.getTopLeft(find.byWidget(metric.value)).dy,
          closeTo(amountTop, .01),
          reason: language,
        );
        expect(
          tester.getTopLeft(find.byWidget(metric.secondary!)).dy,
          closeTo(percentTop, .01),
          reason: language,
        );
      }
      await tester.tap(metrics.last);
      await tester.pumpAndSettle();
      expect(find.text(StockConfig.assetTotalDividendsHelp), findsOneWidget);
      final original = tester.getRect(
        find.text(CurrencyUtil.formatMoney(864197.46, 'CNY')),
      );
      final converted = tester.getRect(
        find.text("≈ ${CurrencyUtil.formatMoney(123456.78, 'USD')}"),
      );
      final rtl =
          Directionality.of(tester.element(find.byType(AppFormSheet))) ==
          TextDirection.rtl;
      expect(
        rtl ? original.left : original.right,
        closeTo(rtl ? converted.left : converted.right, .1),
        reason: language,
      );
      expect(find.byType(AppFormSheet), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      await tester.tap(
        find.descendant(
          of: find.byType(AppFormSheet),
          matching: find.byIcon(Icons.close),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: language);
    }
  });

  testWidgets(
    'Flutter delegates support all locales and choose RTL correctly',
    (tester) async {
      for (final entry in L10n.languages.entries) {
        L10n.applyLanguage(entry.key);
        await tester.pumpWidget(
          MaterialApp(
            locale: L10n.currentLocale,
            supportedLocales: L10n.supportedLocales,
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Builder(
              builder: (context) {
                expect(
                  Localizations.localeOf(context).languageCode,
                  L10n.currentLocale.languageCode,
                  reason: entry.key,
                );
                expect(
                  Directionality.of(context),
                  L10n.isRtl ? TextDirection.rtl : TextDirection.ltr,
                  reason: entry.key,
                );
                return Scaffold(
                  body: Text(
                    MaterialLocalizations.of(context).cancelButtonLabel,
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: entry.key);
      }
    },
  );
}
