import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/dividend_announcement.dart';
import '../models/stock_model.dart';
import '../utils/currency_util.dart';
import '../utils/market_util.dart';

/// 仅访问无需账号的公开数据；供应商变更或阻断时返回不可用，不推算公告。
/// Yahoo 使用页面公开的结构化响应，不获取 crumb、登录 cookie 或绕过认证。
class DividendAnnouncementService {
  final http.Client _client;
  final DateTime Function() _clock;
  final Map<String, DividendAnnouncementResult> _cache = {};
  final Map<String, DateTime> _cacheTime = {};
  final Map<String, Future<DividendAnnouncementResult>> _pending = {};
  final _updates =
      StreamController<(String, DividendAnnouncementResult)>.broadcast();
  Stream<(String, DividendAnnouncementResult)> get updates => _updates.stream;
  DividendAnnouncementService({http.Client? client, DateTime Function()? clock})
    : _client = client ?? http.Client(),
      _clock = clock ?? DateTime.now;

  void dispose() {
    _updates.close();
    _client.close();
  }

  static String securityKey(StockModel stock) =>
      '${stock.marketType}/${stock.symbol}/${stock.secid}';

  /// 首帧可直接使用有效结果，即使该证券正在后台强制刷新。
  DividendAnnouncementResult? cached(StockModel stock) {
    final key = securityKey(stock);
    final time = _cacheTime[key];
    if (time == null || _clock().difference(time) >= const Duration(hours: 6)) {
      return null;
    }
    return _cache[key];
  }

  Future<DividendAnnouncementResult> fetch(
    StockModel stock, {
    bool force = false,
  }) async {
    final key = securityKey(stock);
    if (_pending[key] case final pending?) return pending;
    if (!force) {
      if (cached(stock) case final hit?) return hit;
    }
    final requestedAt = _clock();
    final pending = _fetch(stock).then((result) {
      if (result.status == DividendSourceStatus.failed &&
          _cache[key]?.announcements.isNotEmpty == true) {
        return DividendAnnouncementResult(
          _cache[key]!.announcements,
          DividendSourceStatus.cached,
          requestedAt: _cache[key]!.requestedAt,
        );
      }
      if (result.status == DividendSourceStatus.available ||
          result.status == DividendSourceStatus.empty) {
        result = DividendAnnouncementResult(
          result.announcements,
          result.status,
          requestedAt: requestedAt,
        );
      }
      if (result.status != DividendSourceStatus.failed) {
        _cache[key] = result;
        _cacheTime[key] = _clock();
        if (!_updates.isClosed) _updates.add((key, result));
      }
      return result;
    });
    _pending[key] = pending;
    try {
      return await pending;
    } finally {
      _pending.remove(key);
    }
  }

  Future<DividendAnnouncementResult> _fetch(StockModel stock) async {
    if (stock.isCustom) {
      return const DividendAnnouncementResult(
        [],
        DividendSourceStatus.unsupported,
      );
    }
    try {
      if ({
        MarketUtil.exchangeSH,
        MarketUtil.exchangeSZ,
        MarketUtil.exchangeBJ,
        MarketUtil.searchMarketCN,
      }.contains(stock.marketType)) {
        return _result(await _eastMoney(stock, hk: false));
      }
      if ({
        MarketUtil.exchangeHK,
        MarketUtil.searchMarketHK,
      }.contains(stock.marketType)) {
        try {
          final rows = await _eastMoney(stock, hk: true);
          if (rows.isNotEmpty) return _result(rows);
        } catch (_) {
          /* 单一来源不可用时继续查询同一证券的公开页面。 */
        }
      }
      if (MarketUtil.isUSMarket(stock.marketType) &&
          stock.marketType != MarketUtil.exchangeOTCBB) {
        // 交易所不能区分普通股与 ETF；分别查询，避免漏查 ETF 资产类型。
        for (final assetClass in ['stocks', 'etf']) {
          try {
            final rows = await _nasdaq(stock, assetClass: assetClass);
            if (rows.isNotEmpty) return _result(rows);
          } catch (_) {
            /* 单一资产类型失败不阻断其他类型和带身份校验的备用源。 */
          }
        }
      }
      final symbols = yahooSymbols(stock);
      if (symbols.isEmpty) {
        return const DividendAnnouncementResult(
          [],
          DividendSourceStatus.unsupported,
        );
      }
      for (final symbol in symbols) {
        final response = await _client
            .get(
              Uri.https('finance.yahoo.com', '/quote/$symbol/'),
              headers: const {
                'User-Agent': 'Mozilla/5.0',
                'Accept': 'text/html',
              },
            )
            .timeout(const Duration(seconds: 12));
        if (response.statusCode == 404) continue;
        if (response.statusCode != 200) {
          throw const FormatException('Dividend source unavailable');
        }
        final rows = parseYahooPage(
          response.body,
          stock: stock,
          providerSymbol: symbol,
          fetchedAt: _clock(),
        );
        if (rows != null) return _result(rows);
      }
      return const DividendAnnouncementResult([], DividendSourceStatus.failed);
    } catch (_) {
      return const DividendAnnouncementResult([], DividendSourceStatus.failed);
    }
  }

