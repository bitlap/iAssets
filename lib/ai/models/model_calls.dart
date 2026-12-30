import 'dart:async';
import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import '../feeds/feed_source.dart';
import '../core/research_limits.dart';
import '../core/research_agent.dart';
import '../core/research_failure.dart';
import '../storage/research_database.dart';
import 'research_models.dart';
import '../research/research_journal.dart' show ReportMemory;
import 'model_tokens.dart';
import '../core/research_plan.dart';
import '../core/research_runtime.dart';

enum CallLimit { unlimited, daily, total }

class _CancelledCall implements Exception {
  const _CancelledCall();
}

class LimitReached implements Exception {
  const LimitReached();
}

typedef TokenTotals = ({int input, int output, int reported});
typedef ModelUsage = ({
  CallLimit mode,
  int cap,
  int today,
  int total,
  TokenTotals todayTokens,
  TokenTotals totalTokens,
});

extension UsageStatus on ModelUsage {
  bool get exhausted => switch (mode) {
    CallLimit.unlimited => false,
    CallLimit.daily => today >= cap,
    CallLimit.total => total >= cap,
  };
}

/// Group only by subscription. Relevance is decided exclusively by the model.
/// Home and individual source buttons use identical packets and cache keys.
Map<String, List<PublicEvidence>> sourcePackets(
  ResearchAgent agent,
  List<PublicEvidence> visible,
  Map<String, String> origins,
) {
  final groups = <String, List<PublicEvidence>>{};
  for (final e in visible) {
    final id = origins[e.id];
    if (id != null) (groups[id] ??= []).add(e);
  }
  final result = <String, List<PublicEvidence>>{};
  for (final feed in agent.plan.sources) {
    final id = FeedSource(feed.address, feed.branch).id;
    final batch = groups[id];
    if (batch != null) result[id] = batch;
  }
  return result;
}

/// Screen the complete set before applying the per-source cut. Deep research
/// uses publication time across batches. Ordinary reports re-rank by relevance.
Future<List<PublicEvidence>> screenHeadlines(
  List<PublicEvidence> items,
  Future<List<int>> Function(List<PublicEvidence>) choose, {
  int limit = ResearchLimits.storiesPerSource,
  bool newestFirst = false,
  void Function(int first, int last, int total)? onBatch,
}) async {
  if (limit < 1 || limit > ResearchLimits.maxArticles) {
    throw ArgumentError.value(limit);
  }
  var remaining = items;
  while (remaining.isNotEmpty) {
    final selected = <PublicEvidence>[];
    for (
      var start = 0;
      start < remaining.length;
      start += ResearchLimits.screeningBatch
    ) {
      final batch = remaining
          .skip(start)
          .take(ResearchLimits.screeningBatch)
          .toList();
      onBatch?.call(start + 1, start + batch.length, remaining.length);
      final ids = await choose(batch);
      if (ids.length > (newestFirst ? batch.length : limit)) {
        throw const FormatException("Too many headlines");
      }
      selected.addAll(ids.map((id) => batch[id - 1]));
    }
    if (selected.length <= limit) return selected;
    if (newestFirst) {
      return newestEvidence(selected).take(limit).map((e) => e.$2).toList();
    }
    remaining = selected;
  }
  return const [];
}

/// The selected model shares a budget. Cache entries stay scoped to the agent.
class ModelCalls {
  const ModelCalls(this.db, this.agent, {String? budget})
    : budget = budget ?? agent;
  final String budget;
  final ResearchDatabase db;
  final String agent;

  static int _day(DateTime date) =>
      date.year * 10000 + date.month * 100 + date.day;

  ModelUsage _read(Database d, int day) {
    final r = d.select('SELECT * FROM model_usage WHERE agent=?', [
      budget,
    ]).firstOrNull;
    final rows = d.select('SELECT * FROM model_tokens WHERE agent=?', [budget]);
    TokenTotals tokens(int period) {
      final row = rows.where((r) => r['day'] == period).firstOrNull;
      return (
        input: row?['input'] as int? ?? 0,
        output: row?['output'] as int? ?? 0,
        reported: row?['reported'] as int? ?? 0,
      );
    }

    return (
      todayTokens: tokens(day),
      totalTokens: tokens(0),
      mode: r == null
          ? CallLimit.unlimited
          : CallLimit.values.byName(r['mode']),
      cap: r?['cap'] as int? ?? 0,
      today: r?['day'] == day ? r!['today'] as int : 0,
      total: r?['total'] as int? ?? 0,
    );
  }

