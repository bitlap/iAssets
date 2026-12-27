import 'dart:convert';

import 'package:sqlite3/sqlite3.dart' show Database;

import '../core/research_agent.dart';
import '../research/research_journal.dart';

/// All operations run inside the caller's ResearchDatabase transaction.
abstract final class ReportStore {
  static void insert(Database db, String agent, ResearchReport report) {
    final key = [agent, report.key];
    final core = {
      ...report.metadata,
      'claims': [for (final claim in report.claims) claim.text],
    };
    db.execute('INSERT INTO reports VALUES(?,?,?,?)', [
      ...key,
      jsonEncode(core),
      report.topic,
    ]);
    if (report.prompts case final prompts?) {
      db.execute('INSERT INTO report_prompts VALUES(?,?,?,?)', [
        ...key,
        prompts.role,
        prompts.task,
      ]);
    }
    if (report.feedback case final feedback?) {
      setFeedback(db, agent, report.key, feedback);
    }
    final indices = <String, List<int>>{};
    for (final (i, claim) in report.claims.indexed) {
      for (final id in claim.evidenceIds) {
        (indices[id] ??= []).add(i);
      }
    }
    if (!report.events.map((e) => e.id).toSet().containsAll(indices.keys)) {
      throw const FormatException('Report cites missing evidence');
    }
    final evidence = db.prepare(
      'INSERT INTO report_evidence VALUES(?,?,?,?,?,?,?,?,?,?)',
    );
    try {
      for (final (i, e) in report.events.indexed) {
        evidence.execute([
          ...key,
          i,
          e.id,
          e.version,
          e.branch.name,
          e.publishedAt.millisecondsSinceEpoch,
          e.source.toString(),
          e.fact,
          jsonEncode(indices[e.id] ?? const <int>[]),
        ]);
      }
    } finally {
      evidence.close();
    }
    for (final (i, source) in report.sourceReportKeys.indexed) {
      if (!report.isCombined) {
        throw const FormatException('Expected combined report');
      }
      db.execute(
        """
        INSERT INTO report_relations
        SELECT agent, ?, ?, created FROM reports WHERE agent=? AND created=?
        AND json_extract(snapshot,'\$.sourceId') IS NOT NULL
        AND json_extract(snapshot,'\$.review') IS NULL
      """,
        [report.key, i, agent, source],
      );
      if (db.updatedRows != 1) throw StateError('Source report not found');
    }
  }

  static void setFeedback(
    Database db,
    String agent,
    int created,
    ReportFeedback? value,
  ) {
    if (value == null) {
      if (db.select('SELECT 1 FROM reports WHERE agent=? AND created=?', [
        agent,
        created,
      ]).isEmpty) {
        throw StateError('Report not found');
      }
      db.execute('DELETE FROM report_feedback WHERE agent=? AND created=?', [
        agent,
        created,
      ]);
      return;
    }
    db.execute(
      '''
      INSERT INTO report_feedback VALUES(?,?,?,?,?,?)
      ON CONFLICT(agent,created) DO UPDATE SET rating=excluded.rating,
        comment=excluded.comment, updated=excluded.updated, profile=excluded.profile
    ''',
      [
        agent,
        created,
        value.rating,
        value.comment,
        value.updated.microsecondsSinceEpoch,
        value.toJson()['profile'],
      ],
    );
  }

  /// Two ordered child scans plus one joined header scan, independent of report count.
  static void load(Database db, Map<String, Journal> journals) {
    final rows = <(String, int), Json>{};
    for (final r in db.select('''
      SELECT r.*,p.role,p.task,f.rating,f.comment,f.updated,f.profile
      FROM reports r LEFT JOIN report_prompts p USING(agent,created)
      LEFT JOIN report_feedback f USING(agent,created) ORDER BY r.created DESC
    ''')) {
      final core = jsonDecode(r['snapshot']) as Json;
      rows[(r['agent'], r['created'])] = {
        ...core,
        'time': r['created'],
        'topic': r['topic'],
        if (r['role'] != null)
          'prompts': {'role': r['role'], 'task': r['task']},
        if (r['rating'] != null)
          'feedback': {
            for (final k in ['rating', 'comment', 'updated', 'profile'])
              k: r[k],
          },
        'claims': [
          for (final text in core['claims']) {'text': text, 'ids': <String>[]},
        ],
        'events': <Json>[],
        'sourceReportKeys': <int>[],
      };
    }
    for (final r in db.select(
      'SELECT * FROM report_evidence ORDER BY agent,created,ordinal',
    )) {
      final data = rows[(r['agent'], r['created'])]!;
      data['events'].add(<String, dynamic>{
        'id': r['event'],
        'version': r['version'],
        'branch': r['branch'],
        'time': r['published'],
        'source': r['link'],
        'fact': r['headline'],
      });
      for (final index in jsonDecode(r['claim_indices'])) {
        data['claims'][index]['ids'].add(r['event']);
      }
    }
    for (final r in db.select(
      'SELECT * FROM report_relations ORDER BY agent,created,ordinal',
    )) {
      rows[(r['agent'], r['created'])]!['sourceReportKeys'].add(
        r['source_created'],
      );
    }
    for (final entry in rows.entries) {
      journals
          .putIfAbsent(entry.key.$1, Journal.new)
          .reports
          .add(ResearchReport.fromJson(entry.value));
    }
  }
}
