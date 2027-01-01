// Run explicitly with flutter test --no-pub scripts/check_explore_feeds.dart.
// The normal offline test suite never requests external feeds.
import 'dart:convert';
import 'dart:io';
import 'dart:collection';

import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/feeds/feed_rights.dart';
import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'parse each catalog entry with the production feed adapters',
    () async {
      final rows = jsonDecode(
        File('assets/explore/feeds.json').readAsStringSync(),
      ) as List;
      final snapshots = Platform.environment['FEED_SNAPSHOTS'];
      final hosts = <String, List<Map<String, dynamic>>>{};
      for (final Map<String, dynamic> row in rows) {
        final url = row['url'] as String;
        expect(ResearchPlan.accepts(url), isTrue);
        hosts.putIfAbsent(Uri.parse(url).host, () => []).add(row);
      }
      final queue = Queue.of(hosts.values);
      final failures = <String>[];
      final results = <String>[];
      final fingerprints = <String, String>{};
      Future<void> worker() async {
        while (queue.isNotEmpty) {
          for (final row in queue.removeFirst()) {
            final url = row['url'] as String;
            final feed = FeedSource(
              url,
              ResearchBranch.values.byName(row['category']),
            );
            try {
              final events = snapshots == null
                  ? (await feed.fetch((topicId: '', cursor: null))).events
                  : feed.parse(
                      await File('$snapshots/${researchId(url)}')
                          .readAsString(),
                      catalog: true,
                    );
              final links =
                  events.map((e) => e.source.toString()).toSet().toList()
                    ..sort();
              if (links.isEmpty ||
                  (url != FeedRights.dolReleases && feed.excerpts.isNotEmpty)) {
                failures.add('Expected headlines without body text: $url');
              }
              final fingerprint = researchId(jsonEncode(links));
              final duplicate = fingerprints[fingerprint];
              if (duplicate != null) {
                failures.add('Same collection: $url and $duplicate');
              }
              fingerprints[fingerprint] = url;
              final latest = events
                  .map((e) => e.publishedAt)
                  .reduce((a, b) => a.isAfter(b) ? a : b)
                  .toUtc()
                  .toIso8601String()
                  .substring(0, 10);
              results.add(
                [row['group'], url, events.length, latest].join('\t'),
              );
            } catch (e) {
              failures.add('$url (${e.runtimeType})');
            }
            if (snapshots == null) {
              await Future<void>.delayed(const Duration(seconds: 1));
            }
          }
        }
      }

      await Future.wait(List.generate(4, (_) => worker()));
      Directory('output').createSync(recursive: true);
      File('output/feed-check.tsv').writeAsStringSync(
        'group\turl\titems\tlatest_utc\n${(results..sort()).join('\n')}\n',
      );
      expect(failures, isEmpty);
      expect(results, hasLength(rows.length));
    },
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
