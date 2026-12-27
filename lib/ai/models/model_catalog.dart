import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/research_agent.dart';

/// Offline snapshot of models.dev, the catalog used by OpenCode.
class CatalogModel {
  CatalogModel(List row)
    : provider = row[0],
      vendor = row[1],
      id = row[2],
      name = row[3],
      protocol = ModelProtocol.values.byName(row[4]),
      endpoint = row[5],
      text = row[6];

  final String provider, vendor, id, name, endpoint;
  final ModelProtocol protocol;
  final bool text;
  late final String search = '$provider/$id $vendor $name'.toLowerCase();

  static List<CatalogModel> parse(String data) => [
    for (final row in jsonDecode(data)) CatalogModel(row),
  ];

  // The bundled snapshot is fixed for this build. Share a single parse across
  // picker visits and allow retry if the asset could not be loaded.
  static List<CatalogModel>? _models;
  static Future<List<CatalogModel>>? _catalog;
  static Future<List<CatalogModel>> load() async =>
      _models ??= await (_catalog ??= _read().catchError((Object e) {
        _catalog = null;
        throw e;
      }));
  static Future<List<CatalogModel>> _read() async {
    final data = await rootBundle.loadString('assets/explore/models.json');
    return List.unmodifiable(await compute(parse, data));
  }
}
