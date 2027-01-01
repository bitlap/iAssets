import 'dart:convert';

import 'package:flutter/services.dart';

import 'feed_catalog.dart';
import 'company_search.dart';
import 'sec_filings.dart';
import 'sec_facts.dart';
import 'market_data.dart';
import '../core/research_agent.dart';
import '../core/research_plan.dart';
import '../core/research_presets.dart';

enum MatchKind {
  issuer,
  filing,
  facts,
  ownership,
  topic,
  industry,
  market,
  search,
}

typedef SourceMatch = ({
  FeedSpec feed,
  MatchKind kind,
  bool inLibrary,
  List<String> codes,
});

extension SourceMatchType on SourceMatch {
  // MatchKind describes why the feed was suggested. The same publisher
  // can appear in company, industry and market recommendations.
  String get publisherLabel {
    if (kind == MatchKind.search) return 'sourceNewsSearch';
    if (kind == MatchKind.issuer) return 'issuerNews';
    final uri = Uri.parse(feed.address);
    if (uri.host == 'www.sec.gov' ||
        uri.host == 'sec.gov' ||
        uri.host == 'data.sec.gov') {
      return 'sourceRegulator';
    }
    if (uri.host == 'www.gov.uk') {
      return uri.path == '/cma-cases.atom'
          ? 'sourceRegulator'
          : 'sourceGovernment';
    }
    return switch (kind) {
      MatchKind.industry => 'sourceIndustryMedia',
      MatchKind.market => 'sourceMarketNews',
      _ => feed.branch.label,
    };
  }
}

/// Offline mapping. Neither portfolio names nor user-entered aliases are used
/// as query terms. A search URL is contacted only if the user subscribes.
class CompanySources {
  CompanySources._(this._feeds);
  final Map<String, FeedSpec> _feeds;
  String companyName(String listing) => _byListing[listing]!["query"] as String;
  final _byListing = <String, Json>{};
  final _resolved = <Json, List<({FeedSpec feed, MatchKind kind})>>{};
  static CompanySources? _cached;
  final _types = <String, String>{};

  // Government keyword feeds can match incidental mentions anywhere on a page.
  static bool broadSearch(String address) {
    final uri = Uri.tryParse(address);
    if (uri == null) return false;
    return uri.host == 'api.gdeltproject.org' ||
        (uri.host == 'www.gov.uk' &&
            uri.path == '/search/news-and-communications.atom' &&
            uri.queryParameters.containsKey('keywords'));
  }

  // Match the exact catalog feed. A company mentioned in the title does
  // not imply that the publisher is that company.
  static String? publisher(Uri url) {
    final host = url.host;
    if (host == 'api.gdeltproject.org') return 'sourceNewsSearch';
    if ({
          'sec.gov',
          'www.sec.gov',
          'data.sec.gov',
          'www.fca.org.uk',
          'www.esma.europa.eu',
        }.contains(host) ||
        host == 'www.gov.uk' && url.path == '/cma-cases.atom') {
      return 'sourceRegulator';
    }
    if (host.endsWith('.gov') ||
        {
          'www.gov.uk',
          'www.ecb.europa.eu',
          'www.bankofengland.co.uk',
          'www.rba.gov.au',
          'www.bis.org',
        }.contains(host)) {
      return 'sourceGovernment';
    }
    return _cached?._types[ResearchPlan.canonicalFeedUrl(url.toString())];
  }

  static Future<CompanySources> load() async => _cached ??= await _read();

  static Future<CompanySources> _read() async {
    final directory = await CatalogFeed.load();
    final feeds = {
      for (final item in directory) item.source.purpose: item.source,
    };
    final rows = jsonDecode(
      await rootBundle.loadString('assets/explore/companies.json'),
    ) as Json;
    final result = CompanySources._(feeds);
    for (final entry in rows.entries) {
      final data = entry.value as Json;
      for (final type in {
        'market': 'sourceMarketNews',
        'industry': 'sourceIndustryMedia',
        'issuer': 'issuerNews',
      }.entries) {
        final names = data[type.key];
        if (names == null) continue;
        for (final name in names is List ? names : [names]) {
          final feed = feeds[name];
          if (feed != null && result._types[feed.address] != 'issuerNews') {
            result._types[feed.address] = type.value;
          }
        }
      }
      final region = entry.key.split(':').first;
      if (region == 'US') data['ticker'] = entry.key.substring(3);
      for (final key in [
        entry.key,
        for (final alias in data['aliases'] ?? []) '$region:$alias',
      ]) {
        if (result._byListing.containsKey(key)) {
          throw FormatException('Duplicate listing $key');
        }
        result._byListing[key] = data;
      }
    }
    return result;
  }

