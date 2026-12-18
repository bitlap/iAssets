import 'dart:async';
import 'dart:convert';
import 'package:decimal/decimal.dart';
import 'package:http/http.dart' as http;
import '../models/dividend_announcement.dart';
import '../models/stock_model.dart';
import '../utils/currency_util.dart';
import '../utils/market_util.dart';
import 'dividend_enrichment.dart';
import 'etf_issuer_service.dart';
import 'nasdaq_client.dart';
import 'public_data_client.dart';
import 'public_request_queue.dart';
import 'yahoo_dividend_chart.dart';

/// 仅访问无需账号的公开数据；供应商变更或阻断时返回不可用，不推算公告。
/// Yahoo 使用公开页面和 Chart 派息事件，不获取 crumb、登录 cookie 或绕过认证。
class DividendAnnouncementService {
  final http.Client _client;
  final DateTime Function() _clock;
  final Map<String, DividendAnnouncementResult> _cache = {};
  final Map<String, DateTime> _expires = {};
  late final _issuers = EtfIssuerService(_client, _clock);
  late final _chart = YahooDividendChart(_client, _clock);
  late final _nasdaq = NasdaqClient(_client, _clock);
  late final _cashData = PublicDataClient(_client, _clock, 'Eastmoney F10');
  late final _cashQueue = PublicRequestQueue(
    _clock,
    () => _cashData.isInCooldown,
  );
  late final _cashDays = PublicLookup<List<DividendAnnouncement>>(_clock);
  late final _days = PublicLookup<List<Map>>(_clock);
  late final _chartSupplements = PublicLookup<List<DividendAnnouncement>>(
    _clock,
    ttl: const Duration(minutes: 5),
  );
  late final _pages = PublicLookup<List<DividendAnnouncement>>(_clock);
  late final _pageQueue = PublicRequestQueue(_clock, () => _chart.serverPaused);
  late final _profiles = PublicLookup<String>(_clock);
  late final _nasdaqSupplementQueue = PublicRequestQueue(
    _clock,
    () => _nasdaq.isInCooldown,
  );
  final Map<String, Future<DividendAnnouncementResult>> _pending = {};
  final _updates =
      StreamController<(String, DividendAnnouncementResult)>.broadcast();
  Stream<(String, DividendAnnouncementResult)> get updates => _updates.stream;
  DividendAnnouncementService({http.Client? client, DateTime Function()? clock})
    : _client = client ?? http.Client(),
      _clock = clock ?? DateTime.now;

  void dispose() {
    _chart.dispose();
    _issuers.dispose();
    _nasdaqSupplementQueue.dispose();
    _pageQueue.dispose();
    _cashQueue.dispose();
    _updates.close();
    _client.close();
  }

  static String securityKey(StockModel stock) =>
      '${stock.marketType}/${stock.symbol}/${stock.secid}';

