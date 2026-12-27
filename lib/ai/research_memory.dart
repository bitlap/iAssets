part of 'research_desk.dart';

/// Only source material is indexed. Private notes, watch terms, model output
/// and portfolio access never become evidence for a model.
typedef MemoryEntry = ({
  PublicEvidence event,
  String body,
  int sequence,
  bool corrected,
});
typedef TrackedTopic = ({String term, int unread, int cursor});

class MemoryReview {
  const MemoryReview({
    required this.entries,
    required this.bins,
    required this.sources,
    required this.sinceReport,
    required this.current,
    required this.previous,
    required this.revisions,
    required this.cursor,
    required this.tracking,
    required this.packet,
    required this.days,
    required this.boundary,
  });
  final List<MemoryEntry> entries;
  final List<int> bins;
  final Map<String, int> sources;
  final int? sinceReport;
  final List<TrackedTopic> tracking;
  final List<PublicEvidence> packet;
  final int current, previous, revisions, cursor, days;
  final DateTime boundary;
}

MemoryEntry _entry(Row r) => (
  event: (
    id: r['event'] as String,
    version: r['version'] as int,
    branch: ResearchBranch.values.byName(r['branch']),
    publishedAt: DateTime.fromMillisecondsSinceEpoch(r['published']),
    source: Uri.parse(r['link']),
    fact: r['headline'] as String,
  ),
  body: r['body'] as String,
  sequence: r['seq'] as int,
  corrected: r['corrected'] == 1,
);

/// Synchronous SQL helpers run exclusively inside ResearchDatabase.run.
class ResearchArchive {
  const ResearchArchive(this.db);
  final ResearchDatabase db;

  Future<Map<String, Journal>> load({bool includeReports = true}) => db.run((
    d,
  ) {
    final journals = <String, Journal>{};
    for (final r in d.select('SELECT * FROM checkpoints')) {
      final j = journals.putIfAbsent(r['agent'], Journal.new);
      j.checked[r['origin']] = r['checked'];
      j.attempts[r['origin']] = r['attempted'];
      if (j.lastAlert < r['alert']) j.lastAlert = r['alert'];
    }
    for (final pair in journals.entries) {
      final j = pair.value;
      for (final r in d.select(
        'SELECT * FROM evidence WHERE agent=? AND latest=1 ORDER BY published DESC,seq DESC LIMIT 250',
        [pair.key],
      )) {
        final item = _entry(r);
        j.events[item.event.id] = item.event;
        j.excerpts[item.event.id] = item.body;
        j.origins[item.event.id] = r['origin'];
        if (item.corrected) j.changes.add(item.event.id);
      }
    }
    if (!includeReports) return journals;
    for (final r in d.select('SELECT * FROM reports ORDER BY created DESC')) {
      journals
          .putIfAbsent(r['agent'], Journal.new)
          .reports
          .add(ResearchReport.fromJson(jsonDecode(r['snapshot'])));
    }
    return journals;
  });

  Future<void> setFeedback(
    String id,
    ResearchReport report,
    ReportFeedback? feedback,
  ) => db.run((d) {
    final snapshot = report.toJson()..['feedback'] = feedback?.toJson();
    d.execute('UPDATE reports SET snapshot=? WHERE agent=? AND created=?', [
      jsonEncode(snapshot),
      id,
      report.time.microsecondsSinceEpoch,
    ]);
    if (d.updatedRows != 1) throw StateError('Report not found');
  });

  Future<void> report(String id, ResearchReport report, bool remove) =>
      db.run((d) {
        final key = [id, report.time.microsecondsSinceEpoch];
        if (remove) {
          d.execute('DELETE FROM reports WHERE agent=? AND created=?', key);
        } else {
          d.execute('INSERT INTO reports VALUES(?,?,?,?)', [
            ...key,
            jsonEncode(report.toJson()),
            report.topic,
          ]);
        }
      });

