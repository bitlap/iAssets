part of 'research_store.dart';

/// Only portable records. Never copy the database, credentials, verification,
/// consent flags, job ledger, downloaded articles or translation caches.
class ResearchTransfer {
  ResearchTransfer._(this.templates, this.defaults, this.catalog);
  final Map<String, Json> templates;
  final FeedLibrary defaults, catalog;

  static ResearchTransfer? _cached;
  static String? _language;
  static Future<ResearchTransfer> create() async {
    final language = L10n.currentLang;
    if (_language == language && _cached != null) return _cached!;
    final sources = await CatalogFeed.load();
    final templates = await agentTemplates();
    final index = await CompanySources.load();
    final companies = await CompanyAgent.load();
    for (final company in companies) {
      templates.add(company.build(index, const {}));
    }
    final defaults = {
      for (final e in sources.where((e) => e.starter))
        sourceKey(e.source): e.source,
      ...initialLibrary([]),
    };
    _language = language;
    return _cached = ResearchTransfer._(
      {for (final a in templates) a.id: a.toJson()},
      defaults,
      {for (final e in sources) sourceKey(e.source): e.source, ...defaults},
    );
  }

  static Json _diff(Json data, Json base) {
    final changed = <String, dynamic>{};
    for (final e in data.entries) {
      final value = e.value, previous = base[e.key];
      if (value is Json && previous is Json && e.key == 'plan') {
        final delta = _diff(value, previous);
        if (delta.isNotEmpty) changed[e.key] = delta;
      } else if (jsonEncode(value) != jsonEncode(previous)) {
        changed[e.key] = value;
      }
    }
    return changed;
  }

  Json _agent(ResearchAgent a, int order, Map<FeedSpec, String> refs) {
    final template = a.prompts.template.isEmpty ? a.id : a.prompts.template;
    final base = templates[template];
    final data = base == null ? a.toJson() : _diff(a.toJson(), base);
    if (data['plan'] case final Json plan
        when plan.containsKey('subscriptions')) {
      final sources = List<dynamic>.of(plan['subscriptions']);
      for (final (i, feed) in a.plan.savedSources.indexed) {
        if (refs[feed] case final ref?) sources[i] = ref;
      }
      plan['subscriptions'] = sources;
    }
    return {
      'order': order,
      if (base != null) 'template': template,
      'data': data,
    };
  }

  ResearchAgent _expand(Json entry, Map<String, FeedSpec> refs) {
    final data = Map<String, dynamic>.of(entry['data'] as Json);
    if (data['plan'] case final Json plan when plan['subscriptions'] is List) {
      data['plan'] = {
        ...plan,
        'subscriptions': [
          for (final item in plan['subscriptions'])
            if (item is String) _resolveFeed(refs[item]) else item,
        ],
      };
    }
    if (!entry.containsKey('template')) return ResearchAgent.fromJson(data);
    final base = templates[entry['template']];
    if (base == null) throw const FormatException('Missing agent template');
    return ResearchAgent.fromJson({
      ...base,
      ...data,
      'plan': {...base['plan'] as Json, ...?data['plan'] as Json?},
    });
  }

  static Json _resolveFeed(FeedSpec? f) {
    if (f == null) throw const FormatException('Missing source reference');
    return {
      'branch': f.branch.name,
      'address': f.address,
      'purpose': f.purpose,
    };
  }

  static const database = ResearchDatabase(null);
  static const cloudFile = 'research_sync_state.json';
  static const pendingFile = 'research_import.json';
  static const _enabled = 'icloud-research-v1';

  static Future<bool> enabled() => database.run(
    (db) =>
        db.select('SELECT 1 FROM settings WHERE key=?', [_enabled]).isNotEmpty,
  );

  static Future<void> setEnabled(bool value) => database.run((db) {
    db.execute(
      value
          ? 'INSERT OR IGNORE INTO settings VALUES(?)'
          : 'DELETE FROM settings WHERE key=?',
      [_enabled],
    );
  });

