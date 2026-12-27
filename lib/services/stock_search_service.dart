import 'dart:convert';

import 'package:assets/utils/market_util.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart';

import '../config/app_config.dart';
import '../models/stock_search_models.dart';
import 'circuit_breaker.dart';

class StockLookupFailure implements Exception {
  const StockLookupFailure(this.status);
  final int status;
}

class StockSearchService {
  static final StockSearchService _instance = StockSearchService._internal();
  factory StockSearchService() => _instance;
  StockSearchService._internal();

  final CircuitBreaker _breaker = CircuitBreaker.stockSearch;
  static const String _searchBaseUrl =
      'https://searchapi.eastmoney.com/api/suggest/get';
  static const String _searchToken = 'D43BF722C8E33BDC906FB84D85E326E8';

  final Map<String, DateTime> _searchCacheTime = {};
  final Map<String, List<StockSearchResult>> _searchCacheValue = {};
  static const Duration _searchCacheTTL = Duration(
    minutes: AppConfig.searchCacheTTLMin,
  );

  int get cooldownRemainingSeconds => _breaker.cooldownRemainingSeconds;

  Future<List<StockSearchResult>> searchStocks(
    String keyword, {
    bool reportErrors = false,
  }) async {
    if (keyword.trim().isEmpty) return [];

    final cachedTime = _searchCacheTime[keyword];
    final cachedResults = _searchCacheValue[keyword];
    if (cachedTime != null &&
        cachedResults != null &&
        DateTime.now().difference(cachedTime) < _searchCacheTTL) {
      debugPrint(
        '[${DateTime.now().toString().substring(11, 19)}][搜索] ===> 缓存命中: $keyword (${cachedResults.length}条)',
      );
      return cachedResults;
    }

    if (_breaker.isInCooldown) {
      debugPrint(
        '[${DateTime.now().toString().substring(11, 19)}][搜索] ===> 冷却期中，跳过搜索: $keyword',
      );
      if (reportErrors && cachedResults == null) {
        throw const StockLookupFailure(429);
      }
      return cachedResults ?? [];
    }

    debugPrint(
      '[${DateTime.now().toString().substring(11, 19)}][搜索] ===> 搜索: $keyword',
    );
    Client? client;
    try {
      final uri = Uri.parse(
        '$_searchBaseUrl?input=${Uri.encodeComponent(keyword)}'
        '&type=14&token=$_searchToken&count=20',
      );

      client = Client();
      final response = await client
          .get(uri)
          .timeout(Duration(seconds: AppConfig.httpTimeoutSec));
      client.close();
      client = null;

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        _breaker.onSuccess();
        var results = _parseSearchResults(data);
        // 东方财富以 BRK_B 表示类别股，界面和腾讯使用 BRK.B。
        // 先保留原始搜索，避免影响其他市场中本来就含点号的代码。
        if (results.isEmpty &&
            RegExp(r'^[A-Za-z][A-Za-z0-9]*\.[A-Za-z0-9]+$')
                .hasMatch(keyword.trim())) {
          results = await searchStocks(
            keyword.trim().replaceAll('.', '_'),
            reportErrors: reportErrors,
          );
        }
        _searchCacheTime[keyword] = DateTime.now();
        _searchCacheValue[keyword] = results;
        debugPrint(
          '[${DateTime.now().toString().substring(11, 19)}][搜索] ===> 搜索成功: $keyword -> ${results.length}条结果',
        );
        return results;
      }
      debugPrint(
        '[${DateTime.now().toString().substring(11, 19)}][搜索] ===> HTTP ${response.statusCode}',
      );
      if (response.statusCode == 429 || response.statusCode >= 500) {
        _breaker.onFailure();
      }
      if (reportErrors) throw StockLookupFailure(response.statusCode);
      return [];
    } on StockLookupFailure {
      rethrow;
    } catch (e) {
      client?.close();
      debugPrint(
        '[${DateTime.now().toString().substring(11, 19)}][搜索] ===> 搜索失败: $e',
      );
      _breaker.onFailure();
      if (reportErrors) rethrow;
      return [];
    }
  }

  List<StockSearchResult> _parseSearchResults(Map<String, dynamic> data) {
    final results = <StockSearchResult>[];
    final seenSecids = <String>{};
    final quoteList = data['QuotationCodeTable']?['Data'];
    if (quoteList == null) return results;

    for (final item in quoteList) {
      final rawCode = item['Code']?.toString() ?? '';
      final code = rawCode.replaceAll('_', '.');
      final name = item['Name']?.toString() ?? '';
      final secid = item['QuoteID']?.toString() ?? '';

      if (seenSecids.contains(secid)) continue;

      final securityType = MarketUtil.marketFromProvider(
        item['SecurityTypeName']?.toString() ?? '',
        exchange: item['JYS']?.toString() ?? '',
        secid: secid,
      );
      if (!MarketUtil.supportMarket(securityType)) {
        debugPrint(
          '[${DateTime.now().toString().substring(11, 19)}][搜索] ===> 不支持的股票市场: $securityType',
        );
        continue;
      }
      if (secid.isNotEmpty && code.isNotEmpty) {
        seenSecids.add(secid);
        results.add(
          StockSearchResult(
            code: code,
            name: name,
            market: securityType,
            secid: secid,
          ),
        );
      }
    }

    return results;
  }
}
