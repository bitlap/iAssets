import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/stock_search_models.dart';
import '../models/stock_model.dart';

/// 英文名称用于搜索和旧持仓补齐，失败不影响主搜索、报价或证券身份。
class StockNameService {
  static final instance = StockNameService();
  final _cache = <String, (DateTime, String?)>{};
  final _pending = <String, Future<String?>>{};

  Future<StockSearchResult> resolve(StockSearchResult stock) async {
    final english = stock.englishName?.trim().isNotEmpty == true
        ? stock.englishName
        : await _english(stock);
    return StockSearchResult(
      code: stock.code,
      name: stock.originalName,
      englishName: english,
      market: stock.market,
      secid: stock.secid,
    );
  }

  /// 刷新时补齐旧持仓名称，跳过已有名称和自定义股票，只复制名称字段。
  Future<List<StockModel>> fillMissing(List<StockModel> stocks) async {
    final missing = stocks
        .where(
          (stock) =>
              !stock.isCustom && stock.englishName?.trim().isNotEmpty != true,
        )
        .toList();
    if (missing.isEmpty) return stocks;
    final names = <String, String>{};
    for (var offset = 0; offset < missing.length; offset += 3) {
      final results = await Future.wait(
        missing
            .skip(offset)
            .take(3)
            .map(
              (stock) => resolve(
                StockSearchResult(
                  code: stock.symbol,
                  name: stock.originalCompanyName,
                  englishName: stock.englishName,
                  market: stock.marketType,
                  secid: stock.secid,
                ),
              ),
            ),
      );
      for (final result in results) {
        if (result.englishName?.trim().isNotEmpty == true) {
          names[result.secid] = result.englishName!;
        }
      }
    }
    if (names.isEmpty) return stocks;
    return [
      for (final stock in stocks)
        !stock.isCustom &&
                names.containsKey(stock.secid) &&
                stock.englishName?.trim().isNotEmpty != true
            ? stock.copyWith(englishName: names[stock.secid])
            : stock,
    ];
  }

  // 以交易所及后缀核对同一上市证券，不采用模糊搜索的第一项。
  static List<(String, Set<String>)> _identities(StockSearchResult stock) {
    final code = stock.code.toUpperCase();
    return switch (stock.market) {
      'NASDAQ' => [
        (code.replaceAll('.', '-'), {'NMS', 'NGM', 'NCM'}),
      ],
      'NYSE' => [
        (code.replaceAll('.', '-'), {'NYQ'}),
      ],
      'AMEX' => [
        (code.replaceAll('.', '-'), {'ASE', 'PCX', 'BTS', 'BATS'}),
      ],
      'OTCBB' => [
        (code, {'PNK', 'OBB', 'OQX', 'OQB'}),
      ],
      'HK' => [
        ('${code.replaceFirst(RegExp(r'^0(?=\d{4}$)'), '')}.HK', {'HKG'}),
      ],
      '沪A' => [
        ('$code.SS', {'SHH'}),
      ],
      '深A' => [
        ('$code.SZ', {'SHZ'}),
      ],
      'JPX' => [
        ('$code.T', {'JPX'}),
      ],
      'KRX' => [
        ('$code.KS', {'KSC'}),
        ('$code.KQ', {'KOE'}),
      ],
      'LSE' => [
        ('${code.replaceAll('.', '-')}.L', {'LSE'}),
      ],
      _ => [],
    };
  }

  Future<String?> _english(StockSearchResult stock) {
    final cached = _cache[stock.secid];
    final ttl = Duration(minutes: cached?.$2 == null ? 15 : 1440);
    if (cached != null && DateTime.now().difference(cached.$1) < ttl) {
      return Future.value(cached.$2);
    }
    return _pending.putIfAbsent(stock.secid, () async {
      try {
        final name = await _fetch(stock);
        if (_cache.length >= 512) _cache.remove(_cache.keys.first);
        _cache[stock.secid] = (DateTime.now(), name);
        return name;
      } finally {
        _pending.remove(stock.secid);
      }
    });
  }

  Future<String?> _fetch(StockSearchResult stock) async {
    final client = http.Client();
    try {
      for (final (symbol, exchanges) in _identities(stock)) {
        final uri = Uri.https(
          'query1.finance.yahoo.com',
          '/v1/finance/search',
          {
            'q': symbol,
            'quotesCount': '5',
            'newsCount': '0',
            'lang': 'en-US',
            'region': 'US',
          },
        );
        final response = await client
            .get(uri)
            .timeout(const Duration(seconds: 3));
        if (response.statusCode != 200) continue;
        final data = jsonDecode(response.body);
        final quotes = data is Map ? data['quotes'] : null;
        if (quotes is! List) continue;
        for (final row in quotes.whereType<Map>()) {
          if (row['symbol']?.toString().toUpperCase() != symbol ||
              !exchanges.contains(row['exchange']) ||
              !{'EQUITY', 'ETF'}.contains(row['quoteType'])) {
            continue;
          }
          for (final key in ['longname', 'shortname']) {
            final name = row[key];
            if (name is String &&
                name.trim().isNotEmpty &&
                name.length <= 250 &&
                RegExp(r'[A-Za-z]').hasMatch(name) &&
                !RegExp(
                  r'[\u0000-\u001f\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]',
                ).hasMatch(name)) {
              return name.trim();
            }
          }
        }
      }
    } catch (_) {
      // 无英文名、断网、限流或响应改版均保留原名，不进入行情熔断器。
    } finally {
      client.close();
    }
    return null;
  }
}