  Json snapshot(Database db) {
    final agents = SqliteResearchStore._readAgents(db);
    final journals = <String, Journal>{};
    ReportStore.load(db, journals);
    final flags = db
        .select('SELECT key FROM settings')
        .map((r) => r['key'])
        .toSet();
    final feeds = <String, FeedSpec>{
      for (final row in db.select('SELECT * FROM feed_library ORDER BY rowid'))
        row['id'] as String: (
          branch: ResearchBranch.values.byName(row['branch']),
          address: row['address'] as String,
          purpose: row['purpose'] as String,
        ),
    };
    final refs = {
      for (final e in feeds.entries) e.value: storageFingerprint(e.key),
    };
    return {
      if (flags.contains('initialized')) 'initialized': true,
      if (flags.contains('library')) 'library': true,
      if (flags.contains(SqliteResearchStore._starterVersion)) 'starters': true,
      for (final (index, a) in agents.indexed)
        'agent/${a.id}': _agent(a, index, refs),
      if (flags.contains('library'))
        for (final key in defaults.keys)
          if (!feeds.containsKey(key)) 'feed/$key': {'removed': true},
      for (final e in feeds.entries)
        if (defaults[e.key] != e.value)
          'feed/${e.key}': catalog[e.key] == e.value
              ? {'preset': true}
              : {
                  'branch': e.value.branch.name,
                  'address': e.value.address,
                  'purpose': e.value.purpose,
                },
      for (final row in db.select(
        'SELECT profile FROM model_library ORDER BY rowid',
      ))
        ..._model(db, ModelProfile.fromJson(jsonDecode(row['profile']))),
      for (final row in db.select('SELECT * FROM watches ORDER BY rowid'))
        'watch/${row['agent']}/${storageFingerprint(row['term'])}':
            Map<String, dynamic>.of(row),
      for (final a in agents)
        for (final report
            in journals[a.id]?.reports ?? const <ResearchReport>[])
          'report/${a.id}/${report.key}': {
            'agent': a.id,
            'data': report.toJson(),
          },
    };
  }

  static Json _model(Database db, ModelProfile model) {
    final key = ResearchCredential.forModel(model);
    final quota = db.select('SELECT mode, cap FROM model_usage WHERE agent=?', [
      key.budget,
    ]).firstOrNull;
    return {
      'model/${key.account}': {
        ...model.toJson(),
        if (quota != null && quota['mode'] != 'unlimited')
          'limit': Map<String, dynamic>.of(quota),
      },
    };
  }