  Future<void> edited(String id, bool delete, Set<String> active) =>
      db.run((d) {
        if (delete) {
          ResearchDatabase.remove(d, id);
        } else {
          for (final r in d.select(
            'SELECT origin FROM checkpoints WHERE agent=?',
            [id],
          )) {
            if (!active.contains(r['origin'])) {
              ResearchDatabase.forgetSource(d, id, r['origin']);
            }
          }
        }
      });

  Future<({bool alert, List<PublicEvidence> accepted})> ingest(
    ResearchAgent agent,
    String origin,
    List<PublicEvidence> batch,
    Map<String, String> bodies,
    int now,
    int lastAlert, {
    FeedSource? scheduledFeed,
  }) => db.run((d) {
    final id = agent.id;
    if (scheduledFeed != null) {
      // WorkManager can outlive an edit in the foreground engine.
      final row = d.select(
        'SELECT preferences FROM researchers JOIN feeds USING(agent) '
        'WHERE agent=? AND branch=? AND address=?',
        [id, scheduledFeed.branch.name, scheduledFeed.address],
      ).firstOrNull;
      final plan = row == null ? null : jsonDecode(row['preferences'])['plan'];
      if (plan == null ||
          plan['paused'] == true ||
          plan['hours'] != agent.plan.hours ||
          plan['alerts'] != agent.plan.alerts ||
          origin != scheduledFeed.id) {
        throw const _SubscriptionChanged();
      }
      final checkpoint = d.select(
        'SELECT MAX(alert) AS latest, MAX(CASE WHEN origin=? THEN checked END) AS checked FROM checkpoints WHERE agent=?',
        [origin, id],
      ).single;
      if ((checkpoint['checked'] ?? 0) >= now) {
        throw const _SubscriptionChanged();
      }
      if ((checkpoint['latest'] ?? 0) > lastAlert) {
        lastAlert = checkpoint['latest'];
      }
    }
    final first = d.select(
      'SELECT 1 FROM checkpoints WHERE agent=? AND origin=?',
      [id, origin],
    ).isEmpty;
    final accepted = <PublicEvidence>[];
    var alert = false;
    for (final e in const ResearchRuntime().select(batch)) {
      final old = d.select(
        'SELECT seq,version,headline,body,link FROM evidence WHERE agent=? AND event=? AND latest=1',
        [id, e.id],
      ).firstOrNull;
      final body = bodies[e.id] ?? '';
      if (old != null) {
        if (old['version'] > e.version) continue;
        if (old['headline'] == e.fact &&
            old['link'] == e.source.toString() &&
            old['body'] == body) {
          if (e.version > old['version']) {
            d.execute('UPDATE evidence SET version=? WHERE seq=?', [
              e.version,
              old['seq'],
            ]);
          }
          accepted.add(e);
          continue;
        }
        d.execute('UPDATE evidence SET latest=0 WHERE seq=?', [old['seq']]);
      }
      accepted.add(e);
      final published = e.publishedAt.millisecondsSinceEpoch;
      d.execute(
        '''INSERT INTO evidence(agent,origin,event,version,branch,published,observed,link,headline,body,latest,corrected)
        VALUES(?,?,?,?,?,?,?,?,?,?,1,?)''',
        [
          id,
          origin,
          e.id,
          e.version,
          e.branch.name,
          published,
          now,
          e.source.toString(),
          e.fact,
          body,
          old == null ? 0 : 1,
        ],
      );
      if (!first &&
          agent.plan.alerts &&
          now - lastAlert > const Duration(hours: 8).inMilliseconds &&
          (old != null ||
              now - published < const Duration(days: 1).inMilliseconds)) {
        alert = true;
      }
    }
    d.execute('INSERT OR REPLACE INTO checkpoints VALUES(?,?,?,?,?)', [
      id,
      origin,
      now,
      now,
      alert ? now : lastAlert,
    ]);
    return (alert: alert, accepted: accepted);
  });

