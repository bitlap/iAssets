import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:html/parser.dart' as html;

import 'company_search.dart';
import 'feed_catalog.dart';
import 'feed_pacer.dart';
import 'feed_throttle.dart';
import 'feed_rights.dart';
import 'official_data.dart';
import 'protocols/feed_protocols.dart';
import 'sec_filings.dart';
import 'sec_facts.dart';
import 'market_data.dart';
import '../core/research_agent.dart';
import '../core/research_failure.dart';
import '../core/research_plan.dart';
import '../core/research_runtime.dart';

String researchId(String input) =>
    sha256.convert(utf8.encode(input)).toString();

const researchUserAgent = 'iAssets/1.0 (https://bitlap.org/iAssets/)';
final feedCooldown = ResearchCooldown<String>();

// RSS and Atom may declare a legacy encoding even without an HTTP charset.
// Only inspect the XML declaration, never a substring in article content.
final _latin1Xml = RegExp(
  r"""^\s*<\?xml\s+[^?>]*\bencoding\s*=\s*["']iso-8859-1["']""",
  caseSensitive: false,
);

/// No cookies, credential forwarding, or redirect to another origin.
Future<String> researchRequest(
  http.BaseRequest request, {
  http.Client? client,
  int limit = 1500000,
  bool Function(Map<String, String>)? validateHeaders,
  Duration timeout = const Duration(seconds: 8),
  Future<String> Function(Future<String>)? responseDeadline,
}) async {
  final transport = client ?? http.Client();
  request.followRedirects = false;
  if (request.method == 'GET' &&
      const {
        'www.sec.gov',
        'data.sec.gov',
        'www.bls.gov',
      }.contains(request.url.host)) {
    // Identify official requests with the public support contact.
    request.headers['User-Agent'] = 'iAssets dreamylost@outlook.com';
  } else if (request.method == 'GET' &&
      const {
        'www.eia.gov',
        'www.rba.gov.au',
        'www.dol.gov',
        'news.lgensol.com',
        'americanpacificmining.com',
      }.contains(request.url.host)) {
    // Only change the client identifier on verified hosts. Other publishers
    // can reject custom reader identifiers even on public feeds.
    request.headers.putIfAbsent('User-Agent', () => researchUserAgent);
  }
  Future<String> send() async {
    final response = await transport.send(request);
    if (response.statusCode != 200) {
      await response.stream.listen(null).cancel();
      throw ResearchFailure.httpStatus(
        response.statusCode,
        retryAfter: response.headers['retry-after'],
      );
    }
    if (validateHeaders != null && !validateHeaders(response.headers)) {
      await response.stream.listen(null).cancel();
      throw const FormatException('Unsupported article');
    }
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      if (buffer.length + chunk.length > limit) {
        throw const FormatException('Size');
      }
      buffer.add(chunk);
    }
    final bytes = buffer.takeBytes();
    if (request.method == 'GET' &&
        _latin1Xml.hasMatch(
          latin1.decode(
            Uint8List.sublistView(bytes, 0, bytes.length.clamp(0, 256)),
          ),
        )) {
      return latin1.decode(bytes);
    }
    return utf8.decode(bytes);
  }

  try {
    if (request.method == 'GET') {
      return await feedCooldown.run(
        request.url.origin,
        () => send().timeout(timeout),
      );
    }
    final response = send();
    return await (responseDeadline?.call(response) ??
        response.timeout(timeout));
  } finally {
    if (client == null) transport.close();
  }
}

class FeedSource implements ResearchSource {
  FeedSource(
    this.address,
    this.branch, {
    this.client,
    this.clock = DateTime.now,
    this.throttle,
    this.protocols = FeedProtocols.standard,
  });
  final FeedThrottle? throttle;
  final DateTime Function() clock;
  final FeedProtocols protocols;
  final String address;
  int get minimumCacheHours => address.startsWith(SecFacts.prefix)
      ? 24
      : OfficialData.treasury(address)
      ? 6
      : MarketData.cacheHours(address);
  late final bool isSearch = Uri.parse(address).host == CompanySearch.host;
  String? feedTitle;
  // Retain publisher identities so a shared batch can reconstruct the exact
  // event IDs used by each existing subscription.
  final guids = <String, String>{};
  late final String cacheKey = researchId(
    ResearchPlan.canonicalFeedUrl(address),
  );
  String eventId(String guid) => researchId('$id|$guid');
  final excerpts = <String, String>{};
  final ResearchBranch branch;
  final http.Client? client;
  @override
  late final String id = researchId('${branch.name}|$address');