  void restore(Database db, Json records, {required bool cloud}) {
    final agents = <ResearchAgent>[];
    final models = <ModelProfile>[];
    final library = <String, FeedSpec>{
      if (records['library'] == true) ...defaults,
    };
    final reports = <String, Map<int, Json>>{};
    final watches = <Json>[];
    final pendingAgents = <MapEntry<String, dynamic>>[];
    for (final entry in records.entries) {
      final key = entry.key;
      final value = entry.value;
      if (const {'initialized', 'library', 'starters'}.contains(key) &&
          value == true) {
        continue;
      }
      if (value is! Json) {
        throw const FormatException('Invalid research record');
      }
      switch (key.split('/').first) {
        case 'agent':
          pendingAgents.add(entry);
        case 'model':
          final model = ModelProfile.fromJson(value);
          final credential = ResearchCredential.forModel(model);
          if (key != 'model/${credential.account}') {
            throw const FormatException('Invalid model identity');
          }
          final limit = value['limit'] as Json?;
          final mode = CallLimit.values.byName(limit?['mode'] ?? 'unlimited');
          final cap = (limit?['cap'] ?? 0) as int;
          if (mode == CallLimit.unlimited
              ? cap != 0
              : cap < 1 || cap > 999999999) {
            throw const FormatException('Invalid model limit');
          }
          db.execute(
            'INSERT INTO model_usage(agent,mode,cap) VALUES(?,?,?) ON CONFLICT(agent) DO UPDATE SET mode=excluded.mode,cap=excluded.cap',
            [credential.budget, mode.name, cap],
          );
          models.add(model);
        case 'feed':
          final id = key.substring(5);
          if (value['removed'] == true) {
            library.remove(id);
            continue;
          }
          if (value['preset'] == true) {
            if (catalog[id] != null) library[id] = catalog[id]!;
            continue;
          }
          library[id] = (
            branch: ResearchBranch.values.byName(value['branch']),
            address: value['address'] as String,
            purpose: value['purpose'] as String,
          );
        case 'report':
          final id = value['agent'] as String;
          final report = value['data'] as Json;
          final time = report['time'] as int;
          if (key != 'report/$id/$time') {
            throw const FormatException('Invalid report');
          }
          (reports[id] ??= {})[time] = report;
        case 'watch':
          if (key !=
              'watch/${value['agent']}/${storageFingerprint(value['term'])}') {
            throw const FormatException('Invalid topic');
          }
          watches.add(value);
        default:
          throw const FormatException('Unknown research record');
      }
    }
    final refs = {
      for (final e in library.entries) storageFingerprint(e.key): e.value,
    };
    for (final entry in pendingAgents) {
      final a = _expand(entry.value, refs);
      if (entry.key != 'agent/${a.id}' || entry.value['order'] is! int) {
        throw const FormatException('Invalid agent');
      }
      agents.add(a);
    }
    int order(ResearchAgent a) => records['agent/${a.id}']['order'] as int;
    agents.sort((a, b) => order(a).compareTo(order(b)));
    final ids = agents.map((a) => a.id).toSet();
    if (!cloud &&
        (!ids.containsAll(reports.keys) ||
            watches.any((w) => !ids.contains(w['agent'])))) {
      throw const FormatException('Missing agent');
    }
    if (cloud && records.containsKey('library')) {
      // Concurrent source edits must not break an existing subscription.
      for (final a in agents) {
        for (final f in a.plan.savedSources) {
          if (!library.containsValue(f)) library[sourceKey(f)] = f;
        }
      }
    }
    SqliteResearchStore._write(
      db,
      agents,
      models: models,
      library: records.containsKey('library') ? library : null,
    );
    if (!records.containsKey('library')) db.execute('DELETE FROM feed_library');
    db.execute(
      "DELETE FROM settings WHERE key IN ('initialized','library',?)",
      [SqliteResearchStore._starterVersion],
    );
    for (final name in ['initialized', 'library', 'starters']) {
      if (records[name] == true) {
        db.execute('INSERT INTO settings VALUES(?)', [
          name == 'starters' ? SqliteResearchStore._starterVersion : name,
        ]);
      }
    }
    db.execute('DELETE FROM watches');
    for (final watch in watches) {
      if (ids.contains(watch['agent'])) {
        db.execute('INSERT INTO watches VALUES(?,?,?)', [
          watch['agent'],
          watch['term'] as String,
          watch['reviewed'] as int,
        ]);
      }
    }
    db.execute('DELETE FROM reports');
    for (final id in ids) {
      final items = reports[id] ?? {};
      final parsed = <ResearchReport>[];
      for (final raw in items.values) {
        final data = Map<String, dynamic>.of(raw);
        if (cloud && raw['sourceReportKeys'] is List) {
          data['sourceReportKeys'] = (raw['sourceReportKeys'] as List)
              .where(items.containsKey)
              .toList();
        }
        parsed.add(ResearchReport.fromJson(data));
      }
      // Relations reference their source reports through SQLite foreign keys.
      for (final combined in [false, true]) {
        for (final r in parsed.where((r) => r.isCombined == combined)) {
          ReportStore.insert(db, id, r);
        }
      }
    }
    if (!cloud) {
      db.execute(
        "DELETE FROM settings WHERE key GLOB 'report-sharing:*' OR key GLOB 'tested:*' OR key GLOB 'capability:*'",
      );
    }
  }
}
