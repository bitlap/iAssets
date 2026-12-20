import 'closed_position.dart';
import 'stock_ledger.dart';
import 'replicated_document.dart';

import 'package:flutter/foundation.dart';

import '../../utils/custom_stock_image.dart';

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
    Future<String> Function(String, String)? readReplica,
    Future<String> Function(String)? readCloudLegacy,
  }) {
    _readCloudLegacy = readCloudLegacy;
    _store = ReplicatedFileStore(
      directory,
      stockStateFile,
      cloudDirectory: cloudDirectory,
      onCloudError: onCloudError,
      deviceIdentity: deviceIdentity,
      writeReplica: writeReplica,
      readReplica: readReplica,
      validateEntities: (entities) {
        StockSnapshot.fromEntities(entities);
        StockLedger.validate(entities);
      },
      readLegacy: _legacy,
      mergeDocuments: StockLedger.merge,
      beforeUpdate: StockLedger.validateChange,
      conflictError: (doc) =>
          doc.records.keys.any(
            (id) => id.startsWith('operation/') && doc.needsResolution(id),
          )
          ? const StockTradeConflictException()
          : const SyncConflictException(),
      compatibilityFiles: (entities, revision) {
        final snapshot = StockSnapshot.fromEntities(entities)
            .withRevision(revision)
            .recalculated;
        return {
          stocksFile: stocksToJson(snapshot.stocks),
          recordsFile: recordsToJson(snapshot.operations),
          dividendRecordsFile: dividendRecordsToJson(snapshot.dividends),
        };
      },
    );
  }
  final String directory;
  Future<String> Function(String)? _readCloudLegacy;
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
      final content =
          source == _store.cloudDirectory && _readCloudLegacy != null
          ? await _readCloudLegacy!(name)
          : await File('$source/$name').readAsString();
      final raw = jsonDecode(content);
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
    var state = await _store.read();
    final snapshot = StockSnapshot.fromEntities(state.visible);
    final images = <String, String>{};
    for (final stock in snapshot.stocks) {
      if (!stock.isCustom ||
          stock.customLogo != null ||
          stock.customLogoSpecified) {
        continue;
      }
      final file = File(
        '$directory/logos/${Uri.encodeComponent(stock.symbol.toUpperCase())}.png',
      );
      if (!await file.exists()) continue;
      try {
        if (await file.length() > CustomStockImage.maxSourceBytes) {
          throw const FormatException('Invalid custom stock image size');
        }
        images['stock/${Uri.encodeComponent(stock.positionKey)}'] =
            await CustomStockImage.encode(await file.readAsBytes());
      } catch (error) {
        // 单张旧图片不可用不应阻断金额读取；原文件保留，不用占位图覆盖。
        debugPrint(
          '[Stock image] Local migration unavailable: ${error.runtimeType}',
        );
      }
    }
    if (images.isNotEmpty) {
      state = await _store.update(
        (entities) => {
          ...entities,
          for (final e in images.entries)
            e.key: {
              ...(entities[e.key] as Map).cast<String, Object?>(),
              'data': {
                ...((entities[e.key] as Map)['data'] as Map)
                    .cast<String, Object?>(),
                'customLogo': e.value,
              },
            },
        },
        baseRevision: state.revision,
      );
    }
    return StockSnapshot.fromEntities(state.visible)
        .withRevision(state.revision)
        .recalculated;
  }

  /// 名称查询可能耗时，只修改当前仍存在且缺少英文名的证券。
  Future<StockSnapshot> fillEnglishNames(Map<String, String> names) async {
    final state = await _store.update((entities) {
      final updated = Map.of(entities);
      for (final entry in entities.entries) {
        if (!entry.key.startsWith('stock/')) continue;
        final entity = (entry.value as Map).cast<String, Object?>();
        final data = (entity['data'] as Map).cast<String, Object?>();
        final name = names[data['secid']];
        if (name == null ||
            name.trim().isEmpty ||
            data['isCustom'] == true ||
            (data['englishName'] as String?)?.trim().isNotEmpty == true) {
          continue;
        }
        updated[entry.key] = {
          ...entity,
          'data': {...data, 'englishName': name},
        };
      }
      return updated;
    });
    return StockSnapshot.fromEntities(state.visible)
        .withRevision(state.revision)
        .recalculated;
  }

  Future<StockSnapshot> save(
    List<StockModel>? stocks,
    Map<String, List<OperationRecord>>? operations,
    Map<String, List<DividendRecord>>? dividends, {
    List<ClosedPosition>? closed,
    StockSnapshot? base,
  }) async {
    final state = await _store.update((entities) {
      final old = StockSnapshot.fromEntities(entities);
      return StockSnapshot(
        stocks?.map((stock) {
              // 旧格式备份没有图片字段时，不清除本机已保存的同一自定义股票图片。
              if (!stock.isCustom ||
                  stock.customLogo != null ||
                  stock.customLogoSpecified) {
                return stock;
              }
              final existing = old.stocks
                  .where(
                    (s) => s.isCustom && s.positionKey == stock.positionKey,
                  )
                  .firstOrNull;
              return existing == null
                  ? stock
                  : stock.copyWith(
                      customLogo: existing.customLogo,
                      customLogoSpecified:
                          existing.customLogoSpecified ||
                          existing.customLogo != null,
                    );
            }).toList() ??
            old.stocks,
        operations ?? old.operations,
        dividends ?? old.dividends,
        closed: closed ?? old.closed,
        ordering: entities,
      ).entities;
    }, baseRevision: base?.revision);
    return StockSnapshot.fromEntities(state.visible)
        .withRevision(state.revision)
        .recalculated;
  }

  Future<bool> canRecover() => _store.canRecover();
  Future<void> recover() => _store.recover();
  Future<Map<String, dynamic>> recoveryArchive() => _store.recoveryArchive();
  Future<void> importRecoveryArchive(Map<String, dynamic> archive) =>
      _store.importRecoveryArchive(archive);
  Future<Map<String, List<Map<String, dynamic>>>> conflicts({
    bool unresolvedOnly = false,
  }) => _store.conflicts(unresolvedOnly: unresolvedOnly);
  Future<StockSnapshot> resolve(String id, String fingerprint) async {
    final state = await _store.resolve(id, fingerprint);
    return StockSnapshot.fromEntities(state.visible)
        .withRevision(state.revision)
        .recalculated;
  }
}
