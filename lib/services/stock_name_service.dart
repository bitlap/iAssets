import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/stock_search_models.dart';
import '../models/stock_model.dart';
import '../utils/retry_after.dart';
import '../utils/stock_name.dart';

/// 英文名称用于搜索和旧持仓补齐，失败不影响主搜索、报价或证券身份。
class StockNameService {
  static final instance = StockNameService();
  static const maxConcurrent = 2;
  static const maxWaitAfterQuotes = Duration(milliseconds: 500);
  final DateTime Function() _now;
  StockNameService({DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  final _cache = <String, (DateTime, String?)>{};
  final _pending = <String, Future<String?>>{};
  final _waiting = Queue<Completer<bool>>();
  final _starts = Queue<DateTime>();
  int _active = 0;
  Timer? _wakeUp;
  DateTime? _blockedUntil;

  // 按实际 HTTP 请求计数，韩股切换交易所也要重新排队。
  Future<bool> _acquire() {
    final ticket = Completer<bool>();
    _waiting.add(ticket);
    _dispatch();
    return ticket.future;
  }

  void _dispatch() {
    final now = _now();
    if (!usesEnglishStockNames || _blockedUntil?.isAfter(now) == true) {
      _wakeUp?.cancel();
      _wakeUp = null;
      while (_waiting.isNotEmpty) {
        _waiting.removeFirst().complete(false);
      }
      return;
    }
    const window = Duration(seconds: 1);
    while (_starts.isNotEmpty && now.difference(_starts.first) >= window) {
      _starts.removeFirst();
    }
    while (_active < maxConcurrent && _waiting.isNotEmpty) {
      if (_starts.length >= 3) {
        _wakeUp ??= Timer(_starts.first.add(window).difference(now), () {
          _wakeUp = null;
          _dispatch();
        });
        return;
      }
      _active++;
      _starts.add(now);
      _waiting.removeFirst().complete(true);
    }
  }

  void _coolDown(String? retryAfter) {
    final now = _now();
    final until =
        retryAfterDate(retryAfter, now) ?? now.add(const Duration(minutes: 15));
    if (_blockedUntil == null || until.isAfter(_blockedUntil!)) {
      _blockedUntil = until;
    }
  }

  static final _han = RegExp(r'\p{Script=Han}', unicode: true);

  /// Search rows keep their height while the exchange-checked name is pending.
  /// Reading this during build never enqueues a request.
  String searchLabel(StockSearchResult stock, {bool finished = false}) {
    if (!usesEnglishStockNames ||
        stock.englishName?.trim().isNotEmpty == true) {
      return stock.name;
    }
    final cached = _cached(stock.secid);
    if (cached != null) return cached.$2 ?? stock.originalName;
    if (finished ||
        !_han.hasMatch(stock.originalName) ||
        _identities(stock).isEmpty) {
      return stock.originalName;
    }
    return '…';
  }

  Future<StockSearchResult> resolve(StockSearchResult stock) async {
    if (!usesEnglishStockNames) return stock;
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
  Future<List<StockModel>> fillMissing(List<StockModel> stocks) async =>
      _applyNames(stocks, await lookupMissingNames(stocks));

  Future<Map<String, String>> lookupMissingNames(
    List<StockModel> stocks,
  ) async {
    if (!usesEnglishStockNames) return const {};
    final missing = stocks
        .where(
          (stock) =>
              !stock.isCustom && stock.englishName?.trim().isNotEmpty != true,
        )
        .toList();
    final names = <String, String>{};
    for (var offset = 0; offset < missing.length; offset += maxConcurrent) {
      if (!usesEnglishStockNames) break;
      final results = await Future.wait(
        missing
            .skip(offset)
            .take(maxConcurrent)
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
    return names;
  }

  // 行情先返回时只合并已就绪的名称，慢请求完成后仅更新缓存。
  List<StockModel> applyCachedNames(List<StockModel> stocks) {
    final names = <String, String>{};
    for (final stock in stocks) {
      if (stock.isCustom || stock.englishName?.trim().isNotEmpty == true) {
        continue;
      }
      final name = _cached(stock.secid)?.$2;
      if (name != null) names[stock.secid] = name;
    }
    return _applyNames(stocks, names);
  }

  List<StockModel> _applyNames(
    List<StockModel> stocks,
    Map<String, String> names,
  ) {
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

  /// Report readers may reuse a verified name but never start a lookup.
  String? cachedEnglishName(String secid) => _cached(secid)?.$2;

  (DateTime, String?)? _cached(String secid) {
    final cached = _cache[secid];
    final ttl = Duration(minutes: cached?.$2 == null ? 15 : 1440);
    return cached != null && _now().difference(cached.$1) < ttl ? cached : null;
  }

  Future<String?> _english(StockSearchResult stock) {
    final cached = _cached(stock.secid);
    if (cached != null) return Future.value(cached.$2);
    return _pending.putIfAbsent(stock.secid, () async {
      try {
        final name = await _fetch(stock);
        if (_cache.length >= 512) _cache.remove(_cache.keys.first);
        _cache[stock.secid] = (_now(), name);
        return name;
      } on _LookupSkipped {
        // 切回简体中文或冷却期间跳过的证券不写入空结果缓存。
        return null;
      } finally {
        _pending.remove(stock.secid);
      }
    });
  }

  Future<String?> _fetch(StockSearchResult stock) async {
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
        if (!await _acquire()) throw const _LookupSkipped();
        final http.Response response;
        http.Client? client;
        try {
          if (!usesEnglishStockNames) throw const _LookupSkipped();
          client = http.Client();
          response = await client.get(uri).timeout(const Duration(seconds: 3));
          if (response.statusCode == 429) {
            _coolDown(retryAfterHeader(response.headers));
            throw const _LookupSkipped();
          }
        } finally {
          client?.close();
          _active--;
          _dispatch();
        }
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
    } on _LookupSkipped {
      rethrow;
    } catch (_) {
      // 无英文名、断网或响应改版均保留原名，不进入行情熔断器。
    }
    return null;
  }
}

class _LookupSkipped implements Exception {
  const _LookupSkipped();
}
