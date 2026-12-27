import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/storage/research_database.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/empty_state_widget.dart';
import 'package:assets/widgets/explore/explore_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Archive extends ResearchArchive {
  _Archive() : super(const ResearchDatabase(null));
  final MemoryEntry row = (
    event: (
      id: 'story',
      version: 1,
      branch: ResearchBranch.company,
      publishedAt: DateTime(2026),
      source: Uri.parse('https://example.org/story'),
      fact: 'Story title',
    ),
    body: '',
    sequence: 1,
    corrected: false,
  );
  @override
  Future<Map<String, Journal>> load({bool includeReports = true}) async => {};
  @override
  Future<List<MemoryEntry>> versions(String id, String event) async => [row];
  @override
  Future<bool> current(String id, List<PublicEvidence> packet) async => true;
  @override
  Future<MemoryReview> review(
    ResearchAgent agent, {
    String query = '',
    int days = 90,
    int limit = 40,
    DateTime? now,
  }) async => MemoryReview(
    entries: [row],
    bins: [1],
    sources: {'example.org': 1},
    sinceReport: null,
    current: 1,
    previous: 0,
    revisions: 0,
    cursor: 1,
    tracking: [],
    packet: [row.event],
    days: days,
    boundary: DateTime(2026),
  );
}

class _Desk extends ResearchDesk {
  void clearReports(String id) {
    journal(id).reports.clear();
    notifyListeners();
  }

  final _archive = _Archive();
  @override
  _Archive get archive => _archive;
}

void main() {
  for (final entry in ['research-memory', 'open-news']) {
    testWidgets('$entry opens evidence details and linked reports', (t) async {
      L10n.applyLanguage('zh');
      final store = MemoryResearchStore();
      final desk = _Desk();
      final source = FeedSource(
        'https://example.org/rss',
        ResearchBranch.company,
      );
      final agent = ResearchAgent(
        id: 'test',
        name: 'Research',
        plan: ResearchPlan(
          subscriptions: [
            (
              address: source.address,
              branch: source.branch,
              purpose: 'Example',
            ),
          ],
        ),
      );
      await store.save([agent]);
      final report = ResearchReport(
        DateTime(2026),
        'model',
        [desk.archive.row.event],
        [
          (text: 'Cited finding', evidenceIds: {'story'}),
        ],
        sourceId: source.id,
      );
      final journal = desk.journal(agent.id);
      journal.reports.add(report);
      journal.events['story'] = desk.archive.row.event;
      journal.origins['story'] = source.id;
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: ExplorePage(store: store, desk: desk),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await t.scrollUntilVisible(
          finder,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      await tap(find.byKey(ValueKey(entry)));
      if (entry == 'open-news') await tap(find.byType(ExpansionTile).first);
      expect(find.byTooltip(L10n.t('reportHistory')), findsNothing);
      expect(find.textContaining('关联报告 · 1'), findsOneWidget);
      await tap(find.text('Story title'));
      expect(find.textContaining(L10n.t('relatedReports')), findsOneWidget);
      expect(find.text('example.org'), findsOneWidget);
      await tap(find.text('Cited finding'));
      expect(find.byKey(const ValueKey('report-evidence')), findsOneWidget);
      expect(find.byKey(const ValueKey('add-note')), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      desk.clearReports(agent.id);
      await t.pumpAndSettle();
      final empty = find.byType(EmptyStateWidget);
      final group = find.descendant(of: empty, matching: find.byType(Row));
      final bounds = t.getRect(find.byType(CustomScrollView));
      final header = find
          .ancestor(of: find.text('关联报告 · 0'), matching: find.byType(Row))
          .first;
      expect(find.text(L10n.t('profitNoData')), findsOneWidget);
      expect(t.getCenter(group).dx, closeTo(bounds.center.dx, 1));
      expect(
        t.getCenter(group).dy,
        closeTo((t.getBottomLeft(header).dy + bounds.bottom) / 2, 1),
      );
    });
  }
}
