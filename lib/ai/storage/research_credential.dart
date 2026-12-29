import 'dart:convert';

import '../feeds/feed_source.dart';
import '../models/model_calls.dart';
import '../models/model_capabilities.dart';
import 'research_database.dart';
import '../core/research_agent.dart';
import '../platform/research_channel.dart';

/// The secure storage account is shared by agents linked to the exact same configuration.
class ResearchCredential {
  ResearchCredential(ResearchAgent agent) : this.forModel(agent.profile);
  ResearchCredential.forModel(ModelProfile profile)
    : account = researchId(
        jsonEncode([
          'model-library',
          profile.service.name,
          profile.model,
          profile.baseUrl,
          profile.wire.name,
        ]),
      );
  String get budget => 'model:$account';
  final String account;

  Future<String?> forReport(ResearchDatabase db) async {
    if (!await allowsReports(db) || !await ready(db)) return null;
    return read();
  }

  Future<bool> exists() async =>
      await exploreChannel.invokeMethod<bool>('hasKey', {'account': account}) ==
      true;
  Future<String> read() async {
    final value = await exploreChannel.invokeMethod<String>('readKey', {
      'account': account,
    });
    if (value == null || value.trim().isEmpty) {
      throw StateError('Credential unavailable');
    }
    return value;
  }

  // Verification is tied to the exact secure storage account. Only the status
  // survives in SQLite, never the token or the in-memory test fingerprint.
  String get _marker => 'tested:$account';

  Future<bool> ready(ResearchDatabase db) async =>
      await db.run(
        (d) => d.select('SELECT 1 FROM settings WHERE key=?', [
          _marker,
        ]).isNotEmpty,
      ) &&
      await exists();

  // Version the disclosure independently of verification and of API secrets.
  String get _sharing => 'report-sharing:v1:$account';

  Future<bool> allowsReports(ResearchDatabase db) => db.run(
    (d) =>
        d.select('SELECT 1 FROM settings WHERE key=?', [_sharing]).isNotEmpty,
  );

  Future<void> setReportSharing(ResearchDatabase db, bool allow) => db.run(
    (d) => d.execute(
      allow
          ? 'INSERT OR IGNORE INTO settings VALUES(?)'
          : 'DELETE FROM settings WHERE key=?',
      [_sharing],
    ),
  );

  String get _features => 'capability:$account:';

  Future<Set<ModelFeature>> capabilities(ResearchDatabase db) => db.run((d) {
    final keys = d
        .select('SELECT key FROM settings WHERE key GLOB ?', ['$_features*'])
        .map((row) => row['key'])
        .toSet();
    return {
      for (final feature in ModelFeature.values)
        if (keys.contains('$_features${feature.name}')) feature,
    };
  });

  Future<void> recordCapabilities(
    ResearchDatabase db,
    Set<ModelFeature> features,
  ) => db.run((d) {
    for (final f in features) {
      d.execute('INSERT OR IGNORE INTO settings VALUES(?)', [
        '$_features${f.name}',
      ]);
    }
  });

  Future<void> clearVerification(ResearchDatabase db) => db.run(
    (d) => d.execute('DELETE FROM settings WHERE key IN (?,?) OR key GLOB ?', [
      _marker,
      _sharing,
      '$_features*',
    ]),
  );

  Future<void> saveTested(
    ModelCalls calls,
    ModelProfile profile,
    String value,
  ) async {
    if (value.trim().isEmpty ||
        !profile.remote ||
        ResearchCredential.forModel(profile).account != account ||
        !calls.verified(profile, value)) {
      throw StateError('Test required');
    }
    if (!await ready(calls.db) || await read() != value) {
      await clearVerification(calls.db);
    }
    await exploreChannel.invokeMethod<void>('saveKey', {
      'account': account,
      'value': value,
    });
    await calls.db.run(
      (d) => d.execute('INSERT OR IGNORE INTO settings VALUES(?)', [_marker]),
    );
  }

  Future<void> delete() =>
      exploreChannel.invokeMethod<void>('deleteKey', {'account': account});
}
