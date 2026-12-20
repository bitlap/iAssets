import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

const String stocksFile = 'stocks.json';
const String recordsFile = 'records.json';
const String dividendRecordsFile = 'dividend_records.json';
const String profitHistoryFile = 'profit_history.json';
const String dailyProfitFile = 'profit_history_daily.json';
const String intradayProfitFile = 'profit_history_intraday.json';
const String settingsFile = 'settings.json';
const String assetStateFile = 'asset_state.json';
const String assetsFile = 'assets.json';
const String exchangeRatesFile = 'exchange_rates.json';
const String todayBaselineFile = 'today_baseline.json';

String localFilePath(String localPath, String name) => '$localPath/$name';

Future<List<Map<String, dynamic>>> readJson(
  String localPath,
  String name,
) async {
  final file = File(localFilePath(localPath, name));
  final kind = await FileSystemEntity.type(file.path, followLinks: false);
  if (kind == FileSystemEntityType.notFound) {
    debugPrint(
      '[${DateTime.now().toString().substring(11, 19)}][本地] ===> 文件不存在: $name',
    );
    return [];
  }
  if (kind != FileSystemEntityType.file) {
    throw FileSystemException('Invalid storage source', file.path);
  }
  try {
    final list = jsonDecode(await file.readAsString()) as List;
    return list.map((e) => (e as Map).cast<String, dynamic>()).toList();
  } catch (e) {
    debugPrint(
      '[${DateTime.now().toString().substring(11, 19)}][本地] ===> 读取文件失败: $name - $e',
    );
    if (e is FormatException) rethrow;
    if (e is FileSystemException) rethrow;
    throw const FormatException('Invalid stored JSON structure');
  }
}

Future<void> writeJson(
  String localPath,
  String name,
  List<Map> data, {
  bool requireSuccess = false,
}) async {
  final file = File(localFilePath(localPath, name));
  try {
    if (requireSuccess) {
      // 先写入临时文件，再原子替换，避免替换失败时损坏原资产文件。
      final pending = File(
        '${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
      );
      var committed = false;
      try {
        await pending.writeAsString(jsonEncode(data), flush: true);
        await pending.rename(file.path);
        committed = true;
      } finally {
        if (!committed && await pending.exists()) await pending.delete();
      }
    } else {
      await file.writeAsString(jsonEncode(data));
    }
  } catch (e) {
    debugPrint(
      '[${DateTime.now().toString().substring(11, 19)}][本地] ===> 写入文件失败: $name - $e',
    );
    if (requireSuccess) rethrow;
  }
}
