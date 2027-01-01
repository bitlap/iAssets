import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart' show Database;

import 'research_database.dart';
import 'report_store.dart';
import '../research/research_journal.dart';
import '../../services/serde/replicated_document.dart';
import 'research_credential.dart';
import '../models/model_calls.dart' show CallLimit;
import '../feeds/feed_source.dart';
import '../feeds/feed_catalog.dart';
import '../feeds/starter_agents.dart';
import '../feeds/company_agents.dart';
import '../feeds/company_sources.dart';
import '../../l10n/l10n.dart';

import '../core/research_agent.dart';
import '../core/research_plan.dart';
import '../core/research_presets.dart';

part 'research_transfer.dart';

abstract interface class ResearchStore {
  Future<void> deleteAgents(Set<String> ids);
  Future<bool> initialized();
  Future<List<ModelProfile>> loadModels();
  Future<bool> isModelReady(ModelProfile model);
  Future<FeedLibrary> loadLibrary(List<ResearchAgent> agents);
  Future<List<ResearchAgent>> load();
  Future<void> save(
    List<ResearchAgent> agents, {
    FeedLibrary? library,
    List<ModelProfile>? models,
    bool onlyIfNew = false,
  });
}

class SqliteResearchStore implements ResearchStore {
  const SqliteResearchStore({this.directory});
  final Directory? directory;
  @override
  Future<bool> initialized() => _db.run(
    (d) =>
        d.select("SELECT 1 FROM settings WHERE key='initialized'").isNotEmpty,
  );
  ResearchDatabase get _db => ResearchDatabase(directory);

  @override
  Future<bool> isModelReady(ModelProfile model) async =>
      model.remote && await ResearchCredential.forModel(model).ready(_db);

  @override
  Future<List<ModelProfile>> loadModels() => _db.run((db) {
    return [
      for (final r in db.select(
        'SELECT profile FROM model_library ORDER BY rowid',
      ))
        ModelProfile.fromJson(jsonDecode(r['profile'])),
    ];
  });

  static void _writeModels(Database db, List<ModelProfile> models) {
    db.execute('DELETE FROM model_library');
    for (final m in models) {
      if (!m.valid || m.service == ModelService.rules) {
        throw const FormatException('Invalid model');
      }
      db.execute('INSERT INTO model_library VALUES(?)', [
        jsonEncode(m.toJson()),
      ]);
    }
  }

  // Delete only confirmed IDs. Another window may have added agents since
  // the directory was opened. Do not rewrite its library or model settings.
  @override
  Future<void> deleteAgents(Set<String> ids) => _db.run((db) {
    for (final id in ids) {
      ResearchDatabase.remove(db, id);
    }
  });

  static const _starterVersion = 'library-starters-v2';

  static void _writeLibrary(Database db, FeedLibrary library) {
    db.execute('DELETE FROM feed_library');
    final insert = db.prepare('INSERT INTO feed_library VALUES(?,?,?,?)');
    try {
      for (final e in library.entries) {
        final f = e.value;
        insert.execute([e.key, f.branch.name, f.address, f.purpose]);
      }
    } finally {
      insert.close();
    }
    db.execute("INSERT OR IGNORE INTO settings VALUES('library'),(?)", [
      _starterVersion,
    ]);
  }