  Future<ModelUsage> usage({DateTime? now}) =>
      db.run((d) => _read(d, _day(now ?? DateTime.now())));

  // Keep two aggregate rows per configuration. Day zero is the lifetime total.
  Future<void> recordTokens(ModelTokens tokens, {DateTime? startedAt}) =>
      db.run((d) {
        // Use the reserved day even if the response arrives after midnight.
        final day =
            d.select('SELECT day FROM model_usage WHERE agent=?', [
                  budget,
                ]).firstOrNull?['day']
                as int?;
        if (day == null || day == 0) return;
        // A newer request can already have reserved the next day.
        d.execute(
          'DELETE FROM model_tokens WHERE agent=? AND day NOT IN (0,?)',
          [budget, day],
        );
        for (final period in [
          0,
          if (startedAt == null || _day(startedAt) == day) day,
        ]) {
          d.execute(
            """
        INSERT INTO model_tokens(agent,day,input,output,reported)
        VALUES (?,?,?,?,1)
        ON CONFLICT(agent,day) DO UPDATE SET
          input=input+excluded.input, output=output+excluded.output, reported=reported+1
      """,
            [budget, period, tokens.input, tokens.output],
          );
        }
      });

  Future<void> configure(CallLimit mode, int cap) => db.run((d) {
    if (mode != CallLimit.unlimited && (cap < 1 || cap > 999999999)) {
      throw ArgumentError('Invalid cap');
    }
    d.execute(
      'INSERT INTO model_usage(agent,mode,cap) VALUES(?,?,?) ON CONFLICT(agent) DO UPDATE SET mode=excluded.mode,cap=excluded.cap',
      [budget, mode.name, mode == CallLimit.unlimited ? 0 : cap],
    );
  });

  // Commit before dispatch. A timeout may already have incurred a charge.
  Future<void> reserve({DateTime? now}) => _charge(now: now);

  Future<void> _charge({DateTime? now, bool optional = false}) => db.run((d) {
    final day = _day(now ?? DateTime.now());
    final state = _read(d, day);
    if (optional && state.mode != CallLimit.unlimited) {
      final used = state.mode == CallLimit.daily ? state.today : state.total;
      if (state.cap - used < 2) throw const LimitReached();
    }
    if (state.exhausted) throw const LimitReached();
    d.execute(
      'INSERT INTO model_usage(agent,day,today,total) VALUES(?,?,?,?) ON CONFLICT(agent) DO UPDATE SET day=excluded.day,today=excluded.today,total=excluded.total',
      [budget, day, state.today + 1, state.total + 1],
    );
  });

  // Keep only the last successful probe fingerprint per model configuration in RAM.
  static final _verified = <(String?, String), String>{};
  (String?, String) get _scope => (db.directory?.path, budget);
  String _proof(ModelProfile profile, String token) =>
      researchId(jsonEncode([profile.toJson(), token]));
  bool verified(ModelProfile profile, String token) =>
      _verified[_scope] == _proof(profile, token);

  static final _cooldown = ResearchCooldown<(String?, String)>();
  // All agents using this configuration share one FIFO in this engine.
  // Cache hits stay outside it. Recheck authorization and cooldown at the head.
  static final _queues = <(String?, String), Completer<void>>{};
  static final _clock = Stopwatch()..start();
  static final _next = <(String?, String), Duration>{};

  Future<T> _dispatch<T>(
    Future<T> Function() send, {
    Future<bool> Function()? authorize,
    bool optional = false,
  }) async {
    final scope = _scope;
    _cooldown.check(scope);
    final prior = _queues[scope];
    final done = _queues[scope] = Completer<void>();
    try {
      if (prior != null) await prior.future;
      _cooldown.check(scope);
      final wait = (_next[scope] ?? Duration.zero) - _clock.elapsed;
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      return await _cooldown.run(scope, () async {
        if (authorize != null && !await authorize()) {
          throw const _CancelledCall();
        }
        await _charge(optional: optional);
        final start = _clock.elapsed;
        _next.removeWhere((_, until) => until <= start);
        _next[scope] = start + const Duration(milliseconds: 350);
        return send();
      });
    } finally {
      if (identical(_queues[scope], done)) _queues.remove(scope);
      done.complete();
    }
  }