  // Materialize URLs only for stocks opened in this session. Share the
  // resolved choices across aliases of the same company.
  List<({FeedSpec feed, MatchKind kind})> _resolve(Json data) {
    final choices = <({FeedSpec feed, MatchKind kind})>[];
    for (final kind in MatchKind.values) {
      if (kind == MatchKind.facts && data['noUsdFacts'] == true) continue;
      if (kind == MatchKind.facts || kind == MatchKind.ownership) {
        if (data['cik'] case final String cik) {
          choices.add((
            kind: kind,
            feed: (
              branch: ResearchBranch.company,
              address: kind == MatchKind.ownership
                  ? MarketData.company(cik)
                  : SecFacts.url(cik),
              purpose: kind == MatchKind.ownership
                  ? 'SEC 4 / 13D / 13G / 13F · ${data["ticker"]}'
                  : 'SEC Company Facts · ${data["ticker"]}',
            ),
          ));
        }
        continue;
      }
      if (kind == MatchKind.filing) {
        if (data['cik'] case final String cik) {
          choices.add((
            kind: kind,
            feed: (
              branch: ResearchBranch.company,
              address: SecFilings.url(cik).toString(),
              purpose: 'SEC EDGAR · ${data["ticker"]}',
            ),
          ));
        }
        continue;
      }
      if (kind == MatchKind.search) {
        final query = data['query'] as String;
        final uri = CompanySearch.url(query);
        choices.add((
          kind: kind,
          feed: (
            branch: ResearchBranch.company,
            address: uri.toString(),
            purpose: 'GDELT · $query',
          ),
        ));
        continue;
      }
      final refs = data[kind.name];
      if (refs == null) continue;
      for (final name in refs is List ? refs : [refs]) {
        final feed = _feeds[name];
        if (feed != null) choices.add((feed: feed, kind: kind));
      }
    }
    return choices;
  }

  /// Match share classes for display only. Keep the actual listing for reports.
  static String? issuerListing(ResearchStock stock) {
    final key = listing(stock);
    if (key == null || !key.startsWith('US:')) return key;
    final ticker = _cached?._byListing[key]?['ticker'];
    return ticker is String ? 'US:$ticker' : key;
  }

  static String? listing(ResearchStock stock) {
    final prefix = stock.id.split('.').first.toUpperCase();
    var code = stock.code.trim().toUpperCase().replaceAll('_', '.');
    if (code.isEmpty) return null;
    final market = switch (prefix) {
      '105' || '106' || '107' || 'NASDAQ' || 'NYSE' || 'AMEX' => 'US',
      '116' || 'HK' => 'HK',
      '1' when code.startsWith('6') => 'CN',
      '0' when code.startsWith('0') || code.startsWith('3') => 'CN',
      '176' || 'JPX' => 'JP',
      '177' || 'KRX' => 'KR',
      '155' || 'LSE' => 'UK',
      _ => null,
    };
    if (market == null) return null;
    if (market == 'HK') code = code.padLeft(5, '0');
    if (market == 'UK' || market == 'US') {
      code = code.replaceAll('-', '.').replaceFirst(RegExp(r'\.$'), '');
    }
    return '$market:$code';
  }

  List<SourceMatch> suggest(
    Iterable<ResearchStock> stocks,
    FeedLibrary library, {
    Set<String> exclude = const {},
  }) {
    final existing = {
      for (final f in library.values)
        ResearchPlan.canonicalFeedUrl(f.address): f,
    };
    final excluded = exclude.map(ResearchPlan.canonicalFeedUrl).toSet();
    final merged = <String, SourceMatch>{};
    for (final stock in stocks) {
      final row = _byListing[listing(stock)];
      if (row == null) continue;
      final picks = _resolved.putIfAbsent(row, () => _resolve(row));
      for (final pick in picks) {
        final url = ResearchPlan.canonicalFeedUrl(pick.feed.address);
        if (excluded.contains(url)) continue;
        final item = merged.putIfAbsent(
          url,
          () => (
            feed: existing[url] ?? pick.feed,
            kind: pick.kind,
            inLibrary: existing.containsKey(url),
            codes: <String>[],
          ),
        );
        if (!item.codes.contains(stock.code)) item.codes.add(stock.code);
      }
    }
    // Show one best match per stock before a second source for any one
    // stock. Keep shared sources once, with all matching tickers.
    final supplemental = merged.keys.where(broadSearch).toSet();
    final ordered = [
      for (final kind in MatchKind.values)
        ...merged.values.where(
          (item) =>
              item.kind == kind && !supplemental.contains(item.feed.address),
        ),
    ];
    final covered = <String>{};
    final first = <SourceMatch>[], rest = <SourceMatch>[];
    for (final match in ordered) {
      if (covered.containsAll(match.codes)) {
        rest.add(match);
      } else {
        first.add(match);
        covered.addAll(match.codes);
      }
    }
    return [...first, ...rest, for (final url in supplemental) merged[url]!];
  }

  /// Store the selected additions in the same transaction as the agent.
  /// Preserve the library's stable IDs, including IDs of user-renamed feeds.
  static FeedLibrary extend(FeedLibrary library, Iterable<FeedSpec> selected) {
    final next = {...library};
    final known = library.values.toSet();
    for (final feed in selected) {
      if (!known.add(feed)) continue;
      var id = sourceKey(feed);
      while (next.containsKey(id)) {
        id = '+$id';
      }
      next[id] = feed;
    }
    return next;
  }
}