  // 保留公告原文。仅在没有原文时按原币展示每笔金额，不推测未知币种。
  String _component(DividendAnnouncement row) {
    if (row.description != null) return row.description!;
    final amount = row.amount;
    if (amount == null || !amount.isFinite) return '—';
    // 合并后说明是各笔金额的唯一记录，不能把不同的组成舍入成同一数值。
    final text = CurrencyUtil.formatExactDecimal(amount, grouped: false);
    final currency = row.currency;
    return currency == null
        ? text
        : CurrencyUtil.moneyFromNumericText(text, currency);
  }

  DividendAnnouncementResult _result(List<DividendAnnouncement> rows) {
    // 只保留可定位日期的有效事件；相同来源重复返回时只展示一次。
    final unique = <String, DividendAnnouncement>{};
    for (final row in rows) {
      if (row.calendarDate == null) continue;
      final previous = unique[row.id];
      if (previous != null &&
          (previous.amount != row.amount ||
              previous.currency != row.currency ||
              previous.paymentDate != row.paymentDate)) {
        // 同期数据冲突或包含不同现金组成时，不丢掉一项后冒充完整金额。
        unique[row.id] = DividendAnnouncement(
          symbol: row.symbol,
          source: row.source,
          sourceUrl: row.sourceUrl,
          fetchedAt: row.fetchedAt,
          exDate: row.exDate,
          paymentDate: previous.paymentDate == row.paymentDate
              ? row.paymentDate
              : null,
          declaredDate: row.declaredDate,
          currency: previous.currency == row.currency ? row.currency : null,
          description: '${_component(previous)} / ${_component(row)}',
        );
      } else {
        unique.putIfAbsent(row.id, () => row);
      }
    }
    return DividendAnnouncementResult(
      unique.values.toList()
        ..sort((a, b) => b.calendarDate!.compareTo(a.calendarDate!)),
      unique.isEmpty
          ? DividendSourceStatus.empty
          : DividendSourceStatus.available,
    );
  }

  static List<String> yahooSymbols(StockModel stock) {
    final code = stock.symbol;
    if (!RegExp(r'^[A-Za-z0-9.^=-]+$').hasMatch(code)) return [];
    switch (stock.marketType) {
      case MarketUtil.exchangeHK:
      case MarketUtil.searchMarketHK:
        return ['${code.replaceFirst(RegExp(r'^0(?=\d{4}$)'), '')}.HK'];
      case MarketUtil.exchangeJPX:
      case MarketUtil.searchMarketJP:
        return ['$code.T'];
      case MarketUtil.exchangeKRX:
      case MarketUtil.searchMarketKR:
        return ['$code.KS', '$code.KQ'];
      case MarketUtil.exchangeLSE:
      case MarketUtil.searchMarketUK:
        return ['${code.replaceAll('.', '-')}.L'];
      case MarketUtil.exchangeNASDAQ:
      case MarketUtil.exchangeNYSE:
      case MarketUtil.exchangeAMEX:
      case MarketUtil.searchMarketUS:
      case MarketUtil.exchangeOTCBB:
      case MarketUtil.searchMarketPink:
        return [code.replaceAll('.', '-')];
      default:
        return [];
    }
  }