  /// Check the last slot inside the same transaction that debits the search.
  Future<T?> lookup<T>(
    Future<T> Function() send, {
    Future<bool> Function()? authorize,
  }) async {
    try {
      return await _dispatch(send, optional: true, authorize: authorize);
    } on LimitReached {
      return null;
    }
  }

  Future<bool> test(ModelProfile profile, BriefProvider provider) async {
    if (!profile.remote || !await provider.available(profile)) return false;
    final ok = await _dispatch(() {
      _verified.remove(_scope);
      return provider.probe(profile, record: recordTokens);
    });
    if (!ok) return false;
    _verified[_scope] = _proof(profile, provider.token);
    return true;
  }

  Future<void> invalidate() {
    _verified.remove(_scope);
    return clearCache();
  }

  Future<void> clearCache() {
    return db.run(
      (d) => d.execute('DELETE FROM model_cache WHERE agent=?', [agent]),
    );
  }

  static final _screening = <(String?, String, String), Future<List<int>>>{};

  Future<List<int>> screen(
    ModelProfile profile,
    List<PublicEvidence> batch,
    List<ResearchStock> stocks,
    Future<List<int>> Function() send, {
    AgentPrompts prompts = const AgentPrompts(),
    Map<String, String> summaries = const {},
    int limit = ResearchLimits.storiesPerSource,
    required Future<bool> Function() authorize,
  }) {
    final key = researchId(
      jsonEncode([
        'screen',
        profile.toJson(),
        BriefProvider.instructions(prompts),
        BriefProvider.screeningPrompt(
          batch,
          stocks,
          limit: limit,
          summaries: summaries,
        ),
      ]),
    );
    final pending = (db.directory?.path, agent, key);
    Future<List<int>> run() async {
      final cached = await _lookup(key);
      if (cached != null) {
        return BriefProvider.selection(cached, batch.length, limit: limit);
      }
      if (!profile.remote && !await authorize()) {
        throw StateError('Screening cancelled');
      }
      final encoded = jsonEncode(
        await (profile.remote ? _dispatch(send, authorize: authorize) : send()),
      );
      final ids = BriefProvider.selection(encoded, batch.length, limit: limit);
      await _save(key, encoded);
      return ids;
    }

    return _screening.putIfAbsent(
      pending,
      () => run().whenComplete(() {
        _screening.remove(pending);
      }),
    );
  }

  static final _pending =
      <(String?, String, String), Future<List<ResearchClaim>>>{};

  Future<List<ResearchClaim>> run(
    ModelRequest request,
    Future<List<ResearchClaim>> Function() send, {
    Future<void> Function()? beforeSend,
    bool regenerate = false,
    required Future<bool> Function() authorize,
  }) {
    final key = (db.directory?.path, agent, request.fingerprint);
    return _pending.putIfAbsent(
      key,
      () => _run(request, send, authorize, beforeSend, regenerate).whenComplete(
        () {
          _pending.remove(key);
        },
      ),
    );
  }

  Future<List<ResearchClaim>> _run(
    ModelRequest request,
    Future<List<ResearchClaim>> Function() send,
    Future<bool> Function() authorize,
    Future<void> Function()? beforeSend,
    bool regenerate,
  ) async {
    final hit = regenerate ? null : await cached(request);
    if (hit != null) return hit;
    // Share article retrieval as well as analysis across identical requests.
    if (beforeSend != null) {
      if (!await authorize()) return const [];
      await beforeSend();
    }
    final List<ResearchClaim> claims;
    try {
      if (!request.remote && !await authorize()) return const [];
      claims = await (request.remote
          ? _dispatch(send, authorize: authorize)
          : send());
    } on InsufficientEvidence {
      // Only the explicit structured abstention is reusable, never a blank response.
      await _save(request.fingerprint, _insufficient);
      rethrow;
    } on _CancelledCall {
      return const [];
    }
    if (claims.isEmpty) return claims;
    final indices = {
      for (final (i, event) in request.events.indexed) event.id: i + 1,
    };
    String encode(List<ResearchClaim> rows) => jsonEncode([
      for (final claim in rows)
        {
          'ids': [for (final id in claim.evidenceIds) indices[id]],
          'text': claim.text,
        },
    ]);
    final encoded = encode(claims);
    final checked = BriefProvider.decode(encoded, request.events);
    final annotations = claims.stockImpacts;
    if (checked.isNotEmpty) {
      final data = checked.length == claims.length ? encoded : encode(checked);
      await _save(
        request.fingerprint,
        request.coverage == null && annotations.isEmpty
            ? data
            : jsonEncode({
                'claims': data,
                'coverage': request.coverage,
                if (annotations.isNotEmpty) 'impacts': annotations,
              }),
      );
    }
    if (annotations.isEmpty) return checked;
    if (checked.length == claims.length) {
      return ReportFindings(checked, annotations);
    }
    return _restore(checked, [
      for (final impact in annotations) impact.toJson(),
    ]);
  }

