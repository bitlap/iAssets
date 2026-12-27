import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import '../feeds/feed_source.dart';
import '../core/research_limits.dart';
import '../core/research_agent.dart';
import '../core/research_failure.dart';
import '../storage/research_database.dart';
import 'research_models.dart';
import 'model_tokens.dart';
import '../core/research_plan.dart';
import '../core/research_runtime.dart';

enum CallLimit { unlimited, daily, total }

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

/// Screen the complete visible set. When several batches return more than
/// the source limit, let the model rank the survivors again across batches.
Future<List<PublicEvidence>> screenHeadlines(
  List<PublicEvidence> items,
  Future<List<int>> Function(List<PublicEvidence>) choose, {
  int limit = ResearchLimits.storiesPerSource,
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
      if (ids.length > limit) throw const FormatException("Too many headlines");
      selected.addAll(ids.map((id) => batch[id - 1]));
    }
    if (selected.length <= limit) return selected;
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
  Future<void> reserve({DateTime? now}) => db.run((d) {
    final day = _day(now ?? DateTime.now());
    final state = _read(d, day);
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
  Future<T> _dispatch<T>(Future<T> Function() send) =>
      _cooldown.run(_scope, () async {
        await reserve();
        return send();
      });

  /// A hosted search is a separately metered call. Keep the last call for analysis.
  Future<T?> lookup<T>(Future<T> Function() send) async {
    final u = await usage();
    final used = u.mode == CallLimit.daily ? u.today : u.total;
    if (u.mode != CallLimit.unlimited && u.cap - used < 2) return null;
    return _dispatch(send);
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
    int limit = ResearchLimits.storiesPerSource,
    required Future<bool> Function() authorize,
  }) {
    final key = researchId(
      jsonEncode([
        'screen',
        profile.toJson(),
        BriefProvider.instructions(prompts),
        BriefProvider.screeningPrompt(batch, stocks, limit: limit),
      ]),
    );
    final pending = (db.directory?.path, agent, key);
    Future<List<int>> run() async {
      final cached = await _lookup(key, DateTime.now().millisecondsSinceEpoch);
      if (cached != null) {
        return BriefProvider.selection(cached, batch.length, limit: limit);
      }
      if (!await authorize()) throw StateError('Screening cancelled');
      final encoded = jsonEncode(
        await (profile.remote ? _dispatch(send) : send()),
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
    required Future<bool> Function() authorize,
  }) {
    final key = (db.directory?.path, agent, request.fingerprint);
    return _pending.putIfAbsent(
      key,
      () => _run(request, send, authorize, beforeSend).whenComplete(() {
        _pending.remove(key);
      }),
    );
  }

  Future<List<ResearchClaim>> _run(
    ModelRequest request,
    Future<List<ResearchClaim>> Function() send,
    Future<bool> Function() authorize,
    Future<void> Function()? beforeSend,
  ) async {
    final hit = await cached(request);
    if (hit != null) return hit;
    if (!await authorize()) return const [];
    // Share article retrieval as well as analysis across identical requests.
    if (beforeSend != null) {
      await beforeSend();
      if (!await authorize()) return const [];
    }
    final claims = await _dispatch(send);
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
    if (checked.isNotEmpty) {
      await _save(
        request.fingerprint,
        checked.length == claims.length ? encoded : encode(checked),
      );
    }
    return checked;
  }

  Future<List<ResearchClaim>?> cached(
    ModelRequest request, {
    DateTime? now,
  }) async {
    final encoded = await _lookup(
      request.fingerprint,
      (now ?? DateTime.now()).millisecondsSinceEpoch,
    );
    if (encoded == null) return null;
    try {
      final claims = BriefProvider.decode(encoded, request.events);
      return claims.isEmpty ? null : claims;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _lookup(String key, int time) => db.run((d) {
    d.execute(
      'DELETE FROM model_cache WHERE agent=? AND (created<=? OR created>?)',
      [agent, time - ResearchLimits.cacheLifetime.inMilliseconds, time],
    );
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
    d.execute(
      'DELETE FROM model_cache WHERE rowid IN (SELECT rowid FROM model_cache WHERE agent=? ORDER BY created DESC,rowid DESC LIMIT -1 OFFSET 64)',
      [agent],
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
    ReportSynthesis? synthesis,
    bool webResearch = false,
    ReadingLimits reading = ResearchLimits.reading,
    AgentPrompts prompts = const AgentPrompts(),
    List<ResearchStock> stocks = const [],
  }) : promptSnapshot = prompts.snapshot(
         synthesis != null
             ? PromptKind.combined
             : trend || boundary != null
             ? PromptKind.trend
             : PromptKind.source,
       ),
       fingerprint = researchId(
         jsonEncode([
           profile.toJson(),
           if (webResearch)
             [
               'web-v3',
               reading.articles,
               reading.characters,
               for (final event in events) event.source.toString(),
             ],
           BriefProvider.instructions(prompts),
           BriefProvider.prompt(
             events,
             language,
             boundary: boundary,
             trend: trend,
             synthesis: synthesis,
             prompts: prompts,
             stocks: stocks,
           ),
           for (final event in events) [event.id, event.version],
         ]),
       );
  final List<PublicEvidence> events;
  final ReportPrompts promptSnapshot;
  final String fingerprint;
}
