import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'company_search.dart';
import 'feed_catalog.dart';
import 'feed_source.dart';
import 'protocols/feed_protocols.dart';
import '../core/research_agent.dart';
import '../core/research_failure.dart';
import '../core/research_plan.dart';

/// Interactive only. No portfolio data, user aliases or model calls.
class FeedDiscovery {
  FeedDiscovery({http.Client? client, this.protocols = FeedProtocols.standard})
    : _client = client ?? publicClient();
  final http.Client _client;
  final FeedProtocols protocols;
  bool _closed = false;
  void close() {
    _closed = true;
    _client.close();
  }

  // Pin the public address for this connection, retaining TLS hostname checks.
  static http.Client publicClient() {
    final io = HttpClient()..findProxy = (_) => 'DIRECT';
    io.connectionFactory = (uri, _, _) async {
      if (uri.host == 'query.wikidata.org') {
        return SecureSocket.startConnect(uri.host, uri.port);
      }
      final addresses = await InternetAddress.lookup(uri.host);
      // A VPN can resolve public names to synthetic 198.18/15 addresses.
      // Accept these only with the same hostname-verified TLS handshake.
      final ip = addresses.where(isPublic).firstOrNull;
      if (ip == null) throw const SocketException('Local address');
      final task = await Socket.startConnect(ip, uri.port);
      return ConnectionTask.fromSocket(
        task.socket.then((s) => SecureSocket.secure(s, host: uri.host)),
        task.cancel,
      );
    };
    return IOClient(io);
  }

  static bool isPublic(InternetAddress ip) {
    final b = ip.rawAddress;
    if (b.length == 16) {
      return b.first & 0xe0 == 0x20 &&
          !(b[0] == 0x20 && b[1] == 1 && b[2] == 13 && b[3] == 184);
    }
    return !{0, 10, 127}.contains(b[0]) &&
        b[0] < 224 &&
        !(b[0] == 169 && b[1] == 254) &&
        !(b[0] == 192 && b[1] == 168) &&
        !(b[0] == 172 && b[1] >= 16 && b[1] <= 31) &&
        !(b[0] == 100 && b[1] >= 64 && b[1] <= 127);
  }

  static bool allowed(Uri site) =>
      ResearchPlan.accepts(site.toString()) &&
      site.port == 443 &&
      RegExp(r'^[a-z0-9.-]+\.[a-z]{2,}$').hasMatch(site.host) &&
      !site.host.endsWith('.local') &&
      CompanySearch.permits(site.host);

  Future<String> _read(Uri url) {
    if (_closed) throw StateError('Closed');
    final request = http.Request('GET', url);
    if (url.host != 'blog.se.com') {
      request.headers['User-Agent'] = researchUserAgent;
    }
    return researchRequest(request, client: _client, limit: 1500000);
  }

  // P414 is the exchange, P249 its ticker qualifier, P856 the official site.
  // Never guess a domain from the company's display name.
  static String? exchange(ResearchStock stock) =>
      switch (stock.id.split('.').first.toUpperCase()) {
        '105' || 'NASDAQ' => 'Q82059',
        '106' || 'NYSE' => 'Q13677',
        '116' || 'HK' => 'Q496672',
        '1' when stock.code.startsWith('6') => 'Q739514',
        '0' when stock.code.startsWith('0') || stock.code.startsWith('3') =>
          'Q517750',
        '176' || 'JPX' => 'Q217475',
        '177' || 'KRX' => 'Q495372',
        '155' || 'LSE' => 'Q171240',
        _ => null,
      };

  Future<Uri?> website(ResearchStock stock) async {
    final venue = exchange(stock);
    final code = stock.code.trim().toUpperCase().replaceAll('_', '.');
    if (venue == null || !RegExp(r'^[A-Z0-9.-]{1,16}$').hasMatch(code)) {
      return null;
    }
    final variants = {
      code,
      if (venue == 'Q496672') int.tryParse(code)?.toString(),
    }.whereType<String>();
    final query =
        '''SELECT DISTINCT ?site WHERE {
      VALUES ?code { ${variants.map(jsonEncode).join(' ')} }
      ?s pq:P249 ?code; ps:P414 wd:$venue.
      ?item p:P414 ?s; wdt:P856 ?site.
      FILTER NOT EXISTS { ?s pq:P582 ?end }
    } LIMIT 8''';
    final raw = await _read(
      Uri.https('query.wikidata.org', '/sparql', {
        'query': query,
        'format': 'json',
      }),
    );
    final rows = jsonDecode(raw)['results']['bindings'] as List;
    for (final row in rows) {
      final site = Uri.tryParse(row['site']['value'] as String);
      if (site == null || !['http', 'https'].contains(site.scheme)) continue;
      final candidate = site.replace(scheme: 'https').removeFragment();
      if (ResearchPlan.accepts(candidate.toString())) return candidate;
    }
    return null;
  }

  /// Probe only the exact origin reviewed by the user, without redirects.
  Future<List<FeedSpec>> discover(Uri page, Set<String> existing) async {
    if (!allowed(page)) throw const FormatException('Website');
    page = Uri.parse(ResearchPlan.canonicalFeedUrl(page.toString()));
    final known = existing.map(ResearchPlan.canonicalFeedUrl).toSet();
    final body = await _read(page);
    final urls = <Uri>{};
    void add(String? path) {
      if (path == null || path.trim().isEmpty) return;
      final link = Uri.tryParse(path.trim());
      if (link == null) return;
      final url = page.resolveUri(link).removeFragment();
      if (url.host != page.host || !allowed(url)) return;
      final address = ResearchPlan.canonicalFeedUrl(url.toString());
      if (!known.contains(address)) urls.add(Uri.parse(address));
    }

    if (protocols.recognizes(body)) {
      add(page.toString());
    } else {
      final doc = html.parse(body);
      for (final node in doc.querySelectorAll('link[href],a[href]')) {
        final path = node.attributes['href']!;
        if (protocols.matchesLink(path, node.attributes['type'])) {
          add(path);
        }
        if (urls.length >= 6) break;
      }
      for (final path in protocols.paths) {
        add(path);
      }
    }
    final catalog = await CatalogFeed.load();
    final result = <FeedSpec>[];
    ResearchFailure? failure;
    final pending = urls.take(6).iterator;
    Future<void> worker() async {
      while (!_closed && failure?.retryAt == null && pending.moveNext()) {
        final url = pending.current;
        final address = url.toString();
        try {
          final data = url == page ? body : await _read(url);
          final parser = FeedSource(
            address,
            ResearchBranch.company,
            protocols: protocols,
          );
          final events = parser.parse(data, catalog: true);
          if (events.isEmpty) continue;
          final preset = catalog
              .where((item) => item.source.address == address)
              .firstOrNull;
          result.add(
            preset?.source ??
                (
                  branch: ResearchBranch.company,
                  address: address,
                  purpose: parser.feedTitle ?? url.host,
                ),
          );
        } on ResearchFailure catch (error) {
          if (error.status == 429 ||
              error.retryAt != null ||
              (error.status ?? 0) >= 500) {
            failure = error;
          }
        } on SocketException catch (error) {
          failure = ResearchFailure.from(error);
        } on TimeoutException catch (error) {
          failure = ResearchFailure.from(error);
        } on Exception {
          // A missing endpoint or malformed feed must not hide valid siblings.
        }
      }
    }

    await Future.wait([worker(), worker()]);
    if (result.isEmpty && failure != null) throw failure!;
    result.sort((a, b) => a.address.compareTo(b.address));
    return result;
  }
}
