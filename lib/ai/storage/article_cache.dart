import 'dart:convert';
import 'dart:io';

import '../core/research_limits.dart';
import '../core/research_runtime.dart';
import '../feeds/article_reader.dart';
import '../feeds/feed_source.dart';
import '../models/web_research.dart';
import 'article_files.dart';
import 'research_database.dart';

typedef ArticleMeta = ({int seq, String origin, String summary, String digest});
typedef ArticleIndex = Map<String, ArticleMeta>;

/// Source and trend packets use the same evidence revisions. No prompt, user
/// notes, API keys or model response text belong in the shared article files.
class ArticleCache {
  const ArticleCache(this.db);
  final ResearchDatabase db;

  Future<ArticleIndex> index(String agent, List<PublicEvidence> events) {
    final ids = events.map((e) => e.id).toSet();
    if (ids.isEmpty) return Future.value({});
    return db.run((d) {
      final places = List.filled(ids.length, '?').join(',');
      return <String, ArticleMeta>{
        for (final r in d.select(
          'SELECT seq,event,origin,body FROM evidence WHERE latest=1 AND agent=? AND event IN ($places)',
          [agent, ...ids],
        ))
          r['event'] as String: _meta(r['seq'], r['origin'], r['body']),
      };
    });
  }

  static ArticleMeta _meta(int seq, String origin, String body) => (
    seq: seq,
    origin: origin,
    summary: String.fromCharCodes(body.trim().runes.take(600)),
    digest: body.isEmpty ? '' : researchId(body),
  );

  static String signature(ArticleIndex index, List<PublicEvidence> events) {
    final values = [
      for (final e in events)
        if (index[e.id]?.digest.isNotEmpty == true) [e.id, index[e.id]!.digest],
    ];
    return values.isEmpty ? '' : researchId(jsonEncode(values));
  }

  static String _key(PublicEvidence e, ArticleMeta meta) => researchId(
    jsonEncode([e.source.toString(), e.fact, e.version, meta.digest]),
  );

  /// Reading a detail never starts a request or takes a network lease.
  Future<ArticleContext?> cachedPreview(
    ArticleIndex metadata,
    PublicEvidence event,
    int sequence,
  ) async {
    final meta = metadata[event.id];
    if (meta == null || sequence <= 0 || meta.seq != sequence) return null;
    final key = _key(event, meta);
    final cached = await _claim({1: key}, {1: sequence}, {
      key: 1,
    }, cacheOnly: true);
    return cached.hits[key];
  }

