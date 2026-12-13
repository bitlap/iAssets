import 'dart:convert';
import 'dart:io';
import '../../models/stock_model.dart';
import 'converters.dart';
import 'file_io.dart';
import 'replicated_file_store.dart';
import 'stock_snapshot.dart';
export 'replicated_file_store.dart' show syncDeviceFile;

const stockStateFile = 'stock_state.json';

class ReliableStockStore {
  ReliableStockStore(
    this.directory, {
    String? cloudDirectory,
    void Function(Object?)? onCloudError,
    Future<String> Function()? deviceIdentity,
    Future<void> Function(String, String, String)? writeReplica,
  }) {
    _store = ReplicatedFileStore(
      directory,
      stockStateFile,
      cloudDirectory: cloudDirectory,
      onCloudError: onCloudError,
      deviceIdentity: deviceIdentity,
      writeReplica: writeReplica,
      validateEntities: (entities) {
        StockSnapshot.fromEntities(entities);
      },
      readLegacy: _legacy,
      compatibilityFiles: (entities, revision) {
        final snapshot = StockSnapshot.fromEntities(
          entities,
        ).withRevision(revision).recalculated;
        return {
          stocksFile: stocksToJson(snapshot.stocks),
          recordsFile: recordsToJson(snapshot.operations),
          dividendRecordsFile: dividendRecordsToJson(snapshot.dividends),
        };
      },
    );
  }
  final String directory;
  late final ReplicatedFileStore _store;
  void resetDeviceIdentity() => _store.resetDeviceIdentity();
  set cloudDirectory(String? value) => _store.cloudDirectory = value;

  Future<Map<String, Object?>> _legacy() async {
    var source = directory;
    final names = [stocksFile, recordsFile, dividendRecordsFile];
    final localPresent = await Future.wait(
      names.map(
        (name) => FileSystemEntity.type('$directory/$name', followLinks: false),
      ),
    );
    // 只在全新设备上引导旧版云文件，不用旧版整文件覆盖已有本地状态。
    if (localPresent.every((kind) => kind == FileSystemEntityType.notFound) &&
        _store.cloudDirectory != null) {
      final cloud = _store.cloudDirectory!;
      if (await File('$cloud/$stocksFile').exists()) source = cloud;
    }
    Future<List<Map<String, dynamic>>> read(String name) async {
      if (await FileSystemEntity.type('$source/$name', followLinks: false) ==
          FileSystemEntityType.notFound) {
        return [];
      }
      final raw = jsonDecode(await File('$source/$name').readAsString());
      if (raw is! List || raw.any((e) => e is! Map)) {
        throw const FormatException('Invalid legacy stock file');
      }
      return raw.map((e) => (e as Map).cast<String, dynamic>()).toList();
    }

    return StockSnapshot(
      stocksFromJson(await read(stocksFile)),
      recordsFromJson(await read(recordsFile)),
      dividendRecordsFromJson(await read(dividendRecordsFile)),
    ).entities;
  }

  Future<StockSnapshot> read() async {
    final state = await _store.read();
    return StockSnapshot.fromEntities(
      state.visible,
    ).withRevision(state.revision).recalculated;
  }

  Future<StockSnapshot> save(
    List<StockModel>? stocks,
    Map<String, List<OperationRecord>>? operations,
    Map<String, List<DividendRecord>>? dividends, {
    StockSnapshot? base,
  }) async {
    final state = await _store.update((entities) {
      final old = StockSnapshot.fromEntities(entities);
      return StockSnapshot(
        stocks ?? old.stocks,
        operations ?? old.operations,
        dividends ?? old.dividends,
        ordering: entities,
      ).entities;
    }, baseRevision: base?.revision);
    return StockSnapshot.fromEntities(
      state.visible,
    ).withRevision(state.revision).recalculated;
  }

  Future<bool> canRecover() => _store.canRecover();
  Future<void> recover() => _store.recover();
  Future<Map<String, dynamic>> recoveryArchive() => _store.recoveryArchive();
  Future<void> importRecoveryArchive(Map<String, dynamic> archive) =>
      _store.importRecoveryArchive(archive);
  Future<Map<String, List<Map<String, dynamic>>>> conflicts() =>
      _store.conflicts();
  Future<StockSnapshot> resolve(String id, String fingerprint) async {
    final state = await _store.resolve(id, fingerprint);
    return StockSnapshot.fromEntities(
      state.visible,
    ).withRevision(state.revision).recalculated;
  }
}
