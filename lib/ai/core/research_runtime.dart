import 'dart:collection';

import 'stock_impact.dart';
import 'research_agent.dart';

export 'stock_impact.dart';

/// Public identifiers only. The topic is a catalog ID, never the user-entered
/// agent name. Source cursors are independent for every adapter and query.
typedef SourceQuery = ({String topicId, String? cursor});
typedef PublicEvidence = ({
  String id,
  int version,
  ResearchBranch branch,
  DateTime publishedAt,
  Uri source,
  String fact,
});

/// Keep original citation indices and preserve input order for equal timestamps.
List<(int, PublicEvidence)> newestEvidence(List<PublicEvidence> items) =>
    items.indexed.toList()..sort((a, b) {
      final time = b.$2.publishedAt.compareTo(a.$2.publishedAt);
      return time != 0 ? time : a.$1.compareTo(b.$1);
    });

typedef SourcePage = ({List<PublicEvidence> events, String? nextCursor});

abstract interface class ResearchSource {
  String get id;
  Future<SourcePage> fetch(SourceQuery query);
}

typedef ResearchClaim = ({String text, Set<String> evidenceIds});

/// An immutable report packet. Providers returning plain claims still work.
class ReportFindings extends UnmodifiableListView<ResearchClaim> {
  ReportFindings(Iterable<ResearchClaim> claims, this.impacts)
    : super(List.unmodifiable(claims));
  final List<StockImpact> impacts;
}

extension ReportAnnotations on List<ResearchClaim> {
  List<StockImpact> get stockImpacts => switch (this) {
    ReportFindings(:final impacts) => impacts,
    _ => const [],
  };
}

/// Implementations receive public facts only. A profile is not a permit.
/// Bind a provider only to a specific request.
abstract interface class ResearchProvider {
  ModelService get service;
  Future<bool> available(ModelProfile profile);
  Future<List<ResearchClaim>> summarize(
    ModelProfile profile,
    List<PublicEvidence> evidence,
  );
}

class ResearchRuntime {
  const ResearchRuntime();
  List<ResearchNote> notes(ResearchAgent agent) =>
      agent.notes.toList()..sort((a, b) => b.created.compareTo(a.created));

  List<ResearchNote> reportNotes(ResearchAgent agent) =>
      agent.profile.service == ModelService.apple || agent.profile.remote
      ? notes(agent)
            .where((note) => note.remember && note.text.trim().isNotEmpty)
            .toList()
      : const [];

  /// Keep the latest version of each event per source.
  List<PublicEvidence> select(Iterable<PublicEvidence> events) {
    final latest = <String, PublicEvidence>{};
    for (final event in events) {
      if (event.id.isEmpty ||
          event.version < 1 ||
          event.source.scheme != 'https' ||
          event.source.host.isEmpty ||
          event.fact.trim().isEmpty) {
        continue;
      }
      final previous = latest[event.id];
      if (previous == null || event.version > previous.version) {
        latest[event.id] = event;
      }
    }
    return latest.values.toList()
      ..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
  }
}

/// Only a public query may leave the device through an approved data source.
/// The evidence packet contains public events only.
class PublicResearch {
  PublicResearch({
    Iterable<ResearchSource> sources = const [],
    Iterable<ResearchProvider> providers = const [],
  }) : _sources = {for (final source in sources) source.id: source},
       _providers = {
         for (final provider in providers) provider.service: provider,
       };

  final Map<String, ResearchSource> _sources;
  final Map<ModelService, ResearchProvider> _providers;

  Future<SourcePage> fetch({
    required String sourceId,
    required String topicId,
    String? cursor,
    List<PublicEvidence> previous = const [],
  }) async {
    final source = _sources[sourceId];
    if (source == null) throw StateError('Unknown source');
    final page = await source.fetch((topicId: topicId, cursor: cursor));
    final events = const ResearchRuntime().select([
      ...previous,
      ...page.events,
    ]);
    return (
      events: List<PublicEvidence>.unmodifiable(events),
      nextCursor: page.nextCursor,
    );
  }

  /// Validate the active configuration and immutable evidence before dispatch. Do not retry with another provider or silently expand scope.
  Future<List<ResearchClaim>> summarize({
    required ModelProfile profile,
    required List<PublicEvidence> events,
    required Future<bool> Function(ModelProfile, List<PublicEvidence>)
    authorize,
  }) async {
    final provider = _providers[profile.service];
    if (provider == null || !profile.valid || events.isEmpty) return const [];
    final packet = List<PublicEvidence>.unmodifiable(events);
    if (!await authorize(profile, packet)) return const [];
    if (!await provider.available(profile)) return const [];
    final claims = await provider.summarize(profile, packet);
    final ids = packet.map((event) => event.id).toSet();
    final valid = claims
        .where(
          (c) =>
              c.text.trim().isNotEmpty &&
              c.evidenceIds.isNotEmpty &&
              ids.containsAll(c.evidenceIds),
        )
        .toList();
    return valid.length == claims.length && claims is ReportFindings
        ? claims
        : List.unmodifiable(valid);
  }
}