  Future<void> follow(String id, String query, int? cursor) => db.run((d) {
    final term = query.trim();
    if (term.isEmpty || term.length > 240) {
      throw const FormatException('Invalid watch');
    }
    if (cursor == null) {
      d.execute('DELETE FROM watches WHERE agent=? AND term=?', [id, term]);
    } else {
      d.execute(
        'INSERT INTO watches VALUES(?,?,?) ON CONFLICT(agent,term) DO UPDATE SET reviewed=max(reviewed,excluded.reviewed)',
        [id, term, cursor],
      );
    }
  });

  Future<List<MemoryEntry>> versions(String id, String event) => db.run(
    (d) => [
      for (final row in d.select(
        'SELECT * FROM evidence WHERE agent=? AND event=? ORDER BY seq DESC',
        [id, event],
      ))
        _entry(row),
    ],
  );

  Future<bool> current(String id, List<PublicEvidence> packet) => db.run(
    (d) => packet.every((e) {
      final r = d.select(
        'SELECT * FROM evidence WHERE agent=? AND event=? AND latest=1',
        [id, e.id],
      ).firstOrNull;
      return r != null && _entry(r).event == e;
    }),
  );

  Future<void> clear(String id) => db.run((d) {
    // Retain saved evaluations but revoke their use in future prompts.
    d.execute(
      "UPDATE reports SET snapshot=json_remove(snapshot, '\$.feedback.profile') "
      "WHERE agent=? AND json_extract(snapshot, '\$.feedback.profile') IS NOT NULL",
      [id],
    );
    for (final t in ['evidence', 'watches', 'checkpoints', 'model_cache']) {
      d.execute('DELETE FROM $t WHERE agent=?', [id]);
    }
  });

