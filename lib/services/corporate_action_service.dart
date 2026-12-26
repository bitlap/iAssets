import '../utils/corporate_action_policy.dart';

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:timezone/timezone.dart' as tz;

import '../models/corporate_action.dart';
import '../models/stock_model.dart';
import '../utils/market_util.dart';
import 'dividend_announcement_service.dart';
import 'nasdaq_client.dart';

class CorporateActionResult {
  final List<CorporateAction> events;
  final bool unavailable, cached, partial;
  final DateTime? requestedAt;
  final Set<String> conflictingIds;
  const CorporateActionResult(
    this.events, {
    this.unavailable = false,
    this.cached = false,
    this.partial = false,
    this.requestedAt,
    this.conflictingIds = const {},
  });
}

/// Public, unauthenticated sources; no inferred events from price jumps.
/// Yahoo supplies historical events; Nasdaq's calendar can supply upcoming US events.
enum CorporatePerformanceStatus { ready, unavailable, needsReview }

class CorporateActionService {
  final http.Client _client;
  final DateTime Function() _clock;
  final _cache = <String, CorporateActionResult>{};
  final _pending = <String, Future<CorporateActionResult>>{};
  late final _nasdaq = NasdaqClient(_client, _clock);
  Future<Map<String, dynamic>>? _calendar;
  DateTime? _calendarTime;
  CorporateActionService({http.Client? client, DateTime Function()? clock})
    : _client = client ?? http.Client(),
      _clock = clock ?? DateTime.now;
  void dispose() => _client.close();
  Future<Map<String, dynamic>> _getYahoo(Uri uri) async {
    final response = await _client
        .get(
          uri,
          headers: const {
            'User-Agent': 'Mozilla/5.0',
            'Accept': 'application/json',
          },
        )
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw const FormatException('Corporate action source unavailable');
    }
    return (jsonDecode(response.body) as Map).cast<String, dynamic>();
  }

  Future<CorporateActionResult> fetch(
    StockModel stock, {
    bool force = false,
  }) async {
    final key = stock.securityKey;
    if (_pending[key] case final pending?) return pending;
    final previous = _cache[key];
    if (!force &&
        previous?.requestedAt != null &&
        _clock().difference(previous!.requestedAt!) <
            const Duration(hours: 6)) {
      return previous;
    }
    final future = _fetch(stock).then((result) {
      if (result.conflictingIds.isNotEmpty) {
        _cache.remove(key);
        return result;
      }
      if (result.unavailable && previous != null) {
        return CorporateActionResult(
          previous.events,
          unavailable: true,
          cached: true,
          requestedAt: previous.requestedAt,
        );
      }
      if (result.partial && previous != null) {
        final merged = {
          for (final e in previous.events) e.id: e,
          for (final e in result.events) e.id: e,
        };
        final retained = CorporateActionResult(
          merged.values.toList()
            ..sort((a, b) => a.effectiveAt.compareTo(b.effectiveAt)),
          partial: true,
          cached: true,
          requestedAt: previous.requestedAt,
        );
        _cache[key] = retained;
        return retained;
      }
      if (!result.unavailable && !result.partial) _cache[key] = result;
      return result;
    });
    _pending[key] = future;
    try {
      return await future;
    } finally {
      _pending.remove(key);
    }
  }

  /// Background work must not persist P&L while share units are uncertain.
  /// Source outages skip this sample rather than overwrite it with an estimate.
  Future<bool> canRecordPerformance(
    List<StockModel> stocks,
    Map<String, List<OperationRecord>> records, {
    Duration budget = const Duration(seconds: 20),
  }) async =>
      await performanceStatus(stocks, records, budget: budget) ==
      CorporatePerformanceStatus.ready;

  Future<CorporatePerformanceStatus> performanceStatus(
    List<StockModel> stocks,
    Map<String, List<OperationRecord>> records, {
    Duration budget = const Duration(seconds: 20),
  }) async {
    final queue = StockModel.actionGroups(stocks).toList();
    var needsReview = false;
    var unavailable = false;
    Future<void> worker() async {
      while (queue.isNotEmpty && !needsReview && !unavailable) {
        final positions = queue.removeLast();
        final result = await fetch(positions.first);
        unavailable |= result.unavailable || result.partial;
        needsReview |=
            result.conflictingIds.isNotEmpty ||
            positions.any(
              (stock) => CorporateActionPolicy.pending(
                stock,
                records[stock.positionKey] ?? [],
                result.events,
              ).any((event) => event.isDue(_clock())),
            );
      }
    }

    await Future.wait(List.generate(3, (_) => worker()))
        .then<void>((_) {})
        .timeout(
          budget,
          onTimeout: () {
            unavailable = true;
          },
        );
    if (needsReview) return CorporatePerformanceStatus.needsReview;
    return unavailable
        ? CorporatePerformanceStatus.unavailable
        : CorporatePerformanceStatus.ready;
  }

  Future<CorporateActionResult> _fetch(StockModel stock) async {
    if (stock.isCustom) return const CorporateActionResult([]);
    final time = _clock();
    final rows = <CorporateAction>[];
    var success = false;
    var symbols = DividendAnnouncementService.yahooSymbols(stock);
    if (stock.marketType == MarketUtil.exchangeSH) {
      symbols = ['${stock.symbol}.SS'];
    }
    if (stock.marketType == MarketUtil.exchangeSZ) {
      symbols = ['${stock.symbol}.SZ'];
    }
    for (final symbol in symbols) {
      try {
        final data = await _getYahoo(
          Uri.https('query1.finance.yahoo.com', '/v8/finance/chart/$symbol', {
            'range': '5y',
            'interval': '1mo',
            'events': 'splits',
          }),
        );
        rows.addAll(parseYahoo(data, stock: stock, providerSymbol: symbol));
        success = true;
        break;
      } catch (_) {
        /* Try the next explicit market-qualified symbol. */
      }
    }
    var partial = symbols.isNotEmpty && !success;
    if (MarketUtil.isUSMarket(stock.marketType) &&
        stock.marketType != MarketUtil.exchangeOTCBB) {
      try {
        if (_calendar == null ||
            _calendarTime == null ||
            time.difference(_calendarTime!) >= const Duration(hours: 6)) {
          _calendarTime = time;
          _calendar = _nasdaq.get('/api/calendar/splits');
        }
        rows.addAll(parseNasdaq(await _calendar!, stock: stock));
        success = true;
      } catch (_) {
        _calendar = null;
        partial = true;
      }
    }
    // A source correction must not create a second action or silently pick a ratio.
    final unique = <String, CorporateAction>{};
    final conflicts = <String>{};
    for (final event in rows) {
      final existing = unique[event.id];
      if (existing != null && (existing.factor - event.factor).abs() > 1e-10) {
        conflicts.add(event.id);
        continue;
      }
      unique[event.id] = event;
    }
    return CorporateActionResult(
      unique.values.toList()
        ..sort((a, b) => a.effectiveAt.compareTo(b.effectiveAt)),
      unavailable: !success,
      partial: partial,
      conflictingIds: conflicts,
      requestedAt: success ? time : null,
    );
  }

  static List<CorporateAction> parseYahoo(
    Map<String, dynamic> json, {
    required StockModel stock,
    required String providerSymbol,
  }) {
    final results = json['chart']?['result'] as List?;
    if (results == null ||
        results.length != 1 ||
        json['chart']?['error'] != null) {
      throw const FormatException('Invalid source');
    }
    final data = results.single as Map;
    final meta = data['meta'] as Map;
    if (meta['symbol'] != providerSymbol) {
      throw const FormatException('Security mismatch');
    }
    final zone = meta['exchangeTimezoneName'] as String;
    final values = data['events']?['splits'];
    if (values == null) return [];
    return [
      for (final raw in (values as Map).values)
        _yahooEvent(raw as Map, stock, providerSymbol, zone),
    ];
  }

  static CorporateAction _yahooEvent(
    Map raw,
    StockModel stock,
    String provider,
    String zone,
  ) {
    final instant = DateTime.fromMillisecondsSinceEpoch(
      ((raw['date'] as num) * 1000).round(),
      isUtc: true,
    );
    final local = tz.TZDateTime.from(instant, CorporateAction.location(zone));
    final day =
        '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
    return CorporateAction.fromJson({
      'security': stock.securityKey,
      'day': day,
      'zone': zone,
      'numerator': raw['numerator'],
      'denominator': raw['denominator'],
      'source': 'Yahoo Finance',
      'sourceUrl':
          'https://finance.yahoo.com/quote/$provider/history/?filter=split',
    });
  }

  static List<CorporateAction> parseNasdaq(
    Map<String, dynamic> json, {
    required StockModel stock,
  }) {
    if (json['data'] is! Map || !(json['data'] as Map).containsKey('rows')) {
      throw const FormatException('Invalid calendar');
    }
    final rows = json['data']['rows'] as List? ?? [];
    final result = <CorporateAction>[];
    for (final raw in rows) {
      if (raw['symbol'] != stock.symbol) continue;
      final ratio = RegExp(r'^\s*(\d+(?:\.\d+)?)\s*:\s*(\d+(?:\.\d+)?)\s*$')
          .firstMatch(raw['ratio']?.toString() ?? '');
      final date = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$')
          .firstMatch(raw['executionDate']?.toString() ?? '');
      if (ratio == null || date == null) continue;
      final event = CorporateAction.fromJson({
        'security': stock.securityKey,
        'day': '${date[3]}-${date[1]}-${date[2]}',
        'zone': 'America/New_York',
        'numerator': double.parse(ratio[1]!),
        'denominator': double.parse(ratio[2]!),
        'source': 'Nasdaq',
        'sourceUrl': 'https://www.nasdaq.com/market-activity/stock-splits',
      });
      result.add(event);
    }
    return result;
  }
}