  Future<List<DividendAnnouncement>> _nasdaq(
    StockModel stock, {
    required String assetClass,
  }) async {
    final response = await _client
        .get(
          Uri.https('api.nasdaq.com', '/api/quote/${stock.symbol}/dividends', {
            'assetclass': assetClass,
          }),
          headers: const {
            'User-Agent': 'Mozilla/5.0',
            'Accept': 'application/json',
            'Referer': 'https://www.nasdaq.com/',
          },
        )
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw const FormatException('Nasdaq unavailable');
    }
    return parseNasdaq(
      jsonDecode(response.body) as Map<String, dynamic>,
      symbol: stock.symbol,
      fetchedAt: _clock(),
      assetClass: assetClass,
    );
  }

  static List<DividendAnnouncement> parseNasdaq(
    Map<String, dynamic> json, {
    required String symbol,
    required DateTime fetchedAt,
    String assetClass = 'stocks',
  }) {
    final rows = json['data']?['dividends']?['rows'] as List? ?? [];
    return [
      for (final row in rows)
        if (row['type'] == 'Cash' &&
            _date(row['exOrEffDate'], us: true) != null)
          DividendAnnouncement(
            symbol: symbol,
            source: 'Nasdaq',
            sourceUrl:
                'https://www.nasdaq.com/market-activity/$assetClass/${symbol.toLowerCase()}/dividend-history',
            fetchedAt: fetchedAt,
            exDate: _date(row['exOrEffDate'], us: true),
            paymentDate: _date(row['paymentDate'], us: true),
            declaredDate: _date(row['declarationDate'], us: true),
            amount: _number(row['amount']),
            currency:
                row['currency'] == 'USD' ||
                    (row['currency'] == null &&
                        row['amount'] is String &&
                        (row['amount'] as String).startsWith(r'$'))
                ? 'USD'
                : null,
          ),
    ];
  }

  Future<List<DividendAnnouncement>> _eastMoney(
    StockModel stock, {
    required bool hk,
  }) async {
    if (!RegExp(r'^\d{5,6}$').hasMatch(stock.symbol)) {
      throw const FormatException('Invalid security code');
    }
    final params = {
      'reportName': hk ? 'RPT_HKF10_MAIN_DIVBASIC' : 'RPT_SHAREBONUS_DET',
      'columns': 'ALL',
      'filter': '(SECURITY_CODE="${stock.symbol}")',
      'pageSize': '100',
      'pageNumber': '1',
      'sortColumns': 'NOTICE_DATE',
      'sortTypes': '-1',
    };
    final response = await _client
        .get(
          Uri.https(
            hk ? 'datacenter.eastmoney.com' : 'datacenter-web.eastmoney.com',
            hk ? '/securities/api/data/v1/get' : '/api/data/v1/get',
            params,
          ),
          headers: const {'User-Agent': 'Mozilla/5.0'},
        )
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw const FormatException('Eastmoney unavailable');
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    if (json['success'] != true) {
      throw const FormatException('Eastmoney rejected query');
    }
    return parseEastMoney(
      json,
      symbol: stock.symbol,
      hk: hk,
      fetchedAt: _clock(),
    );
  }

  static List<DividendAnnouncement> parseEastMoney(
    Map<String, dynamic> json, {
    required String symbol,
    required bool hk,
    required DateTime fetchedAt,
  }) {
    final result = <DividendAnnouncement>[];
    for (final row in json['result']?['data'] as List? ?? []) {
      if (row['SECURITY_CODE'] != symbol) continue;
      if (hk
          ? row['IS_BFP']?.toString() != '0'
          : row['ASSIGN_PROGRESS'] != '实施分配') {
        continue;
      }
      final exDate = _date(row['EX_DIVIDEND_DATE']);
      final payDate = hk ? _date(row['DIVIDEND_DATE']) : _date(row['PAY_DATE']);
      if (exDate == null && payDate == null) continue;
      double? amount;
      String? currency;
      final description = row['PLAN_EXPLAIN'] as String?;
      if (hk) {
        // 多币种、实物分派和复杂方案不猜金额；保留方案原文供核验。
        final match = RegExp(
          r'^每股派(港币|人民币|美元|港元|美金)([\d.]+)元?$',
        ).firstMatch(description ?? '');
        if (match != null) {
          amount = _number(match[2]);
          currency = switch (match[1]) {
            '港币' || '港元' => 'HKD',
            '人民币' => 'CNY',
            _ => 'USD',
          };
        }
      } else {
        // 东方财富现金分红字段单位为每十股，不是每股。
        final perTen = _number(row['PRETAX_BONUS_RMB']);
        amount = perTen == null ? null : perTen / 10;
        currency = 'CNY';
      }
      result.add(
        DividendAnnouncement(
          symbol: symbol,
          source: 'Eastmoney',
          sourceUrl: hk
              ? 'https://emweb.securities.eastmoney.com/PC_HKF10/pages/home/index.html?code=$symbol&type=web&color=w#/corporateEvents'
              : 'https://data.eastmoney.com/yjfp/detail/$symbol.html',
          fetchedAt: fetchedAt,
          exDate: exDate,
          paymentDate: payDate,
          declaredDate: _date(row['NOTICE_DATE']),
          amount: amount,
          currency: currency,
          description: description,
        ),
      );
    }
    return result;
  }

  /// null 表示页面无法验证；空列表表示同一证券的日历明确没有派息。
  static List<DividendAnnouncement>? parseYahooPage(
    String html, {
    required StockModel stock,
    required String providerSymbol,
    required DateTime fetchedAt,
  }) {
    for (final script in RegExp(
      r'<script\b([^>]*)>([\s\S]*?)</script>',
      caseSensitive: false,
    ).allMatches(html)) {
      if (!script[1]!.contains('data-sveltekit-fetched') ||
          !script[1]!.contains('quoteSummary')) {
        continue;
      }
      try {
        final envelope = jsonDecode(script[2]!);
        final body = jsonDecode(envelope['body'] as String);
        final results = body['quoteSummary']?['result'] as List?;
        if (results == null || results.isEmpty) continue;
        final data = results.first;
        if (data['price']?['symbol'] != providerSymbol ||
            data['calendarEvents'] is! Map) {
          continue;
        }
        final events = data['calendarEvents'];
        final exDate = _unix(events['exDividendDate']?['raw']);
        final payDate = _unix(events['dividendDate']?['raw']);
        if (exDate == null && payDate == null) return [];
        final stats = data['defaultKeyStatistics'];
        // 上一期金额只有与本期除息日完全对应时才可使用；不按频率推算。
        final lastExDate = _unix(stats?['lastDividendDate']?['raw']);
        final amount = exDate != null && lastExDate == exDate
            ? _number(stats?['lastDividendValue']?['raw'])
            : null;
        final rawCurrency = data['price']?['currency'];
        final currency = rawCurrency == 'GBp' || rawCurrency == 'GBX'
            ? null
            : rawCurrency is String &&
                  RegExp(r'^[A-Z]{3}$').hasMatch(rawCurrency)
            ? rawCurrency
            : null;
        return [
          DividendAnnouncement(
            symbol: stock.symbol,
            source: 'Yahoo Finance',
            sourceUrl: 'https://finance.yahoo.com/quote/$providerSymbol/',
            fetchedAt: fetchedAt,
            exDate: exDate,
            paymentDate: payDate,
            // 便士报价并不证明股息也按便士给出；币种不确定时不生成金额估算。
            amount: rawCurrency == 'GBp' || rawCurrency == 'GBX'
                ? null
                : amount,
            currency: currency,
          ),
        ];
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  static double? _number(dynamic value) {
    final parsed = value is num
        ? value.toDouble()
        : value is String
        ? double.tryParse(value.replaceAll(RegExp(r'[$,]'), '').trim())
        : null;
    return parsed != null && parsed.isFinite && parsed > 0 ? parsed : null;
  }

  static DateTime? _unix(dynamic value) {
    if (value is! num || !value.isFinite || value <= 0) return null;
    final date = DateTime.fromMillisecondsSinceEpoch(
      (value * 1000).round(),
      isUtc: true,
    );
    return date.year >= 1970 && date.year <= 2100
        ? DateTime(date.year, date.month, date.day)
        : null;
  }

  static DateTime? _date(dynamic value, {bool us = false}) {
    if (value is! String) return null;
    final match = RegExp(
      us
          ? r'^(\d{1,2})/(\d{1,2})/(\d{4})'
          : r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})',
    ).firstMatch(value);
    if (match == null) return null;
    final parts = [for (var i = 1; i <= 3; i++) int.parse(match[i]!)];
    final year = us ? parts[2] : parts[0],
        month = us ? parts[0] : parts[1],
        day = us ? parts[1] : parts[2];
    if (year < 1970 || year > 2100) return null;
    final date = DateTime(year, month, day);
    return date.year == year && date.month == month && date.day == day
        ? date
        : null;
  }
}
