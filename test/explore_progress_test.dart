import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:assets/ai/models/model_calls.dart';
import 'package:assets/ai/research/research_journal.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/explore/report_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => L10n.applyLanguage('zh'));
  test('screening reports actual batch ranges and reranking', () async {
    final items = <PublicEvidence>[
      for (var i = 0; i < 65; i++)
        (
          id: 'e$i',
          version: 1,
          branch: ResearchBranch.company,
          publishedAt: DateTime.utc(2026),
          source: Uri.parse('https://example.org/$i'),
          fact: 'News $i',
        ),
    ];
    final ranges = <(int, int, int)>[];
    final selected = await screenHeadlines(
      items,
      (batch) async => [1],
      limit: 2,
      onBatch: (start, end, total) => ranges.add((start, end, total)),
    );
    expect(ranges, [(1, 32, 65), (33, 64, 65), (65, 65, 65), (1, 3, 3)]);
    expect(selected, [items.first]);
  });
  test(
    'generation time survives report round trip, including hour rollover',
    () {
      const duration = Duration(
        hours: 1,
        minutes: 3,
        seconds: 9,
        milliseconds: 810,
      );
      final r = ResearchReport(
        DateTime.utc(2026),
        'test',
        [],
        [],
        generationTime: duration,
      );
      final saved = ResearchReport.fromJson(r.toJson());
      expect(saved.generationTime, duration);
      expect(reportDuration(duration), '01:03:09');
      expect(
        ResearchReport.fromJson(r.toJson()..remove('elapsedMs')).generationTime,
        isNull,
      );
    },
  );
  testWidgets('bar advances only on updates and never replays another task', (
    t,
  ) async {
    Widget panel(int units, {String id = 'a', bool reduce = false}) =>
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(disableAnimations: reduce),
              child: ReportProgress(
                key: ValueKey(id),
                stage: '报告',
                units: units,
                detail: '',
                elapsed: () => Duration.zero,
                onCancel: null,
              ),
            ),
          ),
        );
    double value() => t
        .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
        .value!;
    await t.pumpWidget(panel(0));
    expect(find.text('0%'), findsOneWidget);
    expect(value(), 0);
    await t.pumpWidget(panel(600));
    await t.pump(const Duration(milliseconds: 100));
    expect(value(), allOf(greaterThan(0), lessThan(.6)));
    await t.pump(const Duration(seconds: 2));
    expect(value(), .6);
    await t.pump(const Duration(seconds: 2));
    expect(value(), .6);
    await t.pumpWidget(panel(200, id: 'b'));
    expect(value(), .2);
    await t.pumpWidget(panel(800, id: 'b', reduce: true));
    expect(value(), .8);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('progress ticks locally across phases and stops on disposal', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    var time = const Duration(seconds: 59);
    var cancelled = false;
    var opens = 0;
    var builds = 0;
    Widget panel(String stage) => MaterialApp(
      theme: AppTheme.data(Brightness.dark),
      home: Scaffold(
        body: Builder(
          builder: (context) {
            builds++;
            return MediaQuery.withClampedTextScaling(
              minScaleFactor: 1.6,
              maxScaleFactor: 1.6,
              child: ReportProgress(
                stage: stage,
                units: 559,
                detail: '已处理资讯源 1/3 · example.org · 资讯 33–64/65',
                elapsed: () => time,
                onOpen: () => opens++,
                onCancel: () => cancelled = true,
              ),
            );
          },
        ),
      ),
    );
    await t.pumpWidget(panel('正在筛选标题'));
    expect(find.text('55%'), findsOneWidget);
    expect(
      t
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      .559,
    );
    final before = builds;
    expect(find.textContaining('00:59'), findsOneWidget);
    time = const Duration(minutes: 1);
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('01:00'), findsOneWidget);
    expect(builds, before);
    await t.pumpWidget(panel('正在撰写资讯报告'));
    expect(find.textContaining('01:00'), findsOneWidget);
    await t.tap(find.textContaining('01:00'));
    expect(opens, 1);
    await t.tap(find.text('取消'));
    expect(opens, 1);
    expect(cancelled, isTrue);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
    expect(t.takeException(), isNull);
  });
}