  @override
  Future<FeedLibrary> loadLibrary(List<ResearchAgent> agents) async {
    final starters = [
      for (final item in await CatalogFeed.load())
        if (item.starter) item.source,
    ];
    return _db.run((db) {
      final existing = db
          .select("SELECT 1 FROM settings WHERE key='library'")
          .isNotEmpty;
      final library = existing
          ? <String, FeedSpec>{
              for (final r in db.select(
                'SELECT * FROM feed_library ORDER BY rowid',
              ))
                r['id'] as String: (
                  branch: ResearchBranch.values.byName(r['branch']),
                  address: r['address'] as String,
                  purpose: r['purpose'] as String,
                ),
            }
          : initialLibrary(agents);
      if (db.select('SELECT 1 FROM settings WHERE key=?', [
        _starterVersion,
      ]).isNotEmpty) {
        return library;
      }

      // Only add new starters once. Keep custom IDs, edited URLs, and removals
      // from the previous eight-source starter set.
      final upgrading = db
          .select("SELECT 1 FROM settings WHERE key='library-starters-v1'")
          .isNotEmpty;
      final known = {
        for (final f in library.values)
          ResearchPlan.canonicalFeedUrl(f.address),
        if (existing)
          for (final f in initialLibrary([]).values)
            ResearchPlan.canonicalFeedUrl(f.address),
      };
      for (final f in starters) {
        if (upgrading && f.branch != ResearchBranch.economic) continue;
        if (known.add(ResearchPlan.canonicalFeedUrl(f.address))) {
          library.putIfAbsent(sourceKey(f), () => f);
        }
      }
      _writeLibrary(db, library);
      return library;
    });
  }

  @override
  Future<List<ResearchAgent>> load() =>
      _db.run(_readAgents).then(localizedAgents);

  static List<ResearchAgent> _readAgents(Database db) {
    return [
      for (final r in db.select('SELECT * FROM researchers ORDER BY ordinal'))
        _restore(
          jsonDecode(r['preferences']),
          db.select(
            'SELECT id,code,name,alias FROM agent_stocks WHERE agent=? ORDER BY ordinal',
            [r['agent']],
          ),
          db.select(
            'SELECT branch,address,purpose FROM feeds WHERE agent=? ORDER BY ordinal',
            [r['agent']],
          ),
          db.select(
            'SELECT content,created,note_id,revision,origin,remember FROM notes WHERE agent=? ORDER BY ordinal',
            [r['agent']],
          ),
        ),
    ];
  }

  static ResearchAgent _restore(
    Json data,
    Iterable<Map<String, dynamic>> stocks,
    Iterable<Map<String, dynamic>> feeds,
    Iterable<Map<String, dynamic>> notes,
  ) {
    data['plan']['stocks'] = [
      for (final stock in stocks) Map<String, dynamic>.of(stock),
    ];
    data['plan']['subscriptions'] = [
      for (final f in feeds) Map<String, dynamic>.of(f),
    ];
    data['notes'] = [
      for (final n in notes)
        {
          'text': n['content'],
          'created': n['created'],
          'id': n['note_id'],
          'revision': n['revision'],
          'origin': n['origin'],
          'remember': n['remember'] == 1,
        },
    ];
    return ResearchAgent.fromJson(data);
  }

  @override
  Future<void> save(
    List<ResearchAgent> agents, {
    FeedLibrary? library,
    List<ModelProfile>? models,
    bool onlyIfNew = false,
  }) => _db.run(
    (db) => _write(
      db,
      agents,
      library: library,
      models: models,
      onlyIfNew: onlyIfNew,
    ),
  );