  static List<ResearchClaim> _restore(
    List<ResearchClaim> claims,
    Object? rows,
  ) {
    if (rows == null || claims.isEmpty) return claims;
    final impacts = StockImpact.parse(
      rows,
      cited: claims.expand((c) => c.evidenceIds).toSet(),
    );
    return impacts.isEmpty ? claims : ReportFindings(claims, impacts);
  }

  static const _insufficient = 'insufficient-v1';

  Future<List<ResearchClaim>?> cached(ModelRequest request) async {
    final encoded = await _lookup(request.fingerprint);
    if (encoded == null) return null;
    if (encoded == _insufficient) throw const InsufficientEvidence();
    try {
      final payload = encoded.startsWith('{') ? jsonDecode(encoded) : null;
      if (payload is Json) request.coverage = payload['coverage'];
      final claims = BriefProvider.decode(
        payload == null ? encoded : payload['claims'],
        request.events,
      );
      return claims.isEmpty ? null : _restore(claims, payload?['impacts']);
    } catch (_) {
      return null;
    }
  }

  Future<String?> _lookup(String key) => db.run((d) {
    return d.select(
          'SELECT result FROM model_cache WHERE agent=? AND fingerprint=?',
          [agent, key],
        ).firstOrNull?['result']
        as String?;
  });

  Future<void> _save(String key, String encoded) => db.run((d) {
    d.execute('INSERT OR REPLACE INTO model_cache VALUES(?,?,?,?)', [
      agent,
      key,
      DateTime.now().millisecondsSinceEpoch,
      encoded,
    ]);
    // Independent capacity limits. A clock change never invalidates a result.
    final batch = key.startsWith('batch:');
    final scope = batch
        ? "fingerprint GLOB 'batch:*'"
        : "fingerprint NOT GLOB 'report:*' AND fingerprint NOT GLOB 'batch:*'";
    d.execute(
      "DELETE FROM model_cache WHERE rowid IN (SELECT rowid FROM model_cache WHERE agent=? AND $scope ORDER BY rowid DESC LIMIT -1 OFFSET ?)",
      [agent, batch ? 256 : 64],
    );
  });
}

class ModelRequest {
  ModelRequest(
    ModelProfile profile,
    this.events,
    String language,
    DateTime? boundary, {
    bool trend = false,
    int? trendDays,
    ReportSynthesis? synthesis,
    this.memory = const ReportMemory(),
    String summarySignature = "",
    bool webResearch = false,
    ReadingLimits reading = ResearchLimits.reading,
    AgentPrompts prompts = const AgentPrompts(),
    List<ResearchStock> stocks = const [],
  }) : remote = profile.remote,
       intermediate = synthesis?.intermediate ?? false,
       promptSnapshot = prompts.snapshot(
         synthesis != null
             ? PromptKind.combined
             : trend || boundary != null
             ? PromptKind.trend
             : PromptKind.source,
       ),
       _digest = researchId(
         jsonEncode([
           profile.toJson(),
           if (memory.notes.isNotEmpty) ResearchNote.versions(memory.notes),
           if (summarySignature.isNotEmpty) summarySignature,
           if (webResearch)
             [
               events.length > reading.articles ? 'web-v4-newest' : 'web-v3',
               reading.articles,
               reading.characters,
               for (final event in events) event.source.toString(),
             ],
           BriefProvider.instructions(prompts),
           BriefProvider.prompt(
             events,
             language,
             // Optional display metadata must not invalidate paid legacy reports.
             includeImpacts: false,
             boundary: boundary,
             trend: trend,
             trendDays: trendDays,
             synthesis: synthesis,
             memory: memory,
             prompts: prompts,
             stocks: stocks,
           ),
           for (final event in events) [event.id, event.version],
         ]),
       );
  final List<PublicEvidence> events;
  final ReportMemory memory;
  final ReportPrompts promptSnapshot;
  String? coverage;
  final bool remote, intermediate;
  final String _digest;
  String get fingerprint => intermediate ? 'batch:$_digest' : _digest;
}
