import 'dart:io';
import 'dart:isolate';

import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'article_files.dart';

/// Serialized operations from the shared Flutter engine. Each transaction runs
/// off the UI isolate and releases the protected file when finished.
class ResearchDatabase {
  const ResearchDatabase(this.directory);
  final Directory? directory;
  static Future<void> _tail = Future.value();

  static void Function()? onWrite;
  Future<T> run<T>(T Function(Database) action, {bool notify = true}) {
    final task = _tail.then((_) async {
      final root = directory ?? await getApplicationSupportDirectory();
      final result = await _run<T>('${root.path}/explore/v4', action);
      if (notify && result.$2 && directory == null) onWrite?.call();
      return result.$1;
    });
    _tail = task.then<void>((_) {}, onError: (Object _) {});
    return task;
  }

  static Future<(T, bool)> _run<T>(
    String path,
    T Function(Database) action,
  ) => Isolate.run(() {
    Directory(path).createSync(recursive: true);
    final db = sqlite3.open('$path/research.sqlite');
    try {
      db.execute('PRAGMA busy_timeout = 4000');
      db.execute('PRAGMA foreign_keys = ON');
      db.execute('BEGIN IMMEDIATE');
      if (db.userVersion == 0) {
        db.execute(_schema);
        db.userVersion = 4;
      } else if (db.userVersion != 4) {
        throw const FormatException('Unsupported research database');
      }
      if (db
          .select(
            "SELECT 1 FROM pragma_table_info('checkpoints') WHERE name='manual_at'",
          )
          .isEmpty) {
        db.execute('ALTER TABLE checkpoints ADD COLUMN manual_at INTEGER');
      }
      db.execute(
        'CREATE INDEX IF NOT EXISTS feed_recent ON evidence(agent,origin,latest,published DESC,event)',
      );
      // Additive to v4. Keep all local history and keychain identities.
      db.execute('''CREATE TABLE IF NOT EXISTS report_jobs(
            agent TEXT REFERENCES researchers(agent) ON DELETE CASCADE,
            kind TEXT, scope TEXT, slot INTEGER, digest TEXT,
            PRIMARY KEY(agent,kind,scope))''');
      db.execute(
        '''CREATE TABLE IF NOT EXISTS economic_alerts(
          id INTEGER PRIMARY KEY CHECK(id=1), minutes INTEGER NOT NULL, events TEXT NOT NULL)''',
      );
      db.execute(
        '''CREATE TABLE IF NOT EXISTS economic_calendar(
          id INTEGER PRIMARY KEY CHECK(id=1), checked INTEGER, attempted INTEGER NOT NULL, payload TEXT)''',
      );
      db.execute(
        '''CREATE TABLE IF NOT EXISTS bls_batch(
          id INTEGER PRIMARY KEY CHECK(id=1), expires INTEGER NOT NULL, payload TEXT)''',
      );
      db.execute(
        '''CREATE TABLE IF NOT EXISTS feed_throttle(
            host TEXT PRIMARY KEY, next_start INTEGER NOT NULL DEFAULT 0,
            retry INTEGER NOT NULL DEFAULT 0, status INTEGER, strikes INTEGER NOT NULL DEFAULT 0)''',
      );
      if (db
          .select(
            "SELECT 1 FROM pragma_table_info('checkpoints') WHERE name='batch'",
          )
          .isEmpty) {
        db.execute('ALTER TABLE checkpoints ADD COLUMN batch TEXT');
      }
      if (db
          .select(
            "SELECT 1 FROM pragma_table_info('checkpoints') WHERE name='unread_at'",
          )
          .isEmpty) {
        db.execute('ALTER TABLE checkpoints ADD COLUMN unread_at INTEGER');
      }
      if (db
          .select(
            "SELECT 1 FROM pragma_table_info('checkpoints') WHERE name='feed_key'",
          )
          .isEmpty) {
        db.execute('ALTER TABLE checkpoints ADD COLUMN feed_key TEXT');
        db.execute('ALTER TABLE checkpoints ADD COLUMN publisher_ids TEXT');
        db.execute('DROP INDEX IF EXISTS shared_feed_time');
      }
      db.execute(
        'CREATE INDEX IF NOT EXISTS feed_url_time ON checkpoints(feed_key,checked DESC)',
      );
      db.execute(
        'CREATE TABLE IF NOT EXISTS feed_alerts(digest TEXT PRIMARY KEY,sent INTEGER NOT NULL)',
      );
      db.execute(
        'CREATE TABLE IF NOT EXISTS headline_translations(digest TEXT PRIMARY KEY, title TEXT NOT NULL)',
      );
      ArticleFiles.install(db);
      int changes() =>
          db.select("SELECT total_changes() AS n").single["n"] as int;
      final before = changes();
      final result = action(db);
      db.execute('COMMIT');
      return (result, changes() != before);
    } finally {
      db.close();
    }
  });

