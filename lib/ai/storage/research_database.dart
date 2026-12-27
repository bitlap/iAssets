import 'dart:io';
import 'dart:isolate';

import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

/// Serialized operations from the shared Flutter engine. Each transaction runs
/// off the UI isolate and releases the protected file when finished.
class ResearchDatabase {
  const ResearchDatabase(this.directory);
  final Directory? directory;
  static Future<void> _tail = Future.value();

  Future<T> run<T>(T Function(Database) action) {
    final task = _tail.then((_) async {
      final root = directory ?? await getApplicationSupportDirectory();
      return _run('${root.path}/explore', action);
    });
    _tail = task.then<void>((_) {}, onError: (Object _) {});
    return task;
  }

  static Future<T> _run<T>(
    String path,
    T Function(Database) action,
  ) => Isolate.run(() {
    Directory(path).createSync(recursive: true);
    final db = sqlite3.open('$path/research.sqlite');
    try {
      db.execute('PRAGMA busy_timeout = 4000');
      db.execute('PRAGMA foreign_keys = ON');
      db.execute('BEGIN IMMEDIATE');
      final version = db.userVersion;
      if (version == 0) {
        db.execute(_schema);
        db.userVersion = 3;
      } else if (version == 1) {
        db.execute("ALTER TABLE notes ADD COLUMN note_id TEXT");
        db.execute(
          "ALTER TABLE notes ADD COLUMN revision INTEGER NOT NULL DEFAULT 1",
        );
        db.execute("UPDATE notes SET note_id=lower(hex(randomblob(16)))");
        db.userVersion = 2;
      }
      if (db.userVersion == 2) {
        db.execute("ALTER TABLE notes ADD COLUMN origin INTEGER");
        db.execute(
          "ALTER TABLE notes ADD COLUMN remember INTEGER NOT NULL DEFAULT 0",
        );
        db.userVersion = 3;
      } else if (db.userVersion != 3) {
        throw const FormatException('Unsupported research database');
      }
      db.execute(
        'CREATE TABLE IF NOT EXISTS feed_library (id TEXT PRIMARY KEY,branch TEXT,address TEXT,purpose TEXT,UNIQUE(branch,address))',
      );
      db.execute(
        'CREATE TABLE IF NOT EXISTS model_library (profile TEXT PRIMARY KEY)',
      );
      db.execute('''
        CREATE TABLE IF NOT EXISTS model_tokens (
          agent TEXT NOT NULL REFERENCES model_usage(agent) ON DELETE CASCADE,
          day INTEGER NOT NULL, input INTEGER NOT NULL, output INTEGER NOT NULL,
          reported INTEGER NOT NULL, PRIMARY KEY(agent,day))
      ''');
      final result = action(db);
      db.execute('COMMIT');
      return result;
    } finally {
      db.close();
    }
  });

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
  }

  static void forgetSource(Database db, String id, String origin) {
    db.execute('DELETE FROM model_cache WHERE agent=?', [id]);
    for (final table in ['evidence', 'checkpoints']) {
      db.execute('DELETE FROM $table WHERE agent=? AND origin=?', [id, origin]);
    }
  }
}

const _schema = '''
CREATE TABLE model_usage (agent TEXT PRIMARY KEY, mode TEXT NOT NULL DEFAULT 'unlimited', cap INTEGER NOT NULL DEFAULT 0, day INTEGER NOT NULL DEFAULT 0, today INTEGER NOT NULL DEFAULT 0, total INTEGER NOT NULL DEFAULT 0);
CREATE TABLE model_cache (agent TEXT NOT NULL, fingerprint TEXT NOT NULL, created INTEGER NOT NULL, result TEXT NOT NULL, PRIMARY KEY(agent,fingerprint));
CREATE INDEX model_expiry ON model_cache(agent,created DESC);
CREATE TABLE settings (key TEXT PRIMARY KEY);
CREATE TABLE researchers (agent TEXT PRIMARY KEY, ordinal INTEGER NOT NULL, preferences TEXT NOT NULL);
CREATE TABLE feeds (agent TEXT REFERENCES researchers ON DELETE CASCADE, ordinal INTEGER, branch TEXT, address TEXT, purpose TEXT, PRIMARY KEY(agent,ordinal));
CREATE TABLE notes (agent TEXT REFERENCES researchers ON DELETE CASCADE, ordinal INTEGER, content TEXT, created TEXT, note_id TEXT NOT NULL, revision INTEGER NOT NULL, origin INTEGER, remember INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(agent,ordinal));
CREATE TABLE checkpoints (agent TEXT, origin TEXT, checked INTEGER, attempted INTEGER, alert INTEGER, PRIMARY KEY(agent,origin));
CREATE TABLE reports (agent TEXT, created INTEGER, snapshot TEXT, topic TEXT, PRIMARY KEY(agent,created));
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
