import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' show Database;

import '../ai/storage/research_store.dart';
import '../ai/storage/research_database.dart';
import '../ai/research/research_desk.dart';
import 'serde/replicated_document.dart';
import 'serde/replicated_file_store.dart';
import 'serde/storage_transaction.dart';

abstract final class ResearchSync {
  static Future<Map<String, dynamic>> export() async {
    final codec = await ResearchTransfer.create();
    return ResearchTransfer.database.run(codec.snapshot);
  }

  // Validate against the same schema before touching either live store.
  static Future<void> validate(Map<String, dynamic> records) async {
    final codec = await ResearchTransfer.create();
    await Isolate.run(
      () => ResearchDatabase.validateImport(
        (db) => codec.restore(db, records, cloud: false),
      ),
    );
  }

  static Future<File> _pending() async => File(
    '${(await getApplicationDocumentsDirectory()).path}/${ResearchTransfer.pendingFile}',
  );

  // The ledger transaction journals this file. A crash before commit removes
  // the intent; after commit it is replayable until SQLite has committed.
  static Future<void> stage(Map<String, dynamic> data) async {
    if (!StorageTransaction.importing) {
      throw StateError('Import outside transaction');
    }
    await (await _pending()).writeAsString(jsonEncode(data), flush: true);
  }

  static Future<void> finishImport() async {
    final file = await _pending();
    await StorageTransaction.guard(file.parent.path, () async {
      if (!await file.exists()) return;
      final records =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final codec = await ResearchTransfer.create();
      await ResearchTransfer.database.run(
        (db) => codec.restore(db, records, cloud: false),
      );
      await file.delete();
      await ResearchDesk.shared.reloadTransferred();
    });
  }

  static Map<String, String> _hashes(Map<String, dynamic> records) => {
    for (final e in records.entries) e.key: storageFingerprint(e.value),
  };
  static void _install(Database db) => db.execute(
    'CREATE TABLE IF NOT EXISTS sync_base (id TEXT PRIMARY KEY, digest TEXT NOT NULL)',
  );

  /// Publish only changes relative to the last snapshot installed on this
  /// device. In particular a fresh device must never delete remote records.
  static Future<bool> reconcile(
    ResearchDatabase database,
    ReplicatedFileStore store,
    ResearchTransfer codec,
  ) async {
    final local = await database.run((db) {
      _install(db);
      final records = codec.snapshot(db);
      final previous = {
        for (final r in db.select('SELECT * FROM sync_base'))
          r['id'] as String: r['digest'] as String,
      };
      return (records: records, previous: previous, hashes: _hashes(records));
    });
    final dirty = !mapEquals(local.hashes, local.previous);
    final merged = !dirty
        ? await store.read()
        : await store.update((base) {
            // A just-seeded device has no authority to restore deleted defaults
            // or overwrite an edited agent on the first download.
            final firstDownload =
                local.previous.isEmpty && base['initialized'] == true;
            bool untouchedPreset(String id, Object? value) {
              if (!firstDownload ||
                  !id.startsWith('agent/') ||
                  value is! Map ||
                  value['template'] == null) {
                return false;
              }
              final delta = value['data'] as Map;
              return delta.isEmpty &&
                  !local.records.keys.any(
                    (k) =>
                        k.startsWith('report/${id.substring(6)}/') ||
                        k.startsWith('watch/${id.substring(6)}/'),
                  );
            }

            return {
              for (final e in base.entries)
                if (!local.previous.containsKey(e.key) ||
                    local.records.containsKey(e.key))
                  e.key: e.value,
              for (final e in local.records.entries)
                if (local.hashes[e.key] != local.previous[e.key] &&
                    !untouchedPreset(e.key, e.value))
                  e.key: e.value,
            };
          });
    final remote = Map<String, dynamic>.from(merged.visible);
    return database.run((db) {
      final remoteHashes = _hashes(remote);
      final changed = !mapEquals(remoteHashes, local.hashes);
      if (!dirty && !changed) return false;
      if (!mapEquals(_hashes(codec.snapshot(db)), local.hashes)) {
        throw StateError('Research changed during sync');
      }

      if (changed) codec.restore(db, remote, cloud: true);
      db.execute('DELETE FROM sync_base');
      final insert = db.prepare('INSERT INTO sync_base VALUES(?,?)');
      try {
        for (final e in remoteHashes.entries) {
          insert.execute([e.key, e.value]);
        }
      } finally {
        insert.close();
      }
      return changed;
    }, notify: false);
  }
}
