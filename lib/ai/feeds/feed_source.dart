import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:html/parser.dart' as html;

import 'company_search.dart';
import 'feed_catalog.dart';
import 'feed_pacer.dart';
import 'feed_throttle.dart';
import 'feed_rights.dart';
import 'protocols/feed_protocols.dart';
import 'sec_filings.dart';
import '../core/research_agent.dart';
import '../core/research_failure.dart';
import '../core/research_plan.dart';
import '../core/research_runtime.dart';

String researchId(String input) =>
    sha256.convert(utf8.encode(input)).toString();

final feedCooldown = ResearchCooldown<String>();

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
  if (request.method == 'GET' && request.url.host == 'www.sec.gov') {
    // Identify both feed and filing page requests using the public support contact.
    request.headers['User-Agent'] = 'iAssets dreamylost@outlook.com';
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
    final bytes = <int>[];
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > limit) {
        throw const FormatException('Size');
      }
      bytes.addAll(chunk);
    }
    if (SecFilings.matches(request.url) &&
        latin1
            .decode(bytes.take(100).toList())
            .toLowerCase()
            .contains('iso-8859-1')) {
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
    this.throttle,
    this.protocols = FeedProtocols.standard,
  });
  final FeedThrottle? throttle;
  final FeedProtocols protocols;
  final String address;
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
    final uri = Uri.parse(address);
    if (throttle == null) feedCooldown.check(uri.origin);
    Future<SourcePage> send() async {
      final timeout = Duration(seconds: isSearch ? 20 : 8);
      final remaining = deadline?.difference(DateTime.now());
      if (remaining != null && remaining <= Duration.zero) {
        throw const HttpException('Refresh expired');
      }
      final request = http.Request('GET', uri);
      final body = await researchRequest(
        request,
        client: client,
        timeout: remaining != null && remaining < timeout ? remaining : timeout,
      );
      if (isSearch &&
          body.trimLeft().toLowerCase().startsWith('please limit requests')) {
        throw ResearchFailure.httpStatus(429);
      }
      return (
        events: parse(body, catalog: await CatalogFeed.contains(address)),
        nextCursor: null,
      );
    }

    return FeedPacer.shared.run(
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
    final document = protocols.decode(body);
    final name = document.title.replaceAll(RegExp(r'\s+'), ' ').trim();
    feedTitle = name.isNotEmpty && name.length <= 48 ? name : null;
    final origin = Uri.parse(address);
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
      final title = e.title
          .replaceAll(RegExp(r'<[^>]*>'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (path.isEmpty || title.isEmpty || title.length > 600) continue;
      final parsed = Uri.tryParse(path);
      if (parsed == null) continue;
      final uri = origin.resolveUri(parsed);
      if (!ResearchPlan.accepts(uri.toString())) continue;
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
      final guid = e.guid.isEmpty ? uri.toString() : e.guid;
      final key = eventId(guid);
      guids[key] = guid;
      // Keep bundled feeds headline-only even without a publisher-specific policy.
      final raw = catalog || isSearch || filing || publisher != null
          ? ''
          : e.readExcerpt?.call() ?? '';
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
