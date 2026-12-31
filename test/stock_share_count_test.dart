import 'package:assets/config/stock_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/privacy_service.dart';
import 'package:assets/utils/currency_util.dart';
import 'package:assets/widgets/records/record_card.dart';
import 'package:assets/widgets/records/record_card_sizing.dart';
import 'package:assets/widgets/stock/stock_card.dart';
import 'package:assets/widgets/stock/stock_columns.dart';
import 'package:assets/widgets/stock/stock_list_header.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  tearDown(() => L10n.applyLanguage('zh'));

  test('股数使用当地量词、空格和词形，碎股按显示值选择单位', () {
    const units = {
      // 1、2、5、0.5 股
      'ar': 'سهم|سهمان|أسهم|سهم',
      'bn': 'শেয়ার',
      'cs': 'akcie|akcie|akcií|akcie',
      'da': 'aktie|aktier|aktier|aktie',
      'de': 'Aktie|Aktien',
      'el': 'μετοχή|μετοχές',
      'en': 'share|shares',
      'es': 'acción|acciones',
      'fi': 'osake|osaketta',
      'fr': 'action|actions|actions|action',
      'he': 'מניה|מניות|מניות|מניה',
      'hi': 'शेयर',
      'id': 'saham',
      'it': 'azione|azioni',
      'ja': '株',
      'ko': '주',
      'ms': 'saham',
      'nb': 'aksje|aksjer',
      'nl': 'aandeel|aandelen',
      'pl': 'akcja|akcje|akcji|akcji',
      'pt_BR': 'ação|ações|ações|ação',
      'pt_PT': 'ação|ações',
      'ro': 'acțiune|acțiuni',
      'ru': 'акция|акции|акций|акции',
      'sv': 'aktie|aktier',
      'th': 'หุ้น',
      'tr': 'hisse',
      'uk': 'акція|акції|акцій|акції',
      'vi': 'cổ phiếu',
      'zh': '股',
      'zh_Hant': '股',
    };
    expect(units.keys, unorderedEquals(L10n.languages.keys));
    for (final entry in units.entries) {
      L10n.applyLanguage(entry.key);
      final gap = const {'zh', 'zh_Hant', 'ja', 'ko'}.contains(entry.key)
          ? ''
          : ' ';
      final names = entry.value.split('|');
      for (final (i, number) in ['1', '2', '5', '0.5'].indexed) {
        final unit = i < names.length ? names[i] : names.last;
        expect(
          CurrencyUtil.formatStockShares(double.parse(number)),
          '${CurrencyUtil.localizeNumericText(number)}$gap$unit',
          reason: entry.key,
        );
      }
    }
    for (final (lang, count, label) in [
      ('en', 0.0, '0 shares'),
      ('en', 100.0, '100 shares'),
      ('en', .99999, '1 share'),
      ('en', 1.00001, '1 share'),
      ('en', 1.0001, '1.0001 shares'),
      ('fr', 1.75, '1,75 action'),
      ('da', 1.75, '1,75 aktie'),
      ('he', .75, '0.75 מניה'),
      ('he', 1.25, '1.25 מניות'),
      ('pt_BR', 1.75, '1,75 ação'),
      ('pt_PT', 1.75, '1,75 ações'),
      ('ru', 11.0, '11 акций'),
      ('ru', 21.0, '21 акция'),
      ('uk', 22.0, '22 акції'),
      ('pl', 12.0, '12 akcji'),
      ('pl', 22.0, '22 akcje'),
      ('ro', 20.0, '20 de acțiuni'),
      ('ar', 11.0, '11 سهم'),
      ('cs', 21.0, '21 akcií'),
    ]) {
      L10n.applyLanguage(lang);
      expect(CurrencyUtil.formatStockShares(count), label, reason: lang);
    }
    expect(CurrencyUtil.formatStockShares(double.nan), '—');
  });

  test('交易股数保留方向，单价乘股数的算式不附加单位', () {
    L10n.applyLanguage('en');
    final buy = RecordCardContent.operation(stock(), trade(shares: 1));
    final sell = RecordCardContent.operation(
      stock(),
      trade(type: StockConfig.opSellType, shares: .5),
    );
    expect(buy.trailing, '+1 share');
    expect(sell.trailing, '-0.5 shares');
    expect(sell.detail, isNot(contains('share')));
    for (final language in ['ar', 'he']) {
      L10n.applyLanguage(language);
      for (final sign in ['+', '-']) {
        expect(
          CurrencyUtil.formatStockShares(.5, sign: sign),
          startsWith('\u2066${sign}0.5\u2069 '),
          reason: language,
        );
      }
    }
  });

  testWidgets('持仓和交易股数保持单行，按阅读方向对齐，窄屏大字不挤占相邻列', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final hidden = PrivacyService.instance.hideAmounts;
    final previous = hidden.value;
    addTearDown(() => hidden.value = previous);
    hidden.value = false;
    const shares = 123456.7891;
    final item = stock(shares: shares);
    final operation = trade(shares: shares);
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      final rtl = L10n.isRtl;
      final content = RecordCardContent.operation(item, operation);
      final label = CurrencyUtil.formatStockShares(shares);
      for (final (width, scale) in [(320.0, 1.5), (430.0, 1.0), (768.0, 1.0)]) {
        tester.view.physicalSize = Size(width, 1000);
        await tester.pumpWidget(
          MaterialApp(
            locale: L10n.currentLocale,
            supportedLocales: L10n.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 1000),
                  textScaler: TextScaler.linear(scale),
                ),
                child: Builder(
                  builder: (context) => Column(
                    children: [
                      StockListHeader(
                        sortColumn: 'holdings',
                        sortAscending: false,
                        onColumnTap: (_) {},
                        filterMarket: null,
                        onMarketChanged: (_) {},
                        stockCount: 1,
                      ),
                      StockCard(
                        stock: item,
                        isExpanded: false,
                        onExpandTap: () {},
                        onRecordTap: (_) {},
                        onAdd: () {},
                        onReduce: () {},
                        onDividend: () {},
                        onMoreTap: (_) {},
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: StockRecordCard(
                          stock: item,
                          content: content,
                          height: RecordCardSizing.height(
                            context,
                            width,
                            item,
                            [operation],
                            const [],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final reason = '$language / $width';
        final header = tester.getRect(find.text(StockConfig.homeHoldingHeader));
        final quantity = find.text(label);
        final tradeShares = find.text(content.trailing);
        for (final field in [quantity, tradeShares]) {
          expect(tester.widget<Text>(field).maxLines, 1, reason: reason);
        }
        final holding = tester.getRect(quantity);
        final trailing = tester.getRect(tradeShares);
        final amount = tester.getRect(
          find.descendant(
            of: find.byType(StockRecordCard),
            matching: find.text(content.summary),
          ),
        );
        expect(
          rtl ? holding.left : holding.right,
          closeTo(rtl ? header.left : header.right, .1),
          reason: reason,
        );
        expect(
          rtl ? trailing.left : trailing.right,
          closeTo(rtl ? amount.left : amount.right, .1),
          reason: reason,
        );
        final columns = tester.widget<StockColumns>(
          find.descendant(
            of: find.byType(StockCard),
            matching: find.byType(StockColumns),
          ),
        );
        final column = tester.getRect(find.byWidget(columns.holdings));
        expect(
          holding.left,
          greaterThanOrEqualTo(column.left - .1),
          reason: reason,
        );
        expect(
          holding.right,
          lessThanOrEqualTo(column.right + .1),
          reason: reason,
        );
        expect(tester.takeException(), isNull, reason: reason);
      }
    }
    hidden.value = true;
    await tester.pump();
    expect(find.text(CurrencyUtil.formatStockShares(shares)), findsNothing);
    expect(find.textContaining('123456.7891'), findsNothing);
  });
}
