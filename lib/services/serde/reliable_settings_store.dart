import 'dart:convert';
import 'dart:io';

import 'file_io.dart';
import 'replicated_file_store.dart';
import 'replicated_document.dart';

const settingsSyncStateFile = 'settings_sync_state.json';

class ReliableSettingsStore {
  ReliableSettingsStore(
    String directory, {
    required bool Function() syncEnabled,
    String? cloudDirectory,
    void Function(Object?)? onCloudError,
    Future<String> Function()? deviceIdentity,
    Future<void> Function(String, String, String)? writeReplica,
    Future<String> Function(String, String)? readReplica,
    Future<String> Function(String)? readCloudLegacy,
  }) {
    Map<String, Object?> encode(Map<String, dynamic> data) => {
      for (final e in data.entries)
        if (e.key != 'sync_settings' && e.key != 'keep_stock_after_close')
          'field/${Uri.encodeComponent(e.key)}': e.value,
    };
    Map<String, dynamic> decode(Map<String, Object?> data) {
      final result = <String, dynamic>{};
      for (final e in data.entries) {
        if (!e.key.startsWith('field/') || e.value == null) {
          throw const FormatException('Invalid settings entity');
        }
        result[Uri.decodeComponent(e.key.substring(6))] = e.value;
      }
      jsonEncode(result);
      return result;
    }

    _encode = encode;
    _decode = decode;
    _store = ReplicatedFileStore(
      directory,
      settingsSyncStateFile,
      cloudDirectory: cloudDirectory,
      onCloudError: onCloudError,
      deviceIdentity: deviceIdentity,
      writeReplica: writeReplica,
      readReplica: readReplica,
      validateEntities: (data) {
        decode(data);
      },
      readLegacy: () async {
        var source = directory;
        if (await FileSystemEntity.type(
                  '$source/$settingsFile',
                  followLinks: false,
                ) ==
                FileSystemEntityType.notFound &&
            _store.cloudDirectory != null) {
          source = _store.cloudDirectory!;
        }
        final file = File('$source/$settingsFile');
        if (!await file.exists()) return {};
        final content =
            source == _store.cloudDirectory && readCloudLegacy != null
            ? await readCloudLegacy(settingsFile)
            : await file.readAsString();
        final raw = jsonDecode(content);
        if (raw is! Map) throw const FormatException('Invalid settings');
        return encode(raw.cast<String, dynamic>());
      },
      compatibilityFiles: (data, _) => {
        settingsFile: {...decode(data), 'sync_settings': syncEnabled()},
      },
    );
  }
  late final ReplicatedFileStore _store;
  late final Map<String, Object?> Function(Map<String, dynamic>) _encode;
  late final Map<String, dynamic> Function(Map<String, Object?>) _decode;
  void resetDeviceIdentity() => _store.resetDeviceIdentity();
  set cloudDirectory(String? value) => _store.cloudDirectory = value;
  Future<Map<String, dynamic>> read() async =>
      _decode((await _store.read()).visible);
  Future<Map<String, dynamic>> save(
    Map<String, dynamic> data, {
    Map<String, dynamic>? previous,
  }) async {
    final desired = _encode(data);
    final before = previous == null ? null : _encode(previous);
    final state = await _store.update((base) {
      if (before == null) return desired;
      final result = {...base};
      for (final key in {...before.keys, ...desired.keys}) {
        if (before.containsKey(key) == desired.containsKey(key) &&
            storageFingerprint(before[key]) ==
                storageFingerprint(desired[key])) {
          continue;
        }
        if (desired.containsKey(key)) {
          result[key] = desired[key];
        } else {
          result.remove(key);
        }
      }
      return result;
    });
    return _decode(state.visible);
  }

  Future<bool> canRecover() => _store.canRecover();
  Future<void> recover() => _store.recover();
  Future<Map<String, dynamic>> recoveryArchive() => _store.recoveryArchive();
  Future<void> importRecoveryArchive(Map<String, dynamic> archive) =>
      _store.importRecoveryArchive(archive);
  Future<Map<String, List<Map<String, dynamic>>>> conflicts({
    bool unresolvedOnly = false,
  }) => _store.conflicts(unresolvedOnly: unresolvedOnly);
  Future<Map<String, dynamic>> resolve(String id, String fingerprint) async =>
      _decode((await _store.resolve(id, fingerprint)).visible);
}
