import '../core/research_failure.dart';
import '../core/research_runtime.dart';
import '../feeds/company_sources.dart';
import '../feeds/feed_source.dart';
import '../feeds/market_data.dart';
import '../feeds/official_data.dart';
import '../feeds/sec_facts.dart';
import '../core/research_agent.dart';
import 'research_journal.dart';

/// Only an empty source analysis can be omitted. Null means cancellation or
/// stale input. Screening, provider and final synthesis errors still propagate.
class SourceReportBatch {
  final reports = <ResearchReport>[];
  final omitted = <String>[];
  final insufficient = <String>[];

  Future<bool> collect(
    String label,
    Future<ResearchReport?> Function() write, {
    required bool combine,
  }) async {
    try {
      final report = await write();
      if (report == null) return false;
      reports.add(report);
    } on InsufficientEvidence {
      if (!combine) rethrow;
      insufficient.add(label);
    } on ResearchFailure catch (error) {
      if (!combine || error.key != 'aiReportEmpty') rethrow;
      omitted.add(label);
    }
    return true;
  }

  List<ResearchReport> finish() {
    if (reports.isEmpty && omitted.isNotEmpty) {
      throw const ResearchFailure('aiReportEmpty');
    }
    if (reports.isEmpty && insufficient.isNotEmpty) {
      throw const InsufficientEvidence();
    }
    return reports;
  }
}

/// A candidate's newest headline is an upper bound on its newest relevant one.
/// Keep the final inputs in subscription order for stable synthesis batches.
class CombinedSources {
  CombinedSources(
    this.limit, {
    this.supplemental = const {},
    this.direct = const {},
  });

  factory CombinedSources.forAgent(ResearchAgent agent) => CombinedSources(
    agent.combinedSourceLimit,
    direct: {
      for (final f in agent.plan.sources)
        if (OfficialData.matches(f.address) ||
            MarketData.matches(f.address) ||
            f.address == MarketData.census ||
            SecFacts.cik(f.address) != null)
          FeedSource(f.address, f.branch).id,
    },
    supplemental: {
      for (final f in agent.plan.sources)
        if (CompanySources.broadSearch(f.address))
          FeedSource(f.address, f.branch).id,
    },
  );
  final Set<String> supplemental, direct;
  int _priority(String id) => direct.contains(id)
      ? 0
      : supplemental.contains(id)
      ? 2
      : 1;
  final int limit;
  final _times = <String, DateTime>{};
  final _order = <String, int>{};

  static DateTime _latest(List<PublicEvidence> items) =>
      items.map((e) => e.publishedAt).reduce((a, b) => a.isAfter(b) ? a : b);

  int _compare(String a, String b, Map<String, DateTime> dates) {
    final rank = _priority(a).compareTo(_priority(b));
    if (rank != 0) return rank;
    final time = dates[b]!.compareTo(dates[a]!);
    return time != 0 ? time : _order[a]!.compareTo(_order[b]!);
  }

  Iterable<MapEntry<String, List<PublicEvidence>>> candidates(
    Map<String, List<PublicEvidence>> packets,
  ) sync* {
    if (packets.length <= limit) {
      yield* packets.entries;
      return;
    }
    final bounds = <String, DateTime>{};
    for (final entry in packets.entries) {
      if (entry.value.isEmpty) continue;
      _order[entry.key] = _order.length;
      bounds[entry.key] = _latest(entry.value);
    }
    final ids = bounds.keys.toList()..sort((a, b) => _compare(a, b, bounds));
    for (final id in ids) {
      if (_times.length == limit) {
        final last = _last;
        if (_priority(id) > _priority(last)) break;
        final t = bounds[id]!.compareTo(_times[last]!);
        if (t < 0 || (t == 0 && _order[id]! > _order[last]!)) break;
      }
      yield MapEntry(id, packets[id]!);
    }
  }

  String get _last =>
      _times.keys.reduce((a, b) => _compare(a, b, _times) > 0 ? a : b);

  void add(String id, List<PublicEvidence> relevant) {
    if (relevant.isEmpty) return;
    _order.putIfAbsent(id, () => _order.length);
    _times[id] = _latest(relevant);
    if (_times.length > limit) _times.remove(_last);
  }

  Iterable<String> get selected => _order.keys.where(_times.containsKey);
}
