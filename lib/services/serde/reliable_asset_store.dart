import 'replicated_document.dart';
import 'dart:convert';
import 'dart:io';
import '../../models/asset_account.dart';
import '../../models/asset_activity.dart';
import 'converters.dart';
import 'file_io.dart';
import 'replicated_file_store.dart';

const assetSyncStateFile = 'asset_sync_state.json';

class AssetSnapshot {
  final List<AssetBase> assets;
  final List<AssetActivity> activity;
  final Map<String, String> categoryNames;
  final ReplicatedDocument? revision;
  const AssetSnapshot(
    this.assets,
    this.activity,
    this.categoryNames, {
    this.revision,
  });
  AssetSnapshot withRevision(ReplicatedDocument? value) =>
      AssetSnapshot(assets, activity, categoryNames, revision: value);

  Map<String, Object?> get entities {
    final result = <String, Object?>{};
    for (var i = 0; i < assets.length; i++) {
      final asset = assets[i];
      final key = 'asset/${Uri.encodeComponent(asset.id)}';
      if (result.containsKey(key)) {
        throw const FormatException('Duplicate asset identity');
      }
      result[key] = {'data': asset.toJson(), 'order': i};
    }
    for (final row in activity) {
      final key = 'activity/${Uri.encodeComponent(row.id)}';
      if (result.containsKey(key)) {
        throw const FormatException('Duplicate activity identity');
      }
      result[key] = row.toJson();
    }
    for (final e in categoryNames.entries) {
      result['category/${Uri.encodeComponent(e.key)}'] = e.value;
    }
    return result;
  }

  factory AssetSnapshot.fromEntities(Map<String, Object?> entities) {
    final assets = <Map<String, dynamic>>[];
    final activity = <AssetActivity>[];
    final names = <String, String>{};
    final rows = entities.entries.toList()
      ..sort((a, b) {
        int order(Object? v) =>
            v is Map && v['order'] is int ? v['order'] as int : -1;
        final value = order(a.value).compareTo(order(b.value));
        return value == 0 ? a.key.compareTo(b.key) : value;
      });
    for (final e in rows) {
      if (e.key.startsWith('asset/')) {
        final value = e.value;
        if (value is! Map || value['data'] is! Map || value['order'] is! int) {
          throw const FormatException('Invalid asset entity');
        }
        final data = (value['data'] as Map).cast<String, dynamic>();
        if (e.key != 'asset/${Uri.encodeComponent(data['id'] as String)}') {
          throw const FormatException('Asset identity mismatch');
        }
        assets.add(data);
      } else if (e.key.startsWith('activity/')) {
        if (e.value is! Map) {
          throw const FormatException('Invalid activity entity');
        }
        final row = AssetActivity.fromJson(
          (e.value as Map).cast<String, dynamic>(),
        );
        if (e.key != 'activity/${Uri.encodeComponent(row.id)}') {
          throw const FormatException('Activity identity mismatch');
        }
        activity.add(row);
      } else if (e.key.startsWith('category/') && e.value is String) {
        names[Uri.decodeComponent(e.key.substring('category/'.length))] =
            e.value as String;
      } else {
        throw const FormatException('Unknown asset entity');
      }
    }
    activity.sort((a, b) => a.time.compareTo(b.time));
    return AssetSnapshot(assetsFromJson(assets), activity, names);
  }

  Map<String, dynamic> get state => {
    'version': 1,
    'assets': assetsToJson(assets),
    'activity': activity.map((e) => e.toJson()).toList(),
    'categoryNames': categoryNames,
  };
}