  @override
  Future<SourcePage> fetch(
    SourceQuery query, {
    bool Function()? stillLinked,
    DateTime? deadline,
  }) async {
    if (!ResearchPlan.accepts(address)) {
      throw ArgumentError('Feed');
    }
    final uri = Uri.parse(ResearchPlan.canonicalFeedUrl(address));
    if (throttle == null) feedCooldown.check(uri.origin);
    final now = clock();
    final year = OfficialData.year(now);
    // Cache hits must not occupy the host's network pacing slot.
    if (throttle != null &&
        OfficialData.matches(address) &&
        !OfficialData.treasury(address)) {
      final timestamp = now.millisecondsSinceEpoch;
      final body = await OfficialData.cachedBatch(throttle!.db, timestamp);
      if (body != null) {
        if (stillLinked?.call() == false) throw StateError('Unlinked source');
        return (events: parse(body), nextCursor: null);
      }
    }
    final real = address == OfficialData.realYields;
    final issuer = SecFacts.cik(address);
    var requestedYear = year;
    final rollover =
        OfficialData.treasury(address) &&
        now.toUtc().isBefore(DateTime.utc(year, 1, 9, 5));
    Future<SourcePage> send() async {
      final largeFiling = issuer != null || MarketData.ownership(address);
      final timeout = Duration(
        seconds: isSearch || largeFiling || SecFilings.matches(uri) ? 20 : 8,
      );
      final remaining = deadline?.difference(DateTime.now());
      if (remaining != null && remaining <= Duration.zero) {
        throw const HttpException('Refresh expired');
      }
      Future<String> read(http.Request request) => researchRequest(
        request,
        client: client,
        limit: address == MarketData.auctions
            ? 4 * 1024 * 1024
            : largeFiling
            ? 16 * 1024 * 1024
            : 1500000,
        timeout: remaining != null && remaining < timeout ? remaining : timeout,
      );
      if (OfficialData.treasury(address)) {
        final url = OfficialData.annual(requestedYear, real: real);
        final xml = await read(http.Request('GET', Uri.parse(url)));
        final rows = await OfficialData.curve(xml, requestedYear, real: real);
        if (rows.isEmpty && (!rollover || requestedYear != year)) {
          throw const FormatException('Empty Treasury data');
        }
        return (events: _observations(rows), nextCursor: null);
      }
      final body = OfficialData.matches(address)
          ? await OfficialData.batch(throttle?.db, read, clock: clock)
          : await read(http.Request('GET', uri));
      if (MarketData.matches(address)) {
        return (
          events: _observations(await MarketData.read(address, body)),
          nextCursor: null,
        );
      }
      if (issuer != null) {
        final rows = await SecFacts.parse(body, issuer);
        return (events: _observations(rows), nextCursor: null);
      }
      if (isSearch &&
          body.trimLeft().toLowerCase().startsWith('please limit requests')) {
        throw ResearchFailure.httpStatus(429);
      }
      return (
        events: parse(body, catalog: await CatalogFeed.contains(address)),
        nextCursor: null,
      );
    }

    Future<SourcePage> paced() => FeedPacer.shared.run(
      uri.host,
      () =>
          throttle?.run(
            uri.host,
            send,
            deadline: deadline,
            stillLinked: stillLinked,
          ) ??
          send(),
      deadline: deadline,
      stillLinked: stillLinked,
    );
    // The annual endpoint can be empty or 404 before the first trading day.
    try {
      final page = await paced();
      if (!rollover || page.events.isNotEmpty) return page;
    } on ResearchFailure catch (error) {
      if (!rollover || error.status != 404) rethrow;
    }
    requestedYear--;
    return paced();
  }

  List<PublicEvidence> _observations(List<Observation> rows) {
    guids.clear();
    excerpts.clear();
    final events = <PublicEvidence>[];
    for (final row in rows) {
      final guid = row.link.toString();
      final key = eventId(guid);
      guids[key] = guid;
      events.add((
        id: key,
        version: row.date.millisecondsSinceEpoch,
        branch: branch,
        publishedAt: row.date,
        source: row.link,
        fact: row.headline,
      ));
    }
    return events;
  }

  static DateTime? _date(String text) {
    final iso = DateTime.tryParse(text);
    if (iso != null) return iso.toUtc();
    try {
      return HttpDate.parse(text);
    } on HttpException {
      final parts = RegExp(
        r'^(?:\w+, )?(\d{1,2}) (\w+) (\d{2}|\d{4}) (\d\d:\d\d(?::\d\d)?) (GMT|UTC|EST|EDT|[+-]\d{4})$',
      ).firstMatch(text);
      if (parts == null) return null;
      final month =
          'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec'
              .split(' ')
              .indexOf(parts[2]!) +
          1;
      if (month == 0) return null;
      // Some investor relations feeds still use RFC 822 two-digit years.
      final rawYear = parts[3]!;
      final year = rawYear.length == 2
          ? (int.parse(rawYear) < 50 ? '20$rawYear' : '19$rawYear')
          : rawYear;
      final offset = switch (parts[5]!) {
        'GMT' || 'UTC' => 'Z',
        'EST' => '-0500',
        'EDT' => '-0400',
        final value => value,
      };
      return DateTime.tryParse(
        '$year-${month.toString().padLeft(2, '0')}-${parts[1]!.padLeft(2, '0')}T${parts[4]}$offset',
      )?.toUtc();
    }
  }

