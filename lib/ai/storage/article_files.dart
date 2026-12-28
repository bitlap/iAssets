import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// Runs in the database worker, under the same writer lock as the index.
abstract final class ArticleFiles {
  static const limit = 16 * 1024 * 1024;
  static void install(Database db) {
    db.execute('''
      CREATE TABLE IF NOT EXISTS article_cache(
        key TEXT PRIMARY KEY, kind TEXT, bytes INTEGER NOT NULL DEFAULT 0,
        touched INTEGER NOT NULL, retry INTEGER NOT NULL DEFAULT 0);
      CREATE TABLE IF NOT EXISTS article_refs(
        seq INTEGER REFERENCES evidence(seq) ON DELETE CASCADE,
        key TEXT REFERENCES article_cache(key) ON DELETE CASCADE,
        PRIMARY KEY(seq,key));
      CREATE INDEX IF NOT EXISTS article_ref_key ON article_refs(key);
    ''');
  }

  static Directory directory(Database db) => Directory(
    '${File(db.select("PRAGMA database_list").first["file"]).parent.path}/articles',
  );

  static File file(Directory root, String key) {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(key)) throw const FormatException();
    return File('${root.path}/$key');
  }

  static void prune(Database db) {
    final root = directory(db);
    int total = 0, count = 0;
    for (final row in db.select('''SELECT key,bytes,EXISTS(
        SELECT 1 FROM article_refs r WHERE r.key=c.key) AS used
        FROM article_cache c ORDER BY touched DESC,rowid DESC''')) {
      if (row['used'] == 1 &&
          ++count <= 2048 &&
          (total += row['bytes'] as int) <= limit) {
        continue;
      }
      final key = row['key'] as String;
      final path = file(root, key);
      if (path.existsSync()) path.deleteSync();
      db.execute('DELETE FROM article_cache WHERE key=?', [key]);
    }
  }
}
