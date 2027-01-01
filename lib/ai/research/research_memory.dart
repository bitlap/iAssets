part of 'research_desk.dart';

PublicEvidence _evidence(Row r) => (
  id: r['event'] as String,
  version: r['version'] as int,
  branch: ResearchBranch.values.byName(r['branch']),
  publishedAt: DateTime.fromMillisecondsSinceEpoch(r['published']),
  source: Uri.parse(r['link']),
  fact: r['headline'] as String,
);
MemoryEntry _entry(Row r) => (
  event: _evidence(r),
  body: r['body'] as String,
  sequence: r['seq'] as int,
  corrected: r['corrected'] == 1,
);

/// Synchronous SQL helpers run exclusively inside ResearchDatabase.run.
class ResearchArchive {
  const ResearchArchive(this.db);
  final ResearchDatabase db;

  /// Store only the identifiers in the last successful response. Reconstruct
  /// that exact batch from public evidence; never copy an agent's whole archive.
  Future<FeedBatch?> sharedBatch(
    String agent,
    FeedSource feed,
    int checked, {
    required bool manual,
    required int interval,
  }) {
    final feedKey = feed.cacheKey, origin = feed.id;
    final now = DateTime.now().millisecondsSinceEpoch;
    final cutoff =
        now - (manual ? const Duration(hours: 1).inMilliseconds : interval);
    return db.run((d) {
      final row = d
          .select(
            '''SELECT agent,origin,checked,batch,publisher_ids FROM checkpoints
        WHERE feed_key=? AND (agent<>? OR origin<>?) AND checked>? AND checked>? AND checked<=?
        AND batch IS NOT NULL AND (?=0 OR manual_at=checked)
        ORDER BY checked DESC LIMIT 1''',
            [feedKey, agent, origin, checked, cutoff, now, manual ? 1 : 0],
          )
          .firstOrNull;
      if (row == null) return null;
      final events = <PublicEvidence>[];
      final guids = (jsonDecode(row['publisher_ids'] ?? '{}') as Map)
          .cast<String, String>();
      final bodies = <String, String>{};
      for (final r in d.select(
        '''SELECT e.* FROM json_each(?) b
        JOIN evidence e ON e.agent=? AND e.origin=? AND e.latest=1 AND e.event=b.value
        ORDER BY b.key''',
        [row['batch'], row['agent'], row['origin']],
      )) {
        final event = _evidence(r);
        events.add(event);
        if (r['body'] != '') bodies[event.id] = r['body'];
      }
      if (events.length != (jsonDecode(row['batch']) as List).length) {
        return null;
      }
      return (
        events: events,
        bodies: bodies,
        guids: guids,
        fetched: row['checked'] as int,
      );
    });
  }

  Future<ArticleIndex> articleIndex(String id, List<PublicEvidence> events) =>
      ArticleCache(db).index(id, events);

  Future<void> markRead(String agent, Map<String, int> stamps) => db.run((d) {
    for (final entry in stamps.entries) {
      d.execute(
        'UPDATE checkpoints SET unread_at=NULL WHERE agent=? AND origin=? AND unread_at=?',
        [agent, entry.key, entry.value],
      );
    }
  });

  Future<Map<String, Journal>> load({bool includeReports = true}) => db.run((
    d,
  ) {
    final journals = <String, Journal>{};
    for (final r in d.select(
      'SELECT agent,origin,checked,manual_at,feed_key,unread_at,attempted FROM checkpoints',
    )) {
      final j = journals.putIfAbsent(r['agent'], Journal.new);
      j.checked[r['origin']] = r['checked'];
      if (r['feed_key'] case final String key) j.feedKeys[r['origin']] = key;
      if (r['unread_at'] case final int time) j.unread[r['origin']] = time;
      if (r['manual_at'] case final int time) j.manualAt[r['origin']] = time;
      j.attempts[r['origin']] = r['attempted'];
    }
    for (final pair in journals.entries) {
      final j = pair.value;
      for (final origin in j.checked.keys) {
        for (final r in d.select(
          'SELECT event,version,branch,published,link,headline,corrected FROM evidence WHERE agent=? AND origin=? AND latest=1 ORDER BY published DESC,event LIMIT ?',
          [pair.key, origin, ResearchLimits.recentEventsPerSource],
        )) {
          final event = _evidence(r);
          j.events[event.id] = event;
          j.origins[event.id] = origin;
          if (r['corrected'] == 1) j.changes.add(event.id);
        }
      }
    }
    if (!includeReports) return journals;
    ReportStore.load(d, journals);
    return journals;
  });