  List<PublicEvidence> parse(String body, {bool catalog = false}) {
    feedTitle = null;
    excerpts.clear();
    guids.clear();
    if (MarketData.matches(address)) {
      return _observations(MarketData.parse(address, body));
    }
    if (OfficialData.matches(address)) {
      return _observations(
        OfficialData.treasury(address)
            ? OfficialData.daily(body, real: address == OfficialData.realYields)
            : OfficialData.monthly(address, body),
      );
    }
    final document = protocols.decode(body);
    final name = document.title.replaceAll(RegExp(r'\s+'), ' ').trim();
    feedTitle = name.isNotEmpty && name.length <= 48 ? name : null;
    final origin = Uri.parse(ResearchPlan.canonicalFeedUrl(address));
    final publisher = FeedRights.forFeed(origin);
    final filing = SecFilings.matches(origin);
    if (filing && !name.contains('(${origin.queryParameters['CIK']})')) {
      throw const FormatException('Unexpected SEC issuer');
    }
    if (publisher != null && document.notice) {
      throw const FormatException('Check publisher notice');
    }
    final result = <PublicEvidence>[];
    var hasEntries = false;
    for (final e in document.entries.take(FeedDocument.maxEntries)) {
      hasEntries = true;
      final path = e.link.trim();
      var title = e.title
          .replaceAll(RegExp(r'<[^>]*>'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (path.isEmpty || title.isEmpty || title.length > 600) continue;
      final parsed = Uri.tryParse(path);
      if (parsed == null) continue;
      final uri = FeedRights.articleLink(origin, origin.resolveUri(parsed));
      // Each Fed notice has a distinct numeric anchor on its series page.
      final target = FeedRights.seriesAnchor(origin, uri)
          ? uri.removeFragment()
          : uri;
      if (!ResearchPlan.accepts(target.toString())) continue;
      if (filing && !SecFilings.validLink(uri)) continue;
      if (isSearch && (!CompanySearch.permits(uri.host) || e.notice)) {
        continue;
      }
      if (publisher != null &&
          (!publisher.includes(uri) ||
              e.notice ||
              !publisher.permitsHeadline(title))) {
        continue;
      }
      final updated = _date(e.updated);
      final published = e.dates.map(_date).nonNulls.firstOrNull ?? updated;
      if (published == null ||
          published.isAfter(
            DateTime.now().toUtc().add(const Duration(minutes: 5)),
          )) {
        continue;
      }
      final retail = address == MarketData.census && e.guid == 'retail_sales';
      final sales = retail
          ? MarketData.retail(e.readExcerpt?.call() ?? '')
          : null;
      if (sales != null) title = sales.title;
      final guid = retail
          ? 'retail_sales-${sales?.period ?? published.toIso8601String()}'
          : e.guid.isEmpty
          ? uri.toString()
          : e.guid;
      final key = eventId(guid);
      guids[key] = guid;
      // DOL repeats the same weekly headline. The figures are in the RSS description.
      final claims =
          address == FeedRights.dolReleases &&
          uri.path.startsWith('/newsroom/releases/eta/') &&
          title == 'Unemployment Insurance Weekly Claims Report';
      final custom = !catalog && !isSearch && !filing && publisher == null;
      final raw = claims || custom ? e.readExcerpt?.call() ?? '' : '';
      if (raw.isNotEmpty) {
        final fragment = html.parseFragment(
          raw.length > 24000 ? raw.substring(0, 24000) : raw,
        );
        for (final node in fragment.querySelectorAll('script,style,noscript')) {
          node.remove();
        }
        final plain = (fragment.text ?? '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        excerpts[key] = plain.length > 4000 ? plain.substring(0, 4000) : plain;
      }
      result.add((
        id: key,
        version: (updated ?? published).millisecondsSinceEpoch,
        branch: branch,
        publishedAt: published.toLocal(),
        source: uri,
        fact: filing && name.isNotEmpty && name.length + title.length < 596
            ? '$name · $title'
            : title,
      ));
    }
    if (result.isEmpty && hasEntries) {
      throw const FormatException('Invalid entries');
    }
    return result;
  }
}
