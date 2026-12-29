import '../../ai/feeds/feed_source.dart';
import '../../ai/core/research_agent.dart';
import '../../ai/research/research_desk.dart';
import '../../ai/core/research_plan.dart';
import '../../ai/core/research_runtime.dart';
import '../../l10n/l10n.dart';

/// Each preview owns its journals. Fictional feeds never reach a transport.
class DemoResearchDesk extends ResearchDesk {
  DemoResearchDesk() : super(transient: true);

  static const _topics = {
    'preset.us-macro': (
      ['demoMacroRates', 'demoMacroInflation'],
      ['Policy rate held at 4%', 'Core inflation slows from 3.2% to 2.8%'],
    ),
    'preset.company': (
      ['demoCompanySales', 'demoCompanyMargin'],
      ['Quarterly sales rise 8%', 'Gross margin falls from 42% to 39%'],
    ),
    'preset.ai-chips': (
      ['demoChipOrders', 'demoChipCapacity'],
      ['AI chip orders rise 20%', 'Packaging capacity grows just 5%'],
    ),
  };

  Future<List<ResearchAgent>> samples(List<ResearchAgent> presets) async {
    final now = DateTime.now();
    final result = <ResearchAgent>[];
    for (final a in presets) {
      final topic = _topics[a.id];
      if (topic == null) continue;
      final (insight, headlines) = topic;
      final j = journal(a.id);
      final feeds = <FeedSpec>[];
      final events = <PublicEvidence>[];
      final label = L10n.t('demoResearch');
      for (final (i, headline) in headlines.indexed) {
        final branch = switch (a.id) {
          'preset.us-macro' =>
            i == 0 ? ResearchBranch.central : ResearchBranch.macro,
          'preset.company' => ResearchBranch.company,
          _ => ResearchBranch.chips,
        };
        final address = 'https://sample-${i + 1}.invalid/${a.id}';
        final id = FeedSource(address, branch).id;
        feeds.add((
          address: address,
          branch: branch,
          purpose: '${L10n.t('exploreFeed')} · ${i + 1}',
        ));
        final event = (
          id: id,
          version: 1,
          branch: branch,
          source: Uri.parse(address),
          publishedAt: now.subtract(Duration(hours: i == 0 ? 180 : 2)),
          fact: headline,
        );
        events.add(event);
        j.events[id] = event;
        j.origins[id] = id;
        j.checked[id] = now.millisecondsSinceEpoch;
      }
      final older = now.subtract(const Duration(days: 3));
      final note = ResearchNote(
        L10n.t('demoMemo'),
        older,
        origin: older.microsecondsSinceEpoch,
      );
      ResearchReport report(
        DateTime time,
        String text,
        List<PublicEvidence> items, {
        String? source,
        ReportReview? review,
      }) => ResearchReport(
        time,
        label,
        items,
        [(text: text, evidenceIds: items.map((e) => e.id).toSet())],
        stocks: a.plan.stocks,
        noteVersions: source == null && time == now
            ? ResearchNote.versions([note])
            : const {},
        selection: (
          candidates: items.length,
          selected: items.length,
          originals: items.where((e) => e.id == events.first.id).length,
          summaries: items.where((e) => e.id != events.first.id).length,
        ),
        coverage: items
            .map((item) => item.id == events.first.id ? 'O' : 'S')
            .join(),
        sourceReportKeys: time == now
            ? [
                for (var i = 0; i < events.length; i++)
                  now
                      .subtract(Duration(minutes: 10 + i))
                      .microsecondsSinceEpoch,
              ]
            : const [],
        sourceId: source,
        review: review,
        prompts: a.prompts.snapshot(
          review != null
              ? PromptKind.trend
              : source == null
              ? PromptKind.combined
              : PromptKind.source,
        ),
        topic: a.name,
      );
      final past = report(older, L10n.t(insight.first), [events.first]);
      j.reports.addAll([
        report(now, insight.map(L10n.t).join(' '), events),
        for (final (i, event) in events.indexed)
          report(now.subtract(Duration(minutes: 10 + i)), L10n.t(insight[i]), [
            event,
          ], source: event.id),
        report(
          now.subtract(const Duration(minutes: 15)),
          L10n.t(insight.last),
          events,
          review: ReportReview(
            MemoryReview(
              entries: const [],
              bins: const [],
              tracking: const [],
              packet: events,
              sources: {for (final event in events) event.source.host: 1},
              current: 1,
              previous: 1,
              linked: 1,
              revisions: 0,
              sinceReport: null,
              cursor: 2,
              days: 7,
              boundary: now.subtract(const Duration(days: 7, minutes: 15)),
            ),
          ),
        ),
        past,
      ]);
      await setFeedback(
        a.id,
        past,
        ReportFeedback(
          rating: 4,
          comment: L10n.t('demoReview'),
          updated: older,
        ),
      );
      result.add(a.copyWith(plan: a.plan.withSources(feeds), notes: [note]));
    }
    return result;
  }
}