  Future<void> saveContributions(
    String id,
    int key,
    bool enabled,
    ReportFeedback? feedback,
    ResearchNote? previous,
    ResearchNote? replacement,
  ) => db.run((d) {
    final snapshot = jsonDecode(
      d.select('SELECT snapshot FROM reports WHERE agent=? AND created=?', [
        id,
        key,
      ]).single['snapshot'],
    ) as Json;
    if (enabled) {
      snapshot.remove('memoryOff');
    } else {
      snapshot['memoryOff'] = true;
    }
    d.execute('UPDATE reports SET snapshot=? WHERE agent=? AND created=?', [
      jsonEncode(snapshot),
      id,
      key,
    ]);
    d.execute('UPDATE notes SET remember=? WHERE agent=? AND origin=?', [
      enabled ? 1 : 0,
      id,
      key,
    ]);
    if (previous != null) {
      d.execute(
        'DELETE FROM notes WHERE agent=? AND origin=? AND note_id=? AND revision=?',
        [id, key, previous.id, previous.revision],
      );
      if (d.updatedRows != 1) throw StateError('Note changed');
    }
    if (replacement != null) {
      d.execute(
        '''INSERT INTO notes(agent,ordinal,content,created,note_id,revision,origin,remember)
        SELECT ?,COALESCE(MIN(ordinal),1)-1,?,?,?,?,?,? FROM notes WHERE agent=?''',
        [
          id,
          replacement.text,
          replacement.created.toUtc().toIso8601String(),
          replacement.id,
          replacement.revision,
          key,
          enabled ? 1 : 0,
          id,
        ],
      );
    }
    ReportStore.setFeedback(d, id, key, feedback);
  });

  Future<void> setFeedback(
    String id,
    ResearchReport report,
    ReportFeedback? feedback,
  ) => db.run((d) => ReportStore.setFeedback(d, id, report.key, feedback));

  Future<Map<String, String>> reportIndex(String id) => db.run(
    (d) => {
      for (final row in d.select(
        "SELECT fingerprint,result FROM model_cache WHERE agent=? AND fingerprint GLOB 'report:*'",
        [id],
      ))
        row['fingerprint'] as String: row['result'] as String,
    },
  );

  Future<void> indexSelection(String id, String key, ResearchReport? report) =>
      db.run((d) => _ReportCache.store(d, id, key, report));

