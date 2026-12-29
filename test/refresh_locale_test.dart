import 'package:assets/widgets/common/empty_state_widget.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/utils/center_toast.dart';
import 'package:assets/widgets/common/detail_list_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

void main() {
  final original = L10n.deviceLocale;
  tearDown(() {
    L10n.deviceLocale = original;
    L10n.applyLanguage(L10n.langZh);
  });

  test('比较日与刷新提示沿用香港、台湾和葡语地区用词', () {
    for (final (region, close) in [('HK', '收市價'), ('TW', '收盤價')]) {
      L10n.deviceLocale = Locale('zh', region);
      L10n.applyLanguage(L10n.langZhHant);
      expect(L10n.t('dailyComparisonTimeHelp'), contains(close));
      expect(L10n.t('profitNotUpdated'), contains(L10n.t('assetTodayProfit')));
    }
    for (final (region, close, withdrawal) in [
      ('pt_BR', 'fechamento', 'saques'),
      ('pt_PT', 'fecho', 'levantamentos'),
    ]) {
      L10n.applyLanguage(region);
      expect(L10n.t('dailyComparisonTimeHelp'), contains(close));
      expect(L10n.t('dashboardDailyHelp'), contains(withdrawal));
    }
  });

  testWidgets('各语言的比较日期、估算说明和刷新原因适配窄屏大字', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 680);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final lang in [...L10n.languages.keys, 'zh_HK']) {
      L10n.deviceLocale = lang == 'zh_HK'
          ? const Locale('zh', 'HK')
          : L10n.languages[lang]!.locale;
      L10n.applyLanguage(L10n.langSystem);
      final date = DateFormat.yMd(L10n.intlLocale)
          .format(DateTime(2026, 12, 29));
      final label = L10n.t('comparisonDate');
      expect('{date}'.allMatches(label), hasLength(1), reason: lang);
      final help = L10n.dailyComparisonHelp('dashboardDailyHelp');
      expect(help, contains('≈'), reason: lang);
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(lang),
          builder: (_, child) => Directionality(
            textDirection: L10n.isRtl ? TextDirection.rtl : TextDirection.ltr,
            child: child!,
          ),
          home: Scaffold(
            body: DetailListSheet(
              title: label.replaceAll('{date}', date),
              header: null,
              note: help,
              numberNotes: true,
              showNoteWhenEmpty: true,
              empty: EmptyStateWidget(
                icon: Icons.show_chart,
                title: L10n.t('profitNoData'),
              ),
              itemCount: 0,
              itemBuilder: (_, _) => const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final line in help.split('\n\n')) {
        expect(find.text(line), findsOneWidget, reason: lang);
      }
      final context = tester.element(find.byType(DetailListSheet));
      for (final message in [
        L10n.t('profitVerifying'),
        "${L10n.t('profitNotUpdated')}\n${L10n.t('corporateSourceConflict')}",
      ]) {
        CenterToast.warning(context, message);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text(message), findsOneWidget, reason: lang);
        expect(tester.takeException(), isNull, reason: lang);
        await tester.pump(CenterToast.duration);
        await tester.pumpAndSettle();
      }
    }
  });
}
