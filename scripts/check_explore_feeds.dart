// Run explicitly with flutter test --no-pub scripts/check_explore_feeds.dart.
// The normal offline test suite never requests external feeds.
import 'dart:convert';
import 'dart:io';
import 'dart:collection';

import 'package:assets/ai/core/research_failure.dart';
import 'package:assets/ai/feeds/feed_throttle.dart';
import 'package:assets/ai/feeds/market_data.dart';
import 'package:assets/ai/feeds/sec_facts.dart';
import 'package:assets/ai/feeds/sec_filings.dart';
import 'package:assets/ai/storage/research_database.dart';
import 'package:assets/ai/feeds/feed_source.dart';
import 'package:assets/ai/feeds/feed_rights.dart';
import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final snapshots = Platform.environment['FEED_SNAPSHOTS'];
  // Initialize rootBundle for catalog checks. Only this explicit live audit
  // should use the real transport instead of Flutter's test stub.
  final transport = HttpOverrides.current;
  TestWidgetsFlutterBinding.ensureInitialized();
  if (snapshots == null) HttpOverrides.global = transport;
  test('parse each catalog entry with the production feed adapters', () async {
    final rows = jsonDecode(
      File('assets/explore/feeds.json').readAsStringSync(),
    ) as List;
    FeedThrottle? throttle;
    if (snapshots == null) {
      final dir = await Directory.systemTemp.createTemp('feed-audit-');
      addTearDown(() => dir.delete(recursive: true));
      throttle = FeedThrottle(ResearchDatabase(dir));
    }
    final sec = Platform.environment['CHECK_SEC'] == '1';
    final omitted = <String>{};
    if (sec) {
      if (snapshots != null) fail('CHECK_SEC requires live requests');
      final companies = jsonDecode(
        File('assets/explore/companies.json').readAsStringSync(),
      ) as Map;
      rows.clear();
      for (final company in companies.values) {
        if (company['cik'] case final String cik) {
          if (company['noUsdFacts'] == true) omitted.add(SecFacts.url(cik));
          for (final url in [
            SecFilings.url(cik).toString(),
            MarketData.company(cik),
            SecFacts.url(cik),
          ]) {
            rows.add(<String, dynamic>{
              'group': 'sec',
              'category': 'company',
              'url': url,
            });
          }
        }
      }
    }
    final hosts = <String, List<Map<String, dynamic>>>{};
    for (final Map<String, dynamic> row in rows) {
      final url = row['url'] as String;
      expect(ResearchPlan.accepts(url), isTrue);
      hosts.putIfAbsent(sec ? 'sec' : Uri.parse(url).host, () => []).add(row);
    }
    final queue = Queue.of(
      hosts.values.toList()..sort((a, b) => b.length.compareTo(a.length)),
    );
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
            throttle: throttle,
          );
          try {
            final events = snapshots == null
                ? (await feed.fetch((topicId: '', cursor: null))).events
                : feed.parse(
                    await File('$snapshots/${researchId(url)}').readAsString(),
                    catalog: true,
                  );
            final links =
                events.map((e) => e.source.toString()).toSet().toList()..sort();
            if (links.isEmpty) {
              if (!omitted.contains(url)) {
                failures.add('No usable entries: $url');
              }
              results.add([row['group'], url, 0, ''].join('\t'));
              continue;
            }
            if (omitted.contains(url)) {
              failures.add('USD facts now available: $url');
            }
            if (url != FeedRights.dolReleases && feed.excerpts.isNotEmpty) {
              failures.add('Expected headlines without body text: $url');
            }
            final fingerprint = researchId(jsonEncode(links));
            final duplicate = fingerprints[fingerprint];
            if (!sec && duplicate != null) {
              failures.add('Same collection: $url and $duplicate');
            }
            fingerprints[fingerprint] = url;
            final latest = events
                .map((e) => e.publishedAt)
                .reduce((a, b) => a.isAfter(b) ? a : b)
                .toUtc()
                .toIso8601String()
                .substring(0, 10);
            results.add([row['group'], url, events.length, latest].join('\t'));
          } catch (e) {
            if (omitted.contains(url) &&
                e is ResearchFailure &&
                e.status == 404) {
              results.add([row['group'], url, 0, ''].join('\t'));
              continue;
            }
            final reason = e is ResearchFailure
                ? '${e.status ?? "-"} ${e.key}'
                : e.runtimeType;
            failures.add('$url ($reason)');
          }
        }
      }
    }

    await Future.wait(List.generate(4, (_) => worker()));
    Directory('output').createSync(recursive: true);
    final name = sec ? 'sec' : 'feed';
    File('output/$name-errors.txt').writeAsStringSync(failures.join('\n'));
    File('output/$name-check.tsv').writeAsStringSync(
      'group\turl\titems\tlatest_utc\n${(results..sort()).join('\n')}\n',
    );
    expect(failures, isEmpty);
    expect(results, hasLength(rows.length));
  }, timeout: const Timeout(Duration(minutes: 45)));
}