  Future<void> report(
    String id,
    ResearchReport report,
    bool remove, {
    String? cacheKey,
  }) => db.run((d) {
    if (remove) {
      final key = [id, report.key];
      d.execute('DELETE FROM notes WHERE agent=? AND origin=?', key);
      d.execute('DELETE FROM reports WHERE agent=? AND created=?', key);
      d.execute(
        "DELETE FROM model_cache WHERE agent=? AND fingerprint GLOB 'report:*' AND result=?",
        [id, report.key.toString()],
      );
    } else {
      ReportStore.insert(d, id, report);
      if (cacheKey != null) {
        _ReportCache.store(d, id, cacheKey, report);
      }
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

  Future<
    ({
      Set<String> stories,
      int updates,
      int added,
      List<PublicEvidence> accepted,
    })
  >
  ingest(
    ResearchAgent agent,
    String origin,
    List<PublicEvidence> batch,
    Map<String, String> bodies,
    int now, {
    FeedSource? scheduledFeed,
    String? feedKey,
    Map<String, String> guids = const {},
    bool manual = false,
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
        'SELECT MAX(checked) AS checked FROM checkpoints WHERE origin=? AND agent=?',
        [origin, id],
      ).single;
      if ((checkpoint['checked'] ?? 0) >= now) {
        throw const _SubscriptionChanged();
      }
    }
    final first = d.select(
      'SELECT 1 FROM checkpoints WHERE agent=? AND origin=?',
      [id, origin],
    ).isEmpty;
    // A statistical period may close weeks before its initial release.
    final lastPeriod =
        !first &&
            batch.isNotEmpty &&
            (OfficialData.observation(batch.first.source) ||
                MarketData.observation(batch.first.source))
        ? d.select(
                'SELECT MAX(published) AS period FROM evidence WHERE agent=? AND origin=? AND latest=1',
                [id, origin],
              ).single['period']
              as int?
        : null;
    final accepted = <PublicEvidence>[];
    final stories = <String>{};
    var updates = 0;
    var added = 0;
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
      if (old == null) added++;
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
          (old != null ||
              (lastPeriod != null
                  ? published > lastPeriod
                  : now - published <
                        const Duration(days: 1).inMilliseconds))) {
        updates++;
        if (agent.plan.alerts) {
          final url = ResearchPlan.canonicalFeedUrl(e.source.toString());
          stories.add(researchId(jsonEncode([url, e.fact, body])));
        }
      }
    }
    d.execute(
      '''INSERT INTO checkpoints(agent,origin,checked,attempted,manual_at,batch,unread_at,feed_key,publisher_ids)
      VALUES(?,?,?,?,?,?,?,?,?) ON CONFLICT(agent,origin) DO UPDATE SET
      feed_key=excluded.feed_key,publisher_ids=excluded.publisher_ids,batch=excluded.batch,checked=excluded.checked, attempted=excluded.attempted,
      unread_at=COALESCE(excluded.unread_at,checkpoints.unread_at),
      manual_at=COALESCE(excluded.manual_at,checkpoints.manual_at)''',
      [
        id,
        origin,
        now,
        now,
        manual ? now : null,
        jsonEncode([for (final e in accepted) e.id]),
        updates > 0 ? now : null,
        feedKey,
        jsonEncode({for (final e in accepted) e.id: ?guids[e.id]}),
      ],
    );
    return (
      stories: stories,
      updates: updates,
      added: added,
      accepted: accepted,
    );
  });

  // BEGIN IMMEDIATE serializes foreground and background engines. Store
  // only content hashes, never headlines, in the device-wide cooldown.
  Future<({int previous, Set<String> stories})?> reserveAlert(
    int now,
    Set<String> candidates,
  ) => db.run((d) {
    final previous =
        d
                .select(
                  "SELECT COALESCE((SELECT sent FROM feed_alerts WHERE digest=''),MAX(alert),0) AS last FROM checkpoints",
                )
                .single['last']
            as int;
    if (now - previous < const Duration(hours: 8).inMilliseconds) return null;
    d.execute("DELETE FROM feed_alerts WHERE digest<>'' AND sent<=?", [
      now - const Duration(days: 1).inMilliseconds,
    ]);
    final seen = {
      for (final row in d.select("SELECT digest FROM feed_alerts"))
        row['digest'] as String,
    };
    final stories = candidates.difference(seen);
    if (stories.isEmpty) return null;
    final insert = d.prepare(
      'INSERT OR REPLACE INTO feed_alerts(digest,sent) VALUES(?,?)',
    );
    try {
      insert.execute(['', now]);
      for (final key in stories) {
        insert.execute([key, now]);
      }
    } finally {
      insert.close();
    }
    return (previous: previous, stories: stories);
  });

  Future<void> releaseAlert(int reserved, int previous) => db.run((d) {
    d.execute("UPDATE feed_alerts SET sent=? WHERE digest='' AND sent=?", [
      previous,
      reserved,
    ]);
    d.execute("DELETE FROM feed_alerts WHERE digest<>'' AND sent=?", [
      reserved,
    ]);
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

  Future<bool> current(
    String id,
    List<PublicEvidence> packet, {
    bool ignoreMissing = false,
  }) => db.run((d) {
    // Avoid reading article bodies or issuing one SQL statement per headline.
    const size = 250;
    for (var start = 0; start < packet.length; start += size) {
      final chunk = packet.sublist(
        start,
        (start + size).clamp(0, packet.length),
      );
      final ids = chunk.map((e) => e.id).toSet();
      final placeholders = List.filled(ids.length, '?').join(',');
      final rows = d.select(
        'SELECT event,version,branch,published,link,headline FROM evidence WHERE agent=? AND latest=1 AND event IN ($placeholders)',
        [id, ...ids],
      );
      final latest = {for (final row in rows) row['event']: _evidence(row)};
      for (final event in chunk) {
        final row = latest[event.id];
        if (row == null) {
          if (ignoreMissing) continue;
          return false;
        }
        if (row.version != event.version ||
            row.fact != event.fact ||
            row.source != event.source ||
            row.branch != event.branch ||
            row.publishedAt.millisecondsSinceEpoch !=
                event.publishedAt.millisecondsSinceEpoch) {
          return false;
        }
      }
    }
    return true;
  });

  Future<void> stopSharing(String id) => db.run((d) {
    d.execute('UPDATE notes SET remember=0 WHERE agent=? AND remember=1', [id]);
    // Retain saved evaluations but revoke their use in future prompts.
    d.execute(
      'UPDATE report_feedback SET profile=NULL WHERE agent=? AND profile IS NOT NULL',
      [id],
    );
  });

  Future<void> clear(String id) => db.run((d) {
    for (final t in [
      'evidence',
      'watches',
      'checkpoints',
      'model_cache',
      'report_jobs',
    ]) {
      d.execute('DELETE FROM $t WHERE agent=?', [id]);
    }
    ArticleFiles.prune(d);
  });

  // Compare observation times, not publication times or selected citations.
  // A late arrival and a correction each count once per candidate story.
  Future<({int added, int corrected})> updatedCandidates(
    String agent,
    List<PublicEvidence> items,
    DateTime since,
  ) {
    final ids = jsonEncode(items.map((e) => e.id).toSet().toList());
    final cutoff = since.millisecondsSinceEpoch;
    return db.run((d) {
      final row = d
          .select(
            '''
        SELECT count(*) AS total, count(*) FILTER (WHERE corrected=1 AND EXISTS (
          SELECT 1 FROM evidence old WHERE old.agent=e.agent AND old.event=e.event AND old.observed<=?
        )) AS revisions FROM evidence e
        WHERE agent=? AND latest=1 AND observed>? AND event IN (SELECT value FROM json_each(?))
      ''',
            [cutoff, agent, cutoff, ids],
          )
          .single;
      final corrected = row['revisions'] as int;
      return (added: (row['total'] as int) - corrected, corrected: corrected);
    });
  }

  Future<MemoryReview> review(
    ResearchAgent agent, {
    String query = '',
    int days = ResearchLimits.defaultTrendDays,
    int limit = 40,
    ReportLinkFilter filterBy = ReportLinkFilter.all,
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
    const linked =
        "EXISTS (SELECT 1 FROM report_evidence AS re WHERE re.agent=evidence.agent AND re.event=evidence.event AND re.claim_indices <> '[]')";
    final counts = d
        .select(
          'SELECT count(*) n, coalesce(sum(corrected),0) c, count(*) FILTER (WHERE $linked) linked FROM evidence WHERE $where$span',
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
    final linkClause = switch (filterBy) {
      ReportLinkFilter.all => '',
      ReportLinkFilter.linked => ' AND $linked',
      ReportLinkFilter.unlinked => ' AND NOT ($linked)',
    };
    List<MemoryEntry> page(String clause, int size) => [
      for (final r in d.select(
        'SELECT * FROM evidence WHERE $where$span$clause ORDER BY published DESC,seq DESC LIMIT ?',
        [...active, size],
      ))
        _entry(r),
    ];
    final entries = page(linkClause, limit);
    // Browsing filters and pagination must not alter the model's evidence.
    // Rank within each source and time slice, then alternate sources.
    // Only fetch bodies for the timeline page, not the full archive.
    final cap = agent.trendCount;
    List<PublicEvidence> sample(String predicate, List<Object?> args) {
      final width =
          Duration(days: days == 0 ? 30 : days).inMilliseconds ~/
          (days == 0 ? 1 : 12);
      final rows = d.select(
        '''
        WITH slices AS (
          SELECT seq,origin,published,row_number() OVER (
            PARTITION BY origin, published / ? ORDER BY published DESC,seq DESC
          ) AS position FROM evidence WHERE $predicate
        ), ranked AS (
          SELECT seq,published,row_number() OVER (
            PARTITION BY origin ORDER BY position,published DESC,seq DESC
          ) AS priority FROM slices
        )
        SELECT e.event,e.version,e.branch,e.published,e.link,e.headline
        FROM ranked r JOIN evidence e ON e.seq=r.seq
        ORDER BY r.priority,r.published DESC,r.seq DESC LIMIT ?
      ''',
        [width, ...args, cap],
      );
      return [for (final row in rows) _evidence(row)];
    }

    final candidates = sample('$where$span', active);
    final past = previous == 0 ? <PublicEvidence>[] : sample(prior, earlier);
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
    final last =
        d.select(
              "SELECT created FROM reports WHERE agent=? AND topic=? AND json_extract(snapshot,'\$.review.days')=? ORDER BY created DESC LIMIT 1",
              [agent.id, query.toLowerCase(), days],
            ).firstOrNull?['created']
            as int?;
    final recalled = <PublicEvidence>[
      if (last != null)
        for (final r in d.select(
          '''
          SELECT latest.* FROM (SELECT * FROM evidence WHERE $where
            ${days == 0 ? '' : 'AND published>=?'}) AS latest
          JOIN report_evidence AS re ON latest.agent=re.agent AND latest.event=re.event
          WHERE re.created=? AND re.claim_indices <> '[]' ORDER BY re.ordinal LIMIT 2
        ''',
          [...params, if (days != 0) start.millisecondsSinceEpoch, last],
        ))
          _entry(r).event,
    ];
    final packet = <String, PublicEvidence>{};
    for (final e in [
      ...recalled,
      for (var i = 0; i < cap; i++) ...[
        if (i < candidates.length) candidates[i],
        if (i < past.length) past[i],
      ],
    ]) {
      packet[e.id] = e;
      if (packet.length == cap) break;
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
                [...params, last ~/ 1000],
              ).single['n']
              as int;
    return MemoryReview(
      bins: bins,
      sinceReport: since,
      entries: entries,
      current: counts['n'],
      linked: counts['linked'],
      previous: previous,
      revisions: counts['c'],
      cursor: cursor,
      tracking: tracking,
      packet: packet.values.toList()
        ..sort((a, b) {
          final time = b.publishedAt.compareTo(a.publishedAt);
          return time != 0 ? time : a.id.compareTo(b.id);
        }),
      sources: sources,
      days: days,
      boundary: boundary,
    );
  });
}