  static void _write(
    Database db,
    List<ResearchAgent> agents, {
    FeedLibrary? library,
    List<ModelProfile>? models,
    bool onlyIfNew = false,
  }) {
    // Check in the same write transaction so two open windows cannot reseed.
    if (onlyIfNew &&
        db
            .select("SELECT 1 FROM settings WHERE key='initialized'")
            .isNotEmpty) {
      return;
    }
    if (models != null) _writeModels(db, models);
    if (library != null) {
      validateLibrary(agents, library);
      _writeLibrary(db, library);
    }
    final ids = agents.map((a) => a.id).toSet();
    if (ids.length != agents.length) {
      throw const FormatException('Duplicate researcher');
    }
    for (final r in db.select('SELECT agent FROM researchers')) {
      if (!ids.contains(r['agent'])) {
        ResearchDatabase.remove(db, r['agent']);
      }
    }
    for (final (i, a) in agents.indexed) {
      final data = a.toJson()..remove('notes');
      data['plan']
        ..remove('subscriptions')
        ..remove('stocks');
      final payload = jsonEncode(data);
      db.execute(
        'INSERT INTO researchers VALUES(?,?,?) ON CONFLICT(agent) DO UPDATE SET ordinal=excluded.ordinal, preferences=excluded.preferences WHERE ordinal<>excluded.ordinal OR preferences<>excluded.preferences',
        [a.id, i, payload],
      );
      final origins = {
        for (final f in a.plan.savedSources) FeedSource(f.address, f.branch).id,
      };
      for (final r in db.select(
        'SELECT origin FROM checkpoints WHERE agent=?',
        [a.id],
      )) {
        if (!origins.contains(r['origin'])) {
          ResearchDatabase.forgetSource(db, a.id, r['origin']);
        }
      }
      db.execute('DELETE FROM agent_stocks WHERE agent=?', [a.id]);
      for (final (n, stock) in a.plan.savedStocks.indexed) {
        db.execute('INSERT INTO agent_stocks VALUES(?,?,?,?,?,?)', [
          a.id,
          n,
          stock.id,
          stock.code,
          stock.name,
          stock.alias,
        ]);
      }
      db.execute('DELETE FROM feeds WHERE agent=?', [a.id]);
      db.execute('DELETE FROM notes WHERE agent=?', [a.id]);
      for (final (n, f) in a.plan.savedSources.indexed) {
        db.execute('INSERT INTO feeds VALUES(?,?,?,?,?)', [
          a.id,
          n,
          f.branch.name,
          f.address,
          f.purpose,
        ]);
      }
      for (final (n, note) in a.notes.indexed) {
        db.execute(
          'INSERT INTO notes(agent,ordinal,content,created,note_id,revision,origin,remember) VALUES(?,?,?,?,?,?,?,?)',
          [
            a.id,
            n,
            note.text,
            note.created.toUtc().toIso8601String(),
            note.id,
            note.revision,
            note.origin,
            note.remember ? 1 : 0,
          ],
        );
      }
    }
    db.execute('INSERT OR IGNORE INTO settings VALUES(?)', ['initialized']);
  }
}

/// Demo navigation must never load or modify the real research store.
class MemoryResearchStore implements ResearchStore {
  List<ResearchAgent>? _agents;
  @override
  Future<void> deleteAgents(Set<String> ids) async {
    _agents = List.unmodifiable(
      (await load()).where((a) => !ids.contains(a.id)),
    );
  }

  @override
  Future<bool> initialized() async => _agents != null;
  FeedLibrary? _library;
  List<ModelProfile> _models = const [];
  @override
  Future<bool> isModelReady(ModelProfile model) async => false;

  @override
  Future<List<ModelProfile>> loadModels() async => _models;
  @override
  Future<FeedLibrary> loadLibrary(List<ResearchAgent> agents) async =>
      _library ?? initialLibrary(agents);
  @override
  Future<List<ResearchAgent>> load() async =>
      localizedAgents(_agents ?? const []);
  @override
  Future<void> save(
    List<ResearchAgent> agents, {
    FeedLibrary? library,
    List<ModelProfile>? models,
    bool onlyIfNew = false,
  }) async {
    if (onlyIfNew && _agents != null) return;
    if (library != null) {
      validateLibrary(agents, library);
      _library = Map.unmodifiable(library);
    }
    if (models != null) _models = List.unmodifiable(models);
    _agents = List.unmodifiable(agents);
  }
}

void validateLibrary(List<ResearchAgent> agents, FeedLibrary library) {
  final feeds = library.values.toSet();
  if (!ResearchPlan(subscriptions: library.values.toList()).validData ||
      agents.any((a) => !feeds.containsAll(a.plan.savedSources))) {
    throw const FormatException('Invalid source library or unbound feed');
  }
}
