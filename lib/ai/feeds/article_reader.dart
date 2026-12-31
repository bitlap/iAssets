import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;

import '../core/research_runtime.dart';
import '../core/research_limits.dart';
import '../core/research_failure.dart';
import 'feed_discovery.dart';
import 'feed_source.dart';
import 'feed_rights.dart';
import 'market_data.dart';
import 'feed_pacer.dart';
import 'sec_disclosures.dart';

/// Only selected articles and their strictly scoped SEC filing tables.
/// No model-supplied URL or HTTP redirect is requested.
class ArticleReader {
  ArticleReader({this.client});
  final http.Client? client;

  static bool eligible(PublicEvidence item) {
    final uri = item.source;
    return !MarketData.observation(uri) &&
        FeedDiscovery.allowed(uri) &&
        uri.path.length > 1 &&
        !uri.hasQuery &&
        !uri.host.endsWith('.internal') &&
        !RegExp(
          r'\b(?:auth|token|login|unsubscribe|logout|password|private|session)\b',
          caseSensitive: false,
        ).hasMatch(uri.path) &&
        (FeedRights.forFeed(uri)?.permitsHeadline(item.fact) ?? true);
  }

  static final _restricted = RegExp(
    r'\b(?:noai|noindex|nosnippet|noarchive|noimageai|none)\b',
    caseSensitive: false,
  );
  // Keep the isolate closure independent of the HTTP client and widget state.
  static Future<String?> _parse(String body, String headline, int limit) =>
      Isolate.run(() => extract(body, headline, limit: limit));

  static String? extract(String body, String headline, {int? limit}) {
    final doc = html.parse(body);
    for (final meta in doc.querySelectorAll('meta[name]')) {
      if ([
            'robots',
            'googlebot',
            'iassets',
          ].contains(meta.attributes['name']?.toLowerCase()) &&
          _restricted.hasMatch(meta.attributes['content'] ?? '')) {
        return null;
      }
    }
    if (RegExp(
      r'"isAccessibleForFree"\s*:\s*"?false',
      caseSensitive: false,
    ).hasMatch(body)) {
      return null;
    }
    for (final node in doc.querySelectorAll(
      'script,style,noscript,nav,footer,aside,form,button,iframe,[hidden],[aria-hidden="true"]',
    )) {
      node.remove();
    }
    String clean(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
    String norm(String s) =>
        clean(s)
            .toLowerCase()
            .replaceAll(RegExp(r'[\s\p{P}]', unicode: true), '');
    final title = norm(headline);
    if (title.isEmpty ||
        !doc.querySelectorAll('h1,title,meta[property="og:title"]').any((node) {
          final value = norm(node.attributes['content'] ?? node.text);
          return value == title ||
              (title.length >= 8 && value.startsWith(title));
        })) {
      return null;
    }
    final article =
        doc.querySelector('article') ??
        doc.querySelector('main') ??
        doc.querySelector('[role=main]') ??
        doc.body;
    if (article == null) return null;
    final text = article
        .querySelectorAll('p')
        .map((e) => clean(e.text))
        .where((p) => p.length >= 20)
        .join(' ');
    if (text.length < 80 ||
        RegExp(
          r'paywall|subscribe to (?:read|continue)|sign in to (?:read|continue)|do not (?:use|reproduce)|禁止转载|登录后阅读',
          caseSensitive: false,
        ).hasMatch(text)) {
      return null;
    }
    return String.fromCharCodes(
      text.runes.take(limit ?? ResearchLimits.reading.characters),
    );
  }

  Future<Map<int, String>> read(
    Map<int, PublicEvidence> items, {
    required int characters,
    required bool Function() active,
    void Function(int index)? onOriginal,
  }) async {
    final output = <int, String>{};
    final transport = client ?? FeedDiscovery.publicClient();
    final clock = Stopwatch()..start();
    final jobs = items.entries.where((e) => eligible(e.value)).iterator;
    Future<void> worker() async {
      while (active() &&
          clock.elapsed < const Duration(seconds: 10) &&
          jobs.moveNext()) {
        final item = jobs.current;
        final uri = item.value.source;
        try {
          final headline = item.value.fact;
          if (SecDisclosures.supports(uri, headline)) {
            final deadline = DateTime.now().add(
              const Duration(seconds: 10) - clock.elapsed,
            );
            final excerpt = await SecDisclosures.read(
              uri,
              headline,
              characters,
              (link) => FeedPacer.shared.run(link.host, () async {
                final left = deadline.difference(DateTime.now());
                if (!active() || left <= Duration.zero) {
                  throw const HttpException('Expired');
                }
                return researchRequest(
                  http.Request('GET', link),
                  client: transport,
                  limit: 1500000,
                  timeout: left,
                  validateHeaders: (h) =>
                      !_restricted.hasMatch(h['x-robots-tag'] ?? '') &&
                      RegExp(
                        r'^(?:text/html|application/xml|text/xml)(?:;|$)',
                        caseSensitive: false,
                      ).hasMatch(h['content-type'] ?? ''),
                );
              }, deadline: deadline),
            );
            if (excerpt != null && active()) {
              output[item.key] = excerpt;
              onOriginal?.call(item.key);
            }
            continue;
          }
          final request = http.Request('GET', uri)
            ..headers.addAll({
              'Accept': 'text/html, application/xhtml+xml',
              'User-Agent': 'iAssets/1.0 (https://bitlap.org/iAssets/)',
            });
          final body = await researchRequest(
            request,
            client: transport,
            limit: 750000,
            timeout: const Duration(seconds: 5),
            validateHeaders: (headers) {
              final type = headers['content-type']
                  ?.split(';')
                  .first
                  .trim()
                  .toLowerCase();
              return (type == 'text/html' || type == 'application/xhtml+xml') &&
                  !_restricted.hasMatch(headers['x-robots-tag'] ?? '');
            },
          );
          if (!active()) return;

          final value = await _parse(body, headline, characters);
          if (value != null) {
            output[item.key] = value;
            if (active()) onOriginal?.call(item.key);
          }
        } on ResearchFailure {
          continue;
        } on IOException {
          continue;
        } on http.ClientException {
          continue;
        } on TimeoutException {
          continue;
        } on FormatException {
          continue;
        }
      }
    }

    try {
      await Future.wait([worker(), worker()]);
      return output;
    } finally {
      if (client == null) transport.close();
    }
  }
}
