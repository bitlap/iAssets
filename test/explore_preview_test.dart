import 'package:assets/ai/core/research_presets.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/demo/demo_research.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/app_ui.dart';
import 'package:assets/widgets/common/detail_panel.dart';
import 'package:assets/widgets/common/dialog_utils.dart';
import 'package:assets/widgets/explore/explore_page.dart';
import 'package:assets/widgets/usage_guide.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'support/pro_fixtures.dart';

void main() {
  setUpAll(() => initializeDateFormatting());
  setUp(() => L10n.applyLanguage('zh'));
  testWidgets('wide screens keep history beside the active agent', (t) async {
    await t.binding.setSurfaceSize(const Size(1024, 1100));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.data(Brightness.light),
        home: ExplorePage.preview(),
      ),
    );
    await t.pumpAndSettle();
    Finder key(String k) => find.byKey(ValueKey(k));
    expect(key('report-history'), findsNothing);
    expect(
      t.getRect(key('history-search')).left,
      greaterThan(t.getRect(key('latest-report')).right),
    );
    expect(find.text('全部 5'), findsOneWidget);
    expect(key('history-reviewed'), findsNothing);
    await t.tap(key('latest-report'));
    await t.pumpAndSettle();
    expect(
      t
          .getRect(
            find.descendant(
              of: key('research-detail'),
              matching: key('explore-back'),
            ),
          )
          .left,
      greaterThan(t.getRect(key('latest-report')).right),
    );
    await t.tap(
      find.descendant(
        of: key('research-detail'),
        matching: key('explore-back'),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(key('history-search'), L10n.t('demoReview'));
    await t.pumpAndSettle();
    expect(find.text('全部 1'), findsOneWidget);
    await t.tap(find.text(L10n.t('exploreCompany')));
    await t.pumpAndSettle();
    expect(find.text('全部 5'), findsOneWidget);
    await t.tap(key('latest-report'));
    await t.pumpAndSettle();
    await t.binding.setSurfaceSize(const Size(390, 920));
    await t.pumpAndSettle();
    expect(key('explore-back'), findsNWidgets(2));
    await t.tap(
      find.descendant(
        of: key('research-detail'),
        matching: key('explore-back'),
      ),
    );
    await t.pumpAndSettle();
    expect(key('history-search'), findsNothing);
    expect(key('report-history'), findsOneWidget);
  });

  test(
    'each demo has local sources, notes, reviewed history and fresh state',
    () async {
      for (final lang in L10n.languages.keys) {
        L10n.applyLanguage(lang);
        final desk = DemoResearchDesk();
        final agents = await desk.samples(researchPresets(L10n.t));
        expect(agents, hasLength(3));
        for (final agent in agents) {
          final journal = desk.journal(agent.id);
          expect(journal.visible(agent), hasLength(2));
          expect(
            journal.events.values.every(
              (e) => e.source.host.endsWith('.invalid'),
            ),
            isTrue,
          );
          expect(agent.notes.single.text, L10n.t('demoMemo'));
          expect(journal.reports.first.events, hasLength(2));
          expect(
            journal.reports.where((r) => r.sourceId != null),
            hasLength(2),
          );
          expect(journal.reports.last.feedback!.rating, 4);
          expect(
            journal.reports.last.matchesHistory(L10n.t('demoReview'), ''),
            isTrue,
          );
          expect(DemoResearchDesk().journal(agent.id).reports, isEmpty);
        }
      }
    },
  );
  testWidgets(
    'free guide preview opens history, sources and reports without configuration',
    (t) async {
      await setTestPro(enabled: false);
      bool? start;
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  final choice = await showUsageGuide(context, 'USD');
                  if (context.mounted &&
                      choice?.action == GuideAction.explore) {
                    start = await showResearchPreview(context);
                  }
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      Finder key(String k) => find.byKey(ValueKey(k));
      await tap(find.text('open'));
      await tap(key('guide-explore'));
      expect(key('agent-settings'), findsNothing);
      expect(key('new-researcher'), findsNothing);
      expect(find.text(L10n.t('getReport')), findsNothing);
      await tap(find.text(L10n.t('exploreCompany')));
      expect(find.textContaining('0.3%'), findsOneWidget);
      await tap(key('latest-report'));
      expect(key('delete-report'), findsNothing);
      await tap(find.text('[1]'));
      expect(find.text('Quarterly sales rise 8%'), findsOneWidget);
      final dialog = find.byType(InfoDialog);
      await tap(
        find.descendant(of: dialog, matching: find.byType(FilledButton)),
      );
      expect(dialog, findsNothing);
      await tap(key('report-prompts'));
      expect(find.text('角色提示词'), findsOneWidget);
      expect(find.text('综合报告提示词'), findsOneWidget);
      expect(find.text('资讯报告提示词'), findsNothing);
      expect(find.text(L10n.t('defaultCombined')), findsOneWidget);
      await tap(key('report-prompts'));
      await t.pageBack();
      await t.pumpAndSettle();
      expect(key('add-note'), findsNothing);
      await tap(key('report-history'));
      expect(find.text('全部 5'), findsOneWidget);
      await tap(find.text('趋势 1'));
      expect(find.textContaining(L10n.t('researchReview')), findsOneWidget);
      await tap(find.text('资讯 2'));
      expect(find.textContaining('★★★★'), findsNothing);
      await tap(find.text('综合 2'));
      expect(key('history-reviewed'), findsNothing);
      expect(find.textContaining('研究笔记 · 1'), findsWidgets);
      await t.enterText(key('history-search'), L10n.t('demoReview'));
      await t.pumpAndSettle();
      expect(find.textContaining('★★★★'), findsOneWidget);
      expect(find.text('全部 1'), findsOneWidget);
      expect(find.text('综合 1'), findsOneWidget);
      expect(find.text('资讯 0'), findsOneWidget);
      final trend = key('report-type-trend');
      final tab = t.element(trend);
      final origin = t.getTopLeft(trend);
      await t.tap(trend);
      for (final ms in [0, 16, 80, 200]) {
        await t.pump(Duration(milliseconds: ms));
        expect(t.element(trend), same(tab));
        expect(t.getTopLeft(trend), origin);
        expect(find.text(L10n.t('aiNoMatch')), findsOneWidget);
        expect(find.textContaining('★★★★'), findsNothing);
      }
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(key('open-news'));
      await tap(find.byType(ExpansionTile).first);
      await tap(find.text('Quarterly sales rise 8%'));
      expect(find.textContaining(L10n.t('relatedReports')), findsOneWidget);
      expect(find.textContaining('sample-1.invalid'), findsNothing);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(key('history-news'));
      expect(find.text('资讯 2'), findsOneWidget);
      expect(find.textContaining(L10n.t('researchReview')), findsNothing);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(find.text(L10n.t('exploreReport')));
      expect(key('history-news'), findsNothing);
      await tap(key('rating-5'));
      await tap(key('save-contributions'));
      final desk = t
          .widget<ExplorePage>(find.byType(ExplorePage, skipOffstage: false))
          .desk!;
      expect(
        desk
            .journal('preset.company')
            .reports
            .any((r) => r.feedback?.rating == 5),
        isTrue,
      );
      await t.pageBack();
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();
      final previewPage = t.widget<ExplorePage>(find.byType(ExplorePage));
      final demoNote = find.text(L10n.t('demoMemo'));
      await tap(key('latest-report'));
      await t.scrollUntilVisible(
        demoNote,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(demoNote);
      expect(find.byKey(const ValueKey('edit-note')), findsOneWidget);
      expect(find.text('Quarterly sales rise 8%'), findsOneWidget);
      final report = previewPage.desk!.journal('preset.company').reports.first;
      final original = previewPage.desk!.journal('preset.company').reports.last;
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.binding.setSurfaceSize(const Size(320, 1100));
      await t.pumpAndSettle();
      final current = find.textContaining(L10n.t('currentReport'));
      final label = t.widget<Text>(current);
      final spans = (label.textSpan! as TextSpan).children!.cast<TextSpan>();
      expect(spans.first.style?.color, AppColors.accent);
      expect(label.style?.color, TextStyles.body13Grey.color);
      expect(spans.last.style?.color, isNull);
      expect(
        t.getBottomLeft(demoNote).dy,
        lessThan(
          t.getTopLeft(find.textContaining(L10n.t('activityEnabled')).first).dy,
        ),
      );
      final lastCard = find
          .ancestor(
            of: key('note-report-${original.key}'),
            matching: find.byType(DetailPanel),
          )
          .first;
      final sources = find.text(L10n.t('exploreFeed'));
      expect(
        t.getTopLeft(sources).dy - t.getBottomLeft(lastCard).dy,
        closeTo(AppLayout.sectionGap, 1),
      );
      for (final item in [report, original]) {
        final tile = key('note-report-${item.key}');
        final model = find.descendant(
          of: tile,
          matching: find.textContaining(item.model),
        );
        final date = find.descendant(
          of: tile,
          matching: find.text(AppDateTime.timestamp(item.time)),
        );
        expect(
          t.getTopLeft(date).dy - t.getBottomLeft(model).dy,
          closeTo(AppLayout.listItemGap, 0.01),
        );
        expect(
          find.descendant(
            of: key('note-report-${item.key}'),
            matching: find.byIcon(Icons.chevron_right),
          ),
          findsOneWidget,
        );
      }
      await t.binding.setSurfaceSize(null);
      await t.pumpAndSettle();
      await tap(key('note-report-${original.key}'));
      expect(find.byKey(const ValueKey('report-evidence')), findsOneWidget);
      expect(key('report-selection'), findsNothing);
      await tap(key('report-evidence'));
      expect(find.byKey(const ValueKey('report-selection')), findsOneWidget);
      expect(find.byKey(const ValueKey('report-input-counts')), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(key('edit-note'), findsOneWidget);
      await tap(key('note-report-${report.key}'));
      final input = key('report-note');
      expect(key('add-note'), findsNothing);
      expect(t.widget<TextField>(input).controller!.text, isEmpty);
      expect(
        t.widget<FilledButton>(key('save-contributions')).onPressed,
        isNull,
      );
      await t.enterText(input, 'preview note');
      await t.pump();
      expect(t.widget<SwitchListTile>(key('report-memory')).value, isTrue);
      expect(
        t.getBottomLeft(key('report-memory')).dy,
        lessThan(t.getTopLeft(input).dy),
      );
      await tap(key('save-contributions'));
      await t.enterText(input, 'unsaved draft');
      await t.pumpAndSettle();
      final controller = t.widget<TextField>(input).controller;
      await tap(key('note-details'));
      expect(find.textContaining(L10n.t('noteOrigin')), findsOneWidget);
      expect(find.textContaining(L10n.t('activityEnabled')), findsOneWidget);
      await tap(key('note-report-${report.key}'));
      expect(t.widget<TextField>(input).controller, same(controller));
      expect(controller!.text, 'unsaved draft');
      await t.enterText(input, 'edited note');
      await tap(key('report-memory'));
      await tap(key('save-contributions'));
      await tap(key('note-details'));
      expect(find.text('edited note'), findsOneWidget);
      expect(find.textContaining(L10n.t('activityDisabled')), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        key('start-explore'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(key('start-explore'));
      expect(start, isTrue);
      expect(find.byType(ExplorePage), findsNothing);
      await tap(find.text('open'));
      await tap(key('guide-explore'));
      await tap(find.text(L10n.t('exploreCompany')));
      expect(find.text('preview note'), findsNothing);
      final reopened = t.widget<ExplorePage>(find.byType(ExplorePage)).desk!;
      expect(
        reopened
            .journal('preset.company')
            .reports
            .any((r) => r.feedback?.rating == 5),
        isFalse,
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );
}