  /// 首帧可直接使用有效结果，即使该证券正在后台强制刷新。
  DividendAnnouncementResult? cached(StockModel stock) {
    final key = securityKey(stock);
    final expires = _expires[key];
    if (expires == null || !_clock().isBefore(expires)) {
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
    final pending = _fetch(stock).then((lookup) {
      var result = lookup.result;
      if (result.status == DividendSourceStatus.failed &&
          _cache[key]?.announcements.isNotEmpty == true) {
        return _cachedResult(_cache[key]!).result;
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
        // 来源暂时不可用时，避免六小时内一直沿用备用日程。
        _expires[key] = _clock().add(
          lookup.retrySoon
              ? const Duration(minutes: 5)
              : const Duration(hours: 6),
        );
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

  Future<({DividendAnnouncementResult result, bool retrySoon})> _fetch(
    StockModel stock,
  ) async {
    if (stock.isCustom || !MarketUtil.isUSMarket(stock.marketType)) {
      return (result: await _fetchOtherSources(stock), retrySoon: false);
    }
    final symbol = stock.symbol;
    final now = _clock();
    final today = DateTime(now.year, now.month, now.day);
    final deadline = now.add(NasdaqClient.budget);
    final rows = <DividendAnnouncement>[];
    var retrySoon = false;
    final known = _profiles.cached(symbol);
    final hint = [
      stock.englishName,
      stock.originalCompanyName,
    ].whereType<String>().where((name) => _fundName.hasMatch(name)).firstOrNull;
    var name = known ?? hint ?? '';
    var checkProfile = false;
    // 名称只影响查询顺序。普通股和基金共用一次 Nasdaq 派息请求预算。
    try {
      for (final type in name.isEmpty ? ['stocks', 'etf'] : ['etf', 'stocks']) {
        final data = await _nasdaq.get(
          '/api/quote/$symbol/dividends',
          assetClass: type,
          timeout: deadline.difference(_clock()),
        );
        rows.addAll(
          parseNasdaq(
            data,
            symbol: symbol,
            fetchedAt: _clock(),
            assetClass: type,
          ),
        );
        if (type == 'stocks' && rows.isNotEmpty) {
          return (
            result: await _complete(stock, _result(rows)),
            retrySoon: false,
          );
        }
        if (type == 'etf' && data['data']?['dividends'] != null) {
          checkProfile = true;
          break;
        }
      }
    } catch (_) {
      retrySoon = true;
    }
    final nasdaqAvailable = !retrySoon;
    // 已知 iShares 基金只走通用市场来源，跳过额外的发行人资料查询。
    if (!_iSharesName.hasMatch(name) &&
        !rows.any(
          (r) =>
              r.hasCashAmount &&
              r.paymentDate != null &&
              !r.paymentDate!.isBefore(today),
        )) {
      final issuer = EtfIssuer.identify(name);
      if (checkProfile &&
          known == null &&
          (issuer == null || issuer == EtfIssuer.invesco)) {
        try {
          name = await _profiles.get(symbol, () => _fundProfile(symbol));
        } catch (_) {
          retrySoon = true;
        }
      }
      if (name.isNotEmpty) {
        try {
          final income = await _issuers.fetch(symbol, name);
          // 已有历史也可补齐同期字段，只追加未到期的新事件。
          final noHistory = rows.isEmpty;
          DividendEnrichment.merge(
            rows,
            income,
            append: (r) => noHistory || r.noticeDate?.isBefore(today) == false,
          );
        } catch (_) {
          retrySoon = true;
        }
      }
    }
    if (rows.isNotEmpty) {
      return (
        result: await _complete(
          stock,
          _result(rows),
          nasdaqAvailable: nasdaqAvailable,
        ),
        retrySoon: retrySoon,
      );
    }
    final fallback = await _usFallback(stock, retrySoon);
    return (
      result: await _complete(
        stock,
        fallback.result,
        yahooChecked: true,
        chartChecked: fallback.result.announcements.any(
          (r) => r.source == YahooDividendChart.source,
        ),
        nasdaqAvailable: nasdaqAvailable,
      ),
      retrySoon: fallback.retrySoon,
    );
  }

  static final _iSharesName = RegExp(r'\biShares\b', caseSensitive: false);
  static final _fundName = RegExp(
    r'\bETF\b|\bSPDR\b|\biShares\b|交易所交易基金',
    caseSensitive: false,
  );

  Future<String> _fundProfile(String symbol) async {
    final response = await _nasdaqSupplementQueue.run(
      symbol,
      () => _nasdaq.get('/api/quote/$symbol/info', assetClass: 'etf'),
    );
    if (response == null) throw http.ClientException('Profile cooling down');
    final data = response['data'];
    if (data is Map &&
        data['symbol'] == symbol &&
        data['assetClass']?.toString().toUpperCase() == 'ETF' &&
        data['companyName'] is String) {
      return (data['companyName'] as String).trim();
    }
    return '';
  }

  Future<({DividendAnnouncementResult result, bool retrySoon})> _usFallback(
    StockModel stock,
    bool retrySoon,
  ) async {
    final calendar = _chart.serverPaused
        ? const DividendAnnouncementResult([], DividendSourceStatus.failed)
        : await _fetchOtherSources(stock);
    final symbol = stock.symbol;
    final previous = _cache[securityKey(stock)];
    final cached = previous?.announcements ?? const <DividendAnnouncement>[];
    final rows = cached.where((r) => !r.isEstimate).toList();
    if (calendar.announcements.isNotEmpty) {
      // 同源修订替换旧日历，不能覆盖 Nasdaq 或发行人的精确值。
      final priorCalendar = rows.where((r) => r.source == _yahooPage).toList();
      rows.removeWhere((r) => r.source == _yahooPage);
      final fresh = DividendEnrichment.merge(
        rows,
        calendar.announcements,
        append: (_) => true,
      );
      if (!fresh && previous != null) return _cachedResult(previous);
      DividendEnrichment.merge(rows, priorCalendar, append: (_) => true);
      return (result: _result(rows), retrySoon: retrySoon);
    }
    final provider = yahooSymbols(stock).singleOrNull;
    if (provider == null) return (result: calendar, retrySoon: retrySoon);
    // 仅有派息日的历史无法和 Chart 的除息日可靠配对，跳过已覆盖的时间段。
    DateTime? paidThrough;
    for (final r in rows) {
      final date = r.paymentDate;
      if (r.exDate == null &&
          date != null &&
          (paidThrough == null || date.isAfter(paidThrough))) {
        paidThrough = date;
      }
    }
    bool uncovered(DividendAnnouncement event) =>
        paidThrough == null || event.exDate!.isAfter(paidThrough);
    var added = false;
    try {
      final chart = await _chart.fetch(symbol, provider);
      if (chart == null) {
        retrySoon = true;
      } else {
        added = DividendEnrichment.merge(rows, chart, append: uncovered);
      }
    } catch (_) {
      retrySoon = true;
    }
    DividendEnrichment.merge(
      rows,
      cached.where((row) => row.isEstimate),
      append: uncovered,
    );
    if (added) {
      return (
        result: _result(rows),
        retrySoon: retrySoon || calendar.status == DividendSourceStatus.failed,
      );
    }
    // 全部 Chart 记录都被更精确的已有数据覆盖时，保留原来源和核对时间。
    if (previous != null && cached.isNotEmpty) return _cachedResult(previous);
    if (retrySoon && calendar.status == DividendSourceStatus.empty) {
      return (
        result: const DividendAnnouncementResult(
          [],
          DividendSourceStatus.failed,
        ),
        retrySoon: true,
      );
    }
    return (result: calendar, retrySoon: retrySoon);
  }

  static ({DividendAnnouncementResult result, bool retrySoon}) _cachedResult(
    DividendAnnouncementResult previous,
  ) => (
    result: DividendAnnouncementResult(
      previous.announcements,
      DividendSourceStatus.cached,
      requestedAt: previous.requestedAt,
    ),
    retrySoon: true,
  );

  /// 一只证券只按最新一期请求日历，不逐条遍历历史发请求。
  Future<DividendAnnouncementResult> _complete(
    StockModel stock,
    DividendAnnouncementResult primary, {
    bool yahooChecked = false,
    bool chartChecked = false,
    bool nasdaqAvailable = true,
  }) async {
    if (primary.status != DividendSourceStatus.available ||
        primary.announcements.isEmpty) {
      return primary;
    }
    final rows = [...primary.announcements];
    final us = MarketUtil.isUSMarket(stock.marketType);
    final provider = yahooSymbols(stock).singleOrNull;
    // 仅有公告日或登记日的提醒缺少跨来源匹配键，不为它发起补查。
    final index = rows.indexWhere((row) => row.calendarDate != null);
    if (index < 0) return primary;
    final first = rows[index];
    final now = _clock();
    final since = DateTime(now.year - 1, now.month, now.day);
    if (provider == null || first.calendarDate!.isBefore(since)) {
      return primary;
    }
    Future<void> fillYahooPage() async {
      try {
        final supplement = await _pages.get(provider, () async {
          final data = await _pageQueue.run(
            provider,
            () => _yahooPageRows(stock, provider, short: true),
          );
          if (data == null) throw const FormatException('Missing calendar');
          return data;
        });
        DividendEnrichment.merge(rows, supplement);
      } catch (_) {
        /* 无可核对的日历时保留原记录。 */
      }
    }

    // 发行人只缺除息日时优先核对 Chart，查不到再按派息日核对 Yahoo 页面。
    final chartFirst =
        us &&
        first.exDate == null &&
        first.recordDate != null &&
        first.hasCashAmount &&
        first.paymentDate != null;
    if (!yahooChecked &&
        !chartFirst &&
        !first.hasMultipleAmounts &&
        (first.description == null || first.hasCashAmount) &&
        (first.paymentDate == null ||
            !first.hasCashAmount ||
            first.exDate == null)) {
      await fillYahooPage();
    }
    if (!chartChecked &&
        us &&
        rows
            .where((r) => r.calendarDate?.isBefore(since) == false)
            .any(
              (r) =>
                  (r.exDate == null &&
                      r.recordDate != null &&
                      r.hasCashAmount) ||
                  (r.exDate != null &&
                      !r.hasMultipleAmounts &&
                      r.description == null &&
                      r.displayAmount == null),
            )) {
      try {
        final chart = await _chartSupplements.get(provider, () async {
          final result = await _chart.fetch(stock.symbol, provider);
          if (result == null) throw const FormatException('Chart cooling down');
          return result;
        });
        DividendEnrichment.merge(rows, chart);
      } catch (_) {
        /* 参考数据源的故障不影响已取得的明细。 */
      }
    }
    if (!yahooChecked && chartFirst && rows[index].exDate == null) {
      await fillYahooPage();
    }
    final target = rows[index];
    if (us &&
        nasdaqAvailable &&
        target.exDate != null &&
        target.currency == 'USD' &&
        target.displayAmount != null &&
        (target.declaredDate == null || target.paymentDate == null)) {
      try {
        final event = await _nasdaqCalendar(target.symbol, target.exDate!);
        if (event != null) {
          DividendEnrichment.merge(rows, [event], datesOnly: true);
        }
      } catch (_) {
        /* 补查失败、限流或数据缺失时，原始公告仍然可用。 */
      }
    }
    return _result(rows);
  }

  /// 日历不区分分配成分，单价只供核对，不能据此登记或覆盖精确值。
  Future<DividendAnnouncement?> _nasdaqCalendar(
    String symbol,
    DateTime ex,
  ) async {
    final day = ex.toIso8601String().split('T').first;
    final data = await _days.get(day, () async {
      final raw = await _nasdaqSupplementQueue.run(
        'calendar/$day',
        () => _nasdaq.get('/api/calendar/dividends', date: day),
      );
      final events = raw?['data']?['calendar']?['rows'];
      if (events is! List) {
        throw const FormatException('Missing Nasdaq calendar');
      }
      return events.whereType<Map>().toList();
    });
    final event = data
        .where(
          (r) =>
              r['symbol'] == symbol &&
              _date(r['dividend_Ex_Date'], us: true) == ex,
        )
        .singleOrNull;
    if (event == null) return null;
    final rate = _number(event['dividend_Rate']);
    if (rate == null) return null;
    final now = _clock();
    final pay = _date(event['payment_Date'], us: true);
    return DividendAnnouncement(
      symbol: symbol,
      source: 'Nasdaq Calendar',
      sourceUrl: 'https://www.nasdaq.com/market-activity/dividends?date=$day',
      fetchedAt: now,
      exDate: ex,
      recordDate: _date(event['record_Date'], us: true),
      paymentDate: pay != null && !pay.isBefore(ex) ? pay : null,
      declaredDate: _nasdaqDeclared(event['announcement_Date'], ex, now),
      currency: 'USD',
      amount: rate,
    );
  }

  Future<List<DividendAnnouncement>?> _yahooPageRows(
    StockModel stock,
    String symbol, {
    bool short = false,
  }) async {
    final response = await _client
        .get(
          Uri.https('finance.yahoo.com', '/quote/$symbol/'),
          headers: const {'User-Agent': 'Mozilla/5.0', 'Accept': 'text/html'},
        )
        .timeout(Duration(seconds: short ? 4 : 12));
    if (MarketUtil.isUSMarket(stock.marketType) || short) {
      _chart.observeCalendarResponse(response);
    }
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw const FormatException('Dividend source unavailable');
    }
    return parseYahooPage(
      response.body,
      stock: stock,
      providerSymbol: symbol,
      fetchedAt: _clock(),
    );
  }

  Future<DividendAnnouncementResult> _fetchOtherSources(
    StockModel stock,
  ) async {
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
        return await _mainland(stock);
      }
      if ({
        MarketUtil.exchangeHK,
        MarketUtil.searchMarketHK,
      }.contains(stock.marketType)) {
        try {
          final rows = await _eastMoney(stock, hk: true);
          if (rows.isNotEmpty) return await _complete(stock, _result(rows));
        } catch (_) {
          /* 单一来源不可用时继续查询同一证券的公开页面。 */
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
        final rows = await _yahooPageRows(stock, symbol);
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
    final grouped = <String, List<DividendAnnouncement>>{};
    for (final row in rows) {
      if (row.noticeDate != null) (grouped[row.id] ??= []).add(row);
    }
    final unique = <DividendAnnouncement>[];
    for (final group in grouped.values) {
      final first = group.first;
      final samePayment = group.every(
        (r) => r.paymentDate == first.paymentDate,
      );
      final sameCurrency = group.every((r) => r.currency == first.currency);
      if (samePayment &&
          sameCurrency &&
          group.every((r) => r.amount == first.amount)) {
        unique.add(first);
        continue;
      }
      // 同期可能有多笔现金组成。只展示可核对的原币金额，不选取或合计。
      final amounts = <DividendComponent>{
        for (final r in group) ...[
          ...r.components,
          if (r.hasCashAmount) (amount: r.amount!, currency: r.currency!),
        ],
      };
      final row = group.last;
      final descriptions = {
        for (final r in group)
          if (r.description != null ||
              !r.hasCashAmount && !r.hasMultipleAmounts ||
              amounts.length < 2)
            _component(r),
      };
      unique.add(
        DividendAnnouncement(
          symbol: row.symbol,
          source: row.source,
          sourceUrl: row.sourceUrl,
          fetchedAt: row.fetchedAt,
          exDate: row.exDate,
          paymentDate: samePayment ? row.paymentDate : null,
          declaredDate: row.declaredDate,
          recordDate: row.recordDate,
          currency: sameCurrency ? row.currency : null,
          components: amounts.length < 2 ? const [] : amounts.toList(),
          description: descriptions.isEmpty ? null : descriptions.join(' / '),
        ),
      );
    }
    return DividendAnnouncementResult(
      unique..sort((a, b) => b.noticeDate!.compareTo(a.noticeDate!)),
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

  static DateTime? _nasdaqDeclared(
    Object? raw,
    DateTime? cutoff,
    DateTime fetchedAt,
  ) {
    final declared = _date(raw, us: true);
    return declared != null &&
            (cutoff == null || !declared.isAfter(cutoff)) &&
            !declared.isAfter(fetchedAt)
        ? declared
        : null;
  }

  static List<DividendAnnouncement> parseNasdaq(
    Map<String, dynamic> json, {
    required String symbol,
    required DateTime fetchedAt,
    String assetClass = 'stocks',
  }) {
    final rows = json['data']?['dividends']?['rows'] as List? ?? [];
    final result = <DividendAnnouncement>[];
    for (final row in rows) {
      if (row['type'] != 'Cash') continue;
      final rawEx = row['exOrEffDate'];
      final ex = _date(rawEx, us: true);
      // 缺值可以回退，明确返回的非法日期不能作为有效事件。
      const missing = {'', 'N/A', '--', '-'};
      if (ex == null &&
          !missing.contains(rawEx?.toString().trim().toUpperCase() ?? '')) {
        continue;
      }
      final pay = _date(row['paymentDate'], us: true);
      final record = _date(row['recordDate'], us: true);
      final declared = _nasdaqDeclared(
        row['declarationDate'],
        ex ?? record ?? pay,
        fetchedAt,
      );
      if (ex == null && pay == null && declared == null && record == null) {
        continue;
      }
      result.add(
        DividendAnnouncement(
          symbol: symbol,
          source: 'Nasdaq',
          sourceUrl:
              'https://www.nasdaq.com/market-activity/$assetClass/${symbol.toLowerCase()}/dividend-history',
          fetchedAt: fetchedAt,
          exDate: ex,
          paymentDate: pay,
          recordDate: record,
          declaredDate: declared,
          amount: _number(row['amount']),
          currency:
              row['currency'] == 'USD' ||
                  (row['currency'] == null &&
                      row['amount'] is String &&
                      (row['amount'] as String).startsWith(r'$'))
              ? 'USD'
              : null,
        ),
      );
    }
    return result;
  }

  static double? _perShare(Object? raw) {
    final perTen = _number(raw);
    // 按十进制移动小数点，避免把每十股 10.13 元转成每股 1.0130000000000001 元。
    return perTen == null
        ? null
        : Decimal.parse(perTen.toString()).shift(-1).toDouble();
  }

  Future<DividendAnnouncementResult> _mainland(StockModel stock) async {
    final primary = _result(await _eastMoney(stock, hk: false));
    final symbol = stock.symbol;
    final market = MarketUtil.marketFromProvider(
      stock.marketType,
      secid: stock.secid,
    );
    final exchange = switch (market) {
      MarketUtil.exchangeSH => 'SH',
      MarketUtil.exchangeSZ => 'SZ',
      MarketUtil.exchangeBJ => 'BJ',
      _ => null,
    };
    final rows = [...primary.announcements];
    if (exchange == null ||
        !rows
            .take(10)
            .any(
              (r) =>
                  r.hasCashAmount &&
                  r.exDate != null &&
                  (r.paymentDate == null || r.declaredDate == null),
            )) {
      return primary;
    }
    final code = '$exchange$symbol';
    try {
      final extra = await _cashDays.get(code, () async {
        final result = await _cashQueue.run(
          code,
          () => _cashData.read<List<DividendAnnouncement>>(
            Uri.https(
              'emweb.securities.eastmoney.com',
              '/PC_HSF10/BonusFinancing/PageAjax',
              {'code': code},
            ),
            timeout: const Duration(seconds: 4),
            parse: (bytes) => _cashCalendar(
              jsonDecode(utf8.decode(bytes))['fhyx'] as List,
              symbol,
              exchange,
              _clock(),
            ),
          ),
        );
        if (result == null) {
          throw const FormatException('Eastmoney F10 cooling down');
        }
        return result;
      });
      DividendEnrichment.merge(rows, extra, datesOnly: true);
      return _result(rows);
    } catch (_) {
      return primary;
    }
  }

  // F10 只有近期方案。仅取已实施的单一现金方案，用明示发放日补齐主表。
  static List<DividendAnnouncement> _cashCalendar(
    List events,
    String symbol,
    String exchange,
    DateTime now,
  ) {
    final dates = <DividendAnnouncement>[];
    for (final item in events.whereType<Map>()) {
      if (item['SECUCODE'] != '$symbol.$exchange' ||
          item['SECURITY_CODE'] != symbol ||
          item['ASSIGN_PROGRESS'] != '实施方案') {
        continue;
      }
      final plan = RegExp(
        r'^10派([0-9]+(?:\.[0-9]+)?)元$',
      ).firstMatch(item['IMPL_PLAN_PROFILE']?.toString() ?? '');
      final amount = _perShare(plan?[1]);
      final ex = _date(item['EX_DIVIDEND_DATE']);
      final pay = _date(item['PAY_CASH_DATE']);
      if (ex == null || pay == null || amount == null || pay.isBefore(ex)) {
        continue;
      }
      dates.add(
        DividendAnnouncement(
          source: 'Eastmoney F10',
          sourceUrl:
              'https://emweb.securities.eastmoney.com/PC_HSF10/BonusFinancing/Index?type=web&code=$exchange$symbol',
          fetchedAt: now,
          symbol: symbol,
          exDate: ex,
          paymentDate: pay,
          declaredDate: _date(item['NOTICE_DATE']),
          recordDate: _date(item['EQUITY_RECORD_DATE']),
          amount: amount,
          currency: 'CNY',
        ),
      );
    }
    return dates;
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
    final json =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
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
      final record = _date(row['EQUITY_RECORD_DATE']);
      final declared = _date(row['NOTICE_DATE']);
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
        amount = _perShare(row['PRETAX_BONUS_RMB']);
        currency = 'CNY';
      }
      if (exDate == null &&
          payDate == null &&
          ((declared == null && record == null) ||
              amount == null ||
              amount <= 0)) {
        continue;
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
          recordDate: record,
          declaredDate: declared,
          amount: amount,
          currency: currency,
          description: description,
        ),
      );
    }
    return result;
  }

  static const _yahooPage = 'Yahoo Finance';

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
            source: _yahooPage,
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