  static void validateImport(void Function(Database) action) {
    final db = sqlite3.openInMemory();
    try {
      db.execute('PRAGMA foreign_keys = ON');
      db.execute(_schema);
      action(db);
    } finally {
      db.close();
    }
  }

  static void remove(Database db, String id) {
    for (final table in [
      'evidence',
      'checkpoints',
      'watches',
      'reports',
      'model_usage',
      'model_cache',
      'researchers',
    ]) {
      db.execute('DELETE FROM $table WHERE agent=?', [id]);
    }
    ArticleFiles.prune(db);
  }

  static void forgetSource(Database db, String id, String origin) {
    db.execute(
      "DELETE FROM model_cache WHERE agent=? AND (fingerprint NOT GLOB 'report:source:*' OR fingerprint GLOB ?)",
      [id, 'report:source:$origin:*'],
    );
    for (final table in ['evidence', 'checkpoints']) {
      db.execute('DELETE FROM $table WHERE agent=? AND origin=?', [id, origin]);
    }
    ArticleFiles.prune(db);
  }
}

const _schema = '''
CREATE TABLE model_usage (agent TEXT PRIMARY KEY, mode TEXT NOT NULL DEFAULT 'unlimited', cap INTEGER NOT NULL DEFAULT 0, day INTEGER NOT NULL DEFAULT 0, today INTEGER NOT NULL DEFAULT 0, total INTEGER NOT NULL DEFAULT 0);
CREATE TABLE model_cache (agent TEXT NOT NULL, fingerprint TEXT NOT NULL, created INTEGER NOT NULL, result TEXT NOT NULL, PRIMARY KEY(agent,fingerprint));
CREATE INDEX model_expiry ON model_cache(agent,created DESC);
CREATE TABLE feed_library (id TEXT PRIMARY KEY,branch TEXT,address TEXT,purpose TEXT,UNIQUE(branch,address));
CREATE TABLE model_library (profile TEXT PRIMARY KEY);
CREATE TABLE model_tokens (
  agent TEXT NOT NULL REFERENCES model_usage(agent) ON DELETE CASCADE,
  day INTEGER NOT NULL, input INTEGER NOT NULL, output INTEGER NOT NULL,
  reported INTEGER NOT NULL, PRIMARY KEY(agent,day));
CREATE TABLE settings (key TEXT PRIMARY KEY);
CREATE TABLE researchers (agent TEXT PRIMARY KEY, ordinal INTEGER NOT NULL, preferences TEXT NOT NULL);
CREATE TABLE agent_stocks (
  agent TEXT NOT NULL REFERENCES researchers(agent) ON DELETE CASCADE,
  ordinal INTEGER NOT NULL, id TEXT NOT NULL, code TEXT NOT NULL,
  name TEXT NOT NULL, alias TEXT NOT NULL,
  PRIMARY KEY(agent,ordinal), UNIQUE(agent,id));
CREATE TABLE feeds (agent TEXT REFERENCES researchers ON DELETE CASCADE, ordinal INTEGER, branch TEXT, address TEXT, purpose TEXT, PRIMARY KEY(agent,ordinal));
CREATE TABLE notes (agent TEXT REFERENCES researchers ON DELETE CASCADE, ordinal INTEGER, content TEXT, created TEXT, note_id TEXT NOT NULL, revision INTEGER NOT NULL, origin INTEGER, remember INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(agent,ordinal));
CREATE TABLE checkpoints (agent TEXT, origin TEXT, checked INTEGER, attempted INTEGER, alert INTEGER, PRIMARY KEY(agent,origin));
CREATE TABLE reports (
  agent TEXT NOT NULL, created INTEGER NOT NULL, snapshot TEXT NOT NULL, topic TEXT,
  PRIMARY KEY(agent,created));
CREATE INDEX reports_by_topic ON reports(agent,topic,created DESC);
CREATE TABLE report_prompts (
  agent TEXT NOT NULL, created INTEGER NOT NULL, role TEXT NOT NULL, task TEXT NOT NULL,
  PRIMARY KEY(agent,created),
  FOREIGN KEY(agent,created) REFERENCES reports ON DELETE CASCADE);
CREATE TABLE report_feedback (
  agent TEXT NOT NULL, created INTEGER NOT NULL, rating INTEGER NOT NULL CHECK(rating BETWEEN 0 AND 5),
  comment TEXT NOT NULL, updated INTEGER NOT NULL, profile TEXT,
  PRIMARY KEY(agent,created),
  FOREIGN KEY(agent,created) REFERENCES reports ON DELETE CASCADE);
-- Keep original evidence even after a feed is unlinked or its archive cleared.
CREATE TABLE report_evidence (
  agent TEXT NOT NULL, created INTEGER NOT NULL, ordinal INTEGER NOT NULL,
  event TEXT NOT NULL, version INTEGER NOT NULL, branch TEXT NOT NULL,
  published INTEGER NOT NULL, link TEXT NOT NULL, headline TEXT NOT NULL,
  claim_indices TEXT NOT NULL,
  PRIMARY KEY(agent,created,ordinal),
  FOREIGN KEY(agent,created) REFERENCES reports ON DELETE CASCADE);
CREATE INDEX report_citations ON report_evidence(agent,event,created)
  WHERE claim_indices <> '[]';
CREATE TABLE report_relations (
  agent TEXT NOT NULL, created INTEGER NOT NULL, ordinal INTEGER NOT NULL, source_created INTEGER NOT NULL,
  PRIMARY KEY(agent,created,ordinal), UNIQUE(agent,created,source_created),
  CHECK(created <> source_created),
  FOREIGN KEY(agent,created) REFERENCES reports ON DELETE CASCADE,
  FOREIGN KEY(agent,source_created) REFERENCES reports ON DELETE CASCADE);
CREATE INDEX reports_by_source ON report_relations(agent,source_created);
CREATE TABLE watches (agent TEXT, term TEXT COLLATE NOCASE, reviewed INTEGER, PRIMARY KEY(agent,term));
CREATE TABLE evidence (
  seq INTEGER PRIMARY KEY AUTOINCREMENT,agent TEXT NOT NULL,origin TEXT NOT NULL,
  event TEXT NOT NULL,version INTEGER NOT NULL,branch TEXT NOT NULL,
  published INTEGER NOT NULL,observed INTEGER NOT NULL,link TEXT NOT NULL,
  headline TEXT NOT NULL,body TEXT NOT NULL,latest INTEGER NOT NULL,corrected INTEGER NOT NULL
);
CREATE UNIQUE INDEX current_evidence ON evidence(agent,event) WHERE latest=1;
CREATE INDEX timeline ON evidence(agent,latest,published DESC);
CREATE INDEX history ON evidence(agent,event,seq DESC);
CREATE VIRTUAL TABLE search_index USING fts5(headline,body,content='evidence',content_rowid='seq');
CREATE TRIGGER insert_evidence AFTER INSERT ON evidence BEGIN
  INSERT INTO search_index(rowid,headline,body) VALUES(new.seq,new.headline,new.body);
END;
CREATE TRIGGER delete_evidence AFTER DELETE ON evidence BEGIN
  INSERT INTO search_index(search_index,rowid,headline,body) VALUES('delete',old.seq,old.headline,old.body);
END;
''';
