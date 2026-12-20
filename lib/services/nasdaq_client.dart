import 'dart:convert';

import 'package:http/http.dart' as http;

import 'public_data_client.dart';

/// 派息与拆股日历分别统计服务故障。
class NasdaqClient {
  static const budget = Duration(seconds: 4);
  final PublicDataClient _data;
  bool get isInCooldown => _data.isInCooldown;
  NasdaqClient(http.Client client, DateTime Function() clock)
    : _data = PublicDataClient(client, clock, 'Nasdaq');

  Future<Map<String, dynamic>> get(
    String path, {
    String? assetClass,
    String? date,
    Duration timeout = budget,
  }) => _data.read<Map<String, dynamic>>(
    Uri.https(
      'api.nasdaq.com',
      path,
      date != null
          ? {'date': date}
          : assetClass == null
          ? null
          : {'assetclass': assetClass},
    ),
    timeout: timeout,
    accept: 'application/json',
    onNotFound: assetClass == null ? null : const {'data': null},
    parse: (bytes) {
      final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      if (!json.containsKey('data') ||
          (assetClass == null && json['data'] == null)) {
        throw const FormatException('Missing Nasdaq data');
      }
      return json;
    },
  );
}
