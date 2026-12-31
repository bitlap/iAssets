import 'dart:convert';

import 'package:flutter/services.dart';

import '../core/research_agent.dart';
import '../core/research_plan.dart';

/// The bundled directory is independent of the user's library and subscriptions.
class CatalogFeed {
  CatalogFeed._(
    this.source,
    this.markets,
    this.auditGroup,
    this.starter,
    this._keywords,
  );
  final String _keywords;
  final bool starter;
  final FeedSpec source;
  // Original grouping in the source review ledger, independent of UI categories.
  final String auditGroup;
  final List<String> markets;
  late final String search = [
    source.purpose,
    _keywords,
    Uri.parse(source.address).host,
    ...markets,
  ].join(' ').toLowerCase();

  static List<CatalogFeed>? _catalog;
  static Future<List<CatalogFeed>> load() async => _catalog ??= await _read();

  static Set<String>? _addresses;
  static Future<bool> contains(String address) async {
    final addresses = _addresses ??= (await load())
        .map((entry) => ResearchPlan.canonicalFeedUrl(entry.source.address))
        .toSet();
    return addresses.contains(ResearchPlan.canonicalFeedUrl(address));
  }

  static Future<List<CatalogFeed>> _read() async {
    final rows = jsonDecode(
      await rootBundle.loadString('assets/explore/feeds.json'),
    ) as List;
    return List.unmodifiable(
      rows.map(
        (r) => CatalogFeed._(
          (
            branch: ResearchBranch.values.byName(r['category']),
            address: r['url'],
            purpose: r['name'],
          ),
          List<String>.unmodifiable(r['markets']),
          r['group'],
          r['starter'] == true,
          r['keywords'] as String? ?? '',
        ),
      ),
    );
  }

  bool matches(String market, List<String> terms) =>
      (market.isEmpty || markets.contains(market)) &&
      terms.every(search.contains);
}