  Future<MemoryReview> review(
    ResearchAgent agent, {
    String query = '',
    int days = 90,
    int limit = 40,
    DateTime? now,
  }) => db.run((d) {
    final end = now ?? DateTime.now();
    final boundary = end.subtract(Duration(days: days));
    final start = boundary.subtract(Duration(days: days));
    final args = <Object?>[agent.id];
    const base = 'agent=? AND latest=1';
    // Quoted terms prevent MATCH syntax injection. CJK and punctuation are
    // matched as literal substrings because unicode61 does not segment them.
    String filter(String term, List<Object?> values) {
      final tokens = term
          .trim()
          .split(RegExp(r'\s+'))
          .where((t) => t.isNotEmpty)
          .toList();
      if (tokens.isEmpty) return '';
      if (tokens.every((t) => RegExp(r'^[a-zA-Z0-9]+$').hasMatch(t))) {
        values.add(tokens.map((t) => '"$t"*').join(' AND '));
        return ' AND seq IN (SELECT rowid FROM search_index WHERE search_index MATCH ?)';
      }
      final conditions = <String>[];
      for (final t in tokens) {
        values.add(t.toLowerCase());
        conditions.add("instr(lower(headline||' '||body),?)>0");
      }
      return ' AND ${conditions.join(' AND ')}';
    }

    final cursor =
        d.select(
              'SELECT coalesce(max(seq),0) AS n FROM evidence WHERE agent=?',
              [agent.id],
            ).single['n']
            as int;
    final tracking = <TrackedTopic>[];
    for (final w in d.select(
      'SELECT * FROM watches WHERE agent=? ORDER BY rowid DESC',
      [agent.id],
    )) {
      final params = [...args, w['reviewed']];
      final expr = filter(w['term'], params);
      final unread =
          d
                  .select(
                    'SELECT count(*) n FROM evidence WHERE $base AND seq>?$expr',
                    params,
                  )
                  .single['n']
              as int;
      tracking.add((
        term: w['term'] as String,
        unread: unread,
        cursor: w['reviewed'] as int,
      ));
    }
    final params = [...args];
    final match = filter(query, params);
    final where = '$base$match';
    final span = days == 0 ? '' : ' AND published>=?';
    final active = [...params, if (days != 0) boundary.millisecondsSinceEpoch];
    final counts = d
        .select(
          'SELECT count(*) n,coalesce(sum(corrected),0) c FROM evidence WHERE $where$span',
          active,
        )
        .single;
    final earlier = [
      ...params,
      start.millisecondsSinceEpoch,
      boundary.millisecondsSinceEpoch,
    ];
    final prior = '$where AND published>=? AND published<?';
    final previous = days == 0
        ? 0
        : d
                  .select(
                    'SELECT count(*) n FROM evidence WHERE $prior',
                    earlier,
                  )
                  .single['n']
              as int;
    final entries = [
      for (final r in d.select(
        'SELECT * FROM evidence WHERE $where$span ORDER BY published DESC,seq DESC LIMIT ?',
        [...active, limit],
      ))
        _entry(r),
    ];
    final past = previous == 0
        ? <PublicEvidence>[]
        : [
            for (final r in d.select(
              'SELECT * FROM evidence WHERE $prior ORDER BY published DESC,seq DESC LIMIT 4',
              earlier,
            ))
              _entry(r).event,
          ];
    final sources = <String, int>{};
    for (final r in d.select(
      'SELECT origin, count(*) n FROM evidence WHERE $where$span GROUP BY origin',
      active,
    )) {
      final f = agent.plan.sources
          .where((f) => FeedSource(f.address, f.branch).id == r['origin'])
          .firstOrNull;
      if (f == null) continue;
      final host = Uri.parse(f.address).host;
      sources[host] = (sources[host] ?? 0) + (r['n'] as int);
    }
    // Anchor a follow-up in its previous public citations. Resolve each ID
    // against the latest revision. Never include saved text or private queries
    // in a model request.
    final saved = d.select(
      'SELECT snapshot FROM reports WHERE agent=? AND topic=? ORDER BY created DESC LIMIT 1',
      [agent.id, query.toLowerCase()],
    ).firstOrNull;
    final last = saved == null
        ? null
        : ResearchReport.fromJson(jsonDecode(saved['snapshot']));
    final recalled = <PublicEvidence>[];
    if (last != null) {
      for (final old in last.events) {
        final row = d.select(
          'SELECT * FROM evidence WHERE $where AND event=?',
          [...params, old.id],
        ).firstOrNull;
        if (row == null) continue;
        final e = _entry(row).event;
        if (days != 0 && e.publishedAt.isBefore(start)) continue;
        recalled.add(e);
        if (recalled.length == 2) break;
      }
    }
    final packet = <String, PublicEvidence>{};
    for (final e in [
      ...entries.take(3).map((r) => r.event),
      ...past.take(2),
      ...recalled,
      ...entries.map((r) => r.event),
      ...past,
    ]) {
      packet[e.id] = e;
      if (packet.length == 8) break;
    }
    final bins = List<int>.filled(12, 0);
    if (days > 0) {
      for (final row in d.select(
        'SELECT CAST((published-?)*12/? AS INTEGER) AS bucket, count(*) n FROM evidence WHERE $where$span GROUP BY bucket',
        [
          boundary.millisecondsSinceEpoch,
          Duration(days: days).inMilliseconds,
          ...active,
        ],
      )) {
        bins[(row['bucket'] as int).clamp(0, 11)] += row['n'] as int;
      }
    }
    final since = last == null
        ? null
        : d.select(
                'SELECT count(*) n FROM evidence WHERE $where AND observed>?',
                [...params, last.time.millisecondsSinceEpoch],
              ).single['n']
              as int;
    return MemoryReview(
      bins: bins,
      sinceReport: since,
      entries: entries,
      current: counts['n'],
      previous: previous,
      revisions: counts['c'],
      cursor: cursor,
      tracking: tracking,
      packet: packet.values.toList()
        ..sort((a, b) => b.publishedAt.compareTo(a.publishedAt)),
      sources: sources,
      days: days,
      boundary: boundary,
    );
  });
}
