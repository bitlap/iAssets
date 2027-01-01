import 'package:assets/ai/feeds/company_agents.dart';
import 'package:assets/ai/feeds/company_sources.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/storage/research_credential.dart';
import 'package:assets/ai/models/model_calls.dart';

import 'dart:convert';
import 'dart:io';

import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/feeds/starter_agents.dart';
import 'package:assets/ai/storage/research_store.dart';
import 'package:assets/ai/storage/research_database.dart';
import 'package:assets/ai/storage/report_store.dart';
import 'package:assets/ai/research/research_journal.dart';
import 'package:assets/services/backup_service.dart';
import 'package:assets/services/research_sync.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/services/serde/replicated_file_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/core_fixtures.dart';
import '../support/pro_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  setUpAll(() async {
    root = await initializeTestStorage();
    await SettingsService.setSyncSettings(false);
    await setTestPro();
  });
  tearDownAll(() => root.deleteSync(recursive: true));
  test('preset references, removals, custom edits, citations and permissions round trip', () async {
    const store = SqliteResearchStore();
    final agents = await starterAgents();
    final lib = await store.loadLibrary(agents);
    final removed = lib.keys.firstWhere(
      (k) => !agents.any((a) => a.plan.savedSources.contains(lib[k])),
    );
    final edited = agents.first.copyWith(name: 'User name');
    await store.save([
      edited,
      ...agents.skip(1),
    ], library: {...lib}..remove(removed));
    expect(await ResearchTransfer.enabled(), false);
    await ResearchTransfer.database.run((db) {
      db.execute(
        "INSERT INTO settings VALUES('tested:SECRET'),('report-sharing:v1:SECRET')",
      );
      ReportStore.insert(
        db,
        edited.id,
        ResearchReport(
          DateTime.utc(2026),
          'test',
          [],
          [],
          prompts: (role: 'saved role', task: 'saved task'),
        ),
      );
    });
    final backup = jsonDecode(
      jsonEncode(await BackupService.exportAll()),
    ) as Map<String, dynamic>;
    final records = backup['research'] as Map;
    expect(records['agent/${agents.last.id}']['data'], isEmpty);
    expect(records['agent/${edited.id}']['data'], {'name': 'User name'});
    expect(records['feed/$removed'], {'removed': true});
    expect(jsonEncode(records), isNot(contains('SECRET')));
    expect(backup['settings'], isNot(contains('sync_settings')));
    await store.save([]);
    await BackupService.importAll(backup, throwOnError: true);
    final fresh = await store.load();
    expect(fresh.first.name, 'User name');
    expect(fresh.length, agents.length);
    expect(await store.loadLibrary(fresh), isNot(contains(removed)));
    final reloaded = await ResearchSync.export();
    expect(reloaded, records);
    expect(
      await ResearchTransfer.database.run(
        (db) =>
            db.select("SELECT * FROM settings WHERE key LIKE '%SECRET'").length,
      ),
      0,
    );
    expect(await BackupService.rollbackFromBackup(throwOnError: true), true);
    expect(await store.load(), isEmpty);
  });
  test(
    'selected sections and rollback never replace the other workspace',
    () async {
      const store = SqliteResearchStore();
      await store.save([ResearchAgent(id: 'one', name: 'Original')]);
      final research = await BackupService.exportAll(
        scope: BackupScope.research,
      );
      expect(
        research.keys,
        unorderedEquals(['version', 'exportedAt', 'appVersion', 'research']),
      );
      final assets = await BackupService.exportAll(scope: BackupScope.assets);
      expect(assets, isNot(contains('research')));
      expect(
        await BackupService.importAll(assets, scope: BackupScope.research),
        isFalse,
      );
      expect(
        await BackupService.importAll(research, scope: BackupScope.assets),
        isFalse,
      );
      final full = {...assets, 'research': research['research']};
      await store.save([ResearchAgent(id: 'two', name: 'New')]);
      await SettingsService.setPreferredLanguage('de');
      expect(
        await BackupService.importAll(
          {...full, 'version': 4, 'stocks': 'broken'},
          scope: BackupScope.research,
          throwOnError: true,
        ),
        isTrue,
      );
      expect((await store.load()).single.name, 'Original');
      expect(await SettingsService.getPreferredLanguage(), 'de');
      expect(await BackupService.rollbackScope(), BackupScope.research);
      expect(
        await BackupService.rollbackFromBackup(scope: BackupScope.assets),
        isFalse,
      );
      await SettingsService.setPreferredLanguage('en');
      expect(await BackupService.rollbackFromBackup(), isTrue);
      expect((await store.load()).single.name, 'New');
      expect(await SettingsService.getPreferredLanguage(), 'en');
      expect(
        await BackupService.importAll(
          {...full, 'research': 'broken'},
          scope: BackupScope.assets,
          throwOnError: true,
        ),
        isTrue,
      );
      expect((await store.load()).single.name, 'New');
      await store.save([ResearchAgent(id: 'three', name: 'Third')]);
      expect(await BackupService.rollbackScope(), BackupScope.assets);
      expect(await BackupService.rollbackFromBackup(), isTrue);
      expect((await store.load()).single.name, 'Third');
    },
  );
  test('company templates and shared sources are references, limits survive without usage counters', () async {
    final d = await Directory('${root.path}/company').create();
    final store = SqliteResearchStore(directory: d);
    final database = ResearchDatabase(d);
    final company = (await CompanyAgent.load()).first.build(
      await CompanySources.load(),
      {},
    );
    final feed = (
      branch: ResearchBranch.company,
      address: 'https://example.org/unique.xml',
      purpose: 'User RSS',
    );
    final agents = [
      company,
      for (final id in ['a', 'b'])
        ResearchAgent(
          id: id,
          name: id,
          plan: ResearchPlan(subscriptions: [feed]),
        ),
    ];
    final model = ModelProfile.presets.firstWhere((m) => m.remote);
    final calls = ModelCalls(
      database,
      'a',
      budget: ResearchCredential.forModel(model).budget,
    );
    await calls.configure(CallLimit.daily, 7);
    await calls.reserve();
    await store.save(
      agents,
      library: CompanySources.extend({
        'unique': feed,
      }, company.plan.savedSources),
      models: [model],
    );
    final codec = await ResearchTransfer.create();
    final records = await database.run(codec.snapshot);
    expect(records['agent/${company.id}']['data'], isEmpty);
    expect('unique.xml'.allMatches(jsonEncode(records)), hasLength(1));
    final other = await Directory('${root.path}/restored').create();
    final db = ResearchDatabase(other);
    await db.run((d) => codec.restore(d, records, cloud: false));
    expect(
      (await SqliteResearchStore(
        directory: other,
      ).load()).last.plan.savedSources.single,
      feed,
    );
    final usage = await ModelCalls(
      db,
      'b',
      budget: ResearchCredential.forModel(model).budget,
    ).usage();
    expect(usage.cap, 7);
    expect(usage.total, 0);
  });

  test(
    'two replicas merge independent agents and propagate deletions',
    () async {
      final codec = await ResearchTransfer.create();
      final cloud = await Directory('${root.path}/cloud').create();
      final a = await Directory('${root.path}/a').create();
      final b = await Directory('${root.path}/b').create();
      Future<bool> sync(Directory d) => ResearchSync.reconcile(
        ResearchDatabase(d),
        ReplicatedFileStore(
          d.path,
          ResearchTransfer.cloudFile,
          validateEntities: (_) {},
          readLegacy: () async => {},
          compatibilityFiles: (_, _) => {},
          cloudDirectory: cloud.path,
        ),
        codec,
      );
      final first = SqliteResearchStore(directory: a),
          second = SqliteResearchStore(directory: b);
      await first.save([ResearchAgent(id: 'first', name: 'One')]);
      await sync(a);
      await sync(b);
      expect((await second.load()).single.name, 'One');
      await second.save([
        ...await second.load(),
        ResearchAgent(id: 'second', name: 'Two'),
      ]);
      await first.deleteAgents({'first'});
      await sync(a);
      await sync(b);
      await sync(a);
      expect((await first.load()).single.name, 'Two');
      expect((await second.load()).single.name, 'Two');
    },
  );
}