  /// Keep the original positions (including gaps). Never send a search snippet
  /// as though it were a verified page or a publisher's feed summary.
  Future<Map<int, ArticleContext>> context(
    List<PublicEvidence> packet,
    ArticleIndex index, {
    required ReadingLimits reading,
    required bool trend,
    required bool Function() active,
    SearchArticles? fetch,
    void Function(Iterable<int> indices)? onOriginals,
  }) async {
    final data = <int, ArticleContext>{};
    final counts = <String, int>{};
    final keys = <int, String>{};
    final refs = <int, int>{};
    final chosen = <String, int>{};
    if (fetch != null) {
      for (final (i, event) in newestEvidence(packet)) {
        final meta = index[event.id];
        if (meta == null || !ArticleReader.eligible(event)) continue;
        final n = counts[meta.origin] ?? 0;
        if (n >= reading.articles) continue;
        final key = _key(event, meta);
        if (trend && !chosen.containsKey(key) && chosen.length >= 20) continue;
        counts[meta.origin] = n + 1;
        keys[i + 1] = key;
        refs[i + 1] = meta.seq;
        chosen.putIfAbsent(key, () => i + 1);
      }
      final resolved = <String, ArticleContext>{};
      var pending = Map.of(chosen);
      final clock = Stopwatch()..start();
      while (pending.isNotEmpty && active()) {
        final batch = await _claim(keys, refs, pending);
        resolved.addAll(batch.hits);
        if (batch.hits.isNotEmpty && active()) {
          onOriginals?.call(batch.hits.keys.map((key) => chosen[key]!));
        }
        if (batch.missing.isNotEmpty) {
          final found = <String, ArticleContext>{};
          // A cancelled job or a provider authentication/rate error must not
          // mark every article unavailable for other agents and providers.
          var completed = false;
          try {
            if (active()) {
              final result = await fetch({
                for (final i in batch.missing.values) i: packet[i - 1],
              });
              completed = true;
              for (final entry in batch.missing.entries) {
                final item = result[entry.value];
                if (item != null &&
                    item.text.trim().isNotEmpty &&
                    item.kind != ArticleKind.citation &&
                    item.kind != ArticleKind.summary) {
                  found[entry.key] = item;
                }
              }
            }
          } finally {
            await _finish(
              batch.missing.keys.toList(),
              found,
              batch.lease,
              completed && active(),
            );
          }
          resolved.addAll(found);
        }
        pending = batch.waiting;
        if (pending.isEmpty || clock.elapsed.inSeconds >= 90) break;
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
      for (final entry in keys.entries) {
        final value = resolved[entry.value];
        if (value != null) data[entry.key] = value;
      }
    }
    if (!active()) return {};
    for (final (i, e) in packet.indexed) {
      final summary = index[e.id]?.summary ?? '';
      if (summary.isNotEmpty) {
        data.putIfAbsent(
          i + 1,
          () => (kind: ArticleKind.summary, text: summary),
        );
      }
    }
    // Share a single trend budget fairly. Do not let the first period
    // consume all the space before the comparison period.
    final cap = trend && data.isNotEmpty ? 24000 ~/ data.length : 12000;
    return {
      for (final e in data.entries)
        e.key: (
          kind: e.value.kind,
          text: String.fromCharCodes(
            e.value.text.runes.take(
              e.value.kind == ArticleKind.summary
                  ? cap
                  : reading.characters.clamp(1, cap),
            ),
          ),
        ),
    };
  }

  // A short SQLite lease coordinates foreground and background engines.
  // Network work happens outside both the database transaction and UI thread.
  Future<
    ({
      Map<String, int> missing,
      Map<String, int> waiting,
      Map<String, ArticleContext> hits,
      int lease,
    })
  >
  _claim(
    Map<int, String> keys,
    Map<int, int> refs,
    Map<String, int> pending, {
    bool cacheOnly = false,
  }) => db.run((d) {
    final root = ArticleFiles.directory(d);
    final now = DateTime.now().millisecondsSinceEpoch;
    final lease = now + 120000;
    final hits = <String, ArticleContext>{};
    final waiting = <String, int>{}, missing = <String, int>{};
    for (final entry in pending.entries) {
      final key = entry.key;
      final row = d.select('SELECT * FROM article_cache WHERE key=?', [
        key,
      ]).firstOrNull;
      if (row != null && row['bytes'] > 0) {
        try {
          final value = ArticleFiles.file(root, key).readAsStringSync();
          if (value.isNotEmpty && utf8.encode(value).length == row['bytes']) {
            hits[key] = (
              kind: ArticleKind.values.byName(row['kind']),
              text: value,
            );
            d.execute('UPDATE article_cache SET touched=? WHERE key=?', [
              now,
              key,
            ]);
          }
        } on FileSystemException {
          /* A removed file is a cache miss. */
        } on FormatException {
          /* A partial file is a cache miss. */
        }
      }
      if (!cacheOnly && !hits.containsKey(key)) {
        if (row != null && row['retry'] > now) {
          if (row['kind'] == null) waiting[key] = entry.value;
        } else {
          d.execute(
            '''INSERT INTO article_cache(key,touched,retry) VALUES(?,?,?)
            ON CONFLICT(key) DO UPDATE SET touched=excluded.touched,retry=excluded.retry,kind=NULL,bytes=0''',
            [key, now, lease],
          );
          missing[key] = entry.value;
        }
      }
    }
    for (final entry in keys.entries) {
      if (!pending.containsKey(entry.value) ||
          (cacheOnly && !hits.containsKey(entry.value))) {
        continue;
      }
      d.execute(
        'INSERT OR IGNORE INTO article_refs(seq,key) SELECT seq,? FROM evidence WHERE seq=? AND latest=1',
        [entry.value, refs[entry.key]],
      );
    }
    return (missing: missing, waiting: waiting, hits: hits, lease: lease);
  });

  Future<void> _finish(
    List<String> keys,
    Map<String, ArticleContext> found,
    int lease,
    bool completed,
  ) => db.run((d) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final root = ArticleFiles.directory(d);
    for (final key in keys) {
      if (d.select('SELECT 1 FROM article_cache WHERE key=? AND retry=?', [
        key,
        lease,
      ]).isEmpty) {
        continue;
      }
      final value = found[key];
      var size = 0;
      if (value != null) {
        try {
          root.createSync(recursive: true);
          final bytes = utf8.encode(value.text);
          ArticleFiles.file(root, key).writeAsBytesSync(bytes);
          size = bytes.length;
        } on FileSystemException {
          /* Still use this response for the report. */
        }
      }
      d.execute(
        'UPDATE article_cache SET touched=?,kind=?,bytes=?,retry=? WHERE key=?',
        [
          now,
          size > 0 ? value!.kind.name : 'failed',
          size,
          size > 0 || !completed ? 0 : now + 900000,
          key,
        ],
      );
    }
    ArticleFiles.prune(d);
  });
}