class ReliableAssetStore {
  ReliableAssetStore(
    this.directory, {
    required this.legacyCategoryNames,
    String? cloudDirectory,
    void Function(Object?)? onCloudError,
    Future<String> Function()? deviceIdentity,
    Future<void> Function(String, String, String)? writeReplica,
    Future<String> Function(String, String)? readReplica,
    Future<String> Function(String)? readCloudLegacy,
  }) {
    _readCloudLegacy = readCloudLegacy;
    _store = ReplicatedFileStore(
      directory,
      assetSyncStateFile,
      cloudDirectory: cloudDirectory,
      onCloudError: onCloudError,
      deviceIdentity: deviceIdentity,
      writeReplica: writeReplica,
      readReplica: readReplica,
      validateEntities: (values) {
        AssetSnapshot.fromEntities(values);
      },
      readLegacy: _legacy,
      compatibilityFiles: (values, _) {
        final snapshot = AssetSnapshot.fromEntities(values);
        return {
          assetStateFile: [snapshot.state],
          assetsFile: assetsToJson(snapshot.assets),
        };
      },
    );
  }
  final String directory;
  final Future<Map<String, String>> Function() legacyCategoryNames;
  Future<String> Function(String)? _readCloudLegacy;
  late final ReplicatedFileStore _store;
  void resetDeviceIdentity() => _store.resetDeviceIdentity();
  set cloudDirectory(String? value) => _store.cloudDirectory = value;

  Future<Map<String, Object?>> _legacy() async {
    var source = directory;
    final localState = await FileSystemEntity.type(
      '$directory/$assetStateFile',
      followLinks: false,
    );
    final localAssets = await FileSystemEntity.type(
      '$directory/$assetsFile',
      followLinks: false,
    );
    if (localState == FileSystemEntityType.notFound &&
        localAssets == FileSystemEntityType.notFound &&
        _store.cloudDirectory != null) {
      final cloud = _store.cloudDirectory!;
      if (await File('$cloud/$assetStateFile').exists() ||
          await File('$cloud/$assetsFile').exists()) {
        source = cloud;
      }
    }
    final state = File('$source/$assetStateFile');
    if (await FileSystemEntity.type(state.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      final content =
          source == _store.cloudDirectory && _readCloudLegacy != null
          ? await _readCloudLegacy!(assetStateFile)
          : await state.readAsString();
      final raw = jsonDecode(content);
      if (raw is! List || raw.length != 1 || raw.single is! Map) {
        throw const FormatException('Invalid legacy asset state');
      }
      final data = (raw.single as Map).cast<String, dynamic>();
      if (data['version'] != 1 ||
          data['assets'] is! List ||
          data['activity'] is! List) {
        throw const FormatException('Invalid legacy asset state');
      }
      return AssetSnapshot(
        assetsFromJson(
          (data['assets'] as List)
              .map((e) => (e as Map).cast<String, dynamic>())
              .toList(),
        ),
        (data['activity'] as List)
            .map(
              (e) => AssetActivity.fromJson((e as Map).cast<String, dynamic>()),
            )
            .toList(),
        data['categoryNames'] is Map
            ? (data['categoryNames'] as Map).cast<String, String>()
            : await legacyCategoryNames(),
      ).entities;
    }
    final assets = source == _store.cloudDirectory && _readCloudLegacy != null
        ? (jsonDecode(await _readCloudLegacy!(assetsFile)) as List)
              .map((e) => (e as Map).cast<String, dynamic>())
              .toList()
        : await readJson(source, assetsFile);
    return AssetSnapshot(
      assetsFromJson(assets),
      [],
      await legacyCategoryNames(),
    ).entities;
  }

  Future<AssetSnapshot> read() async {
    final state = await _store.read();
    return AssetSnapshot.fromEntities(
      state.visible,
    ).withRevision(state.revision);
  }

  Future<AssetSnapshot> save(
    AssetSnapshot snapshot, {
    AssetSnapshot? base,
  }) async {
    final state = await _store.update(
      (_) => snapshot.entities,
      baseRevision: base?.revision,
    );
    return AssetSnapshot.fromEntities(
      state.visible,
    ).withRevision(state.revision);
  }

  Future<bool> canRecover() => _store.canRecover();
  Future<void> recover() => _store.recover();
  Future<Map<String, dynamic>> recoveryArchive() => _store.recoveryArchive();
  Future<void> importRecoveryArchive(Map<String, dynamic> archive) =>
      _store.importRecoveryArchive(archive);
  Future<Map<String, List<Map<String, dynamic>>>> conflicts({
    bool unresolvedOnly = false,
  }) => _store.conflicts(unresolvedOnly: unresolvedOnly);
  Future<AssetSnapshot> resolve(String id, String fingerprint) async {
    final state = await _store.resolve(id, fingerprint);
    return AssetSnapshot.fromEntities(
      state.visible,
    ).withRevision(state.revision);
  }
}
