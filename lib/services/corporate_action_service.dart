import '../utils/corporate_action_policy.dart';
import '../utils/exchange_session.dart';
import '../models/stock_search_models.dart';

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
  // A future calendar outage alone cannot invalidate current split history.
  final bool calendarMissingOnly;
  bool get canVerifyHistory =>
      !unavailable &&
      (!partial || calendarMissingOnly) &&
      conflictingIds.isEmpty;
  final DateTime? requestedAt;
  final Set<String> conflictingIds;
  const CorporateActionResult(
    this.events, {
    this.unavailable = false,
    this.cached = false,
    this.partial = false,
    this.calendarMissingOnly = false,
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
  DateTime? _calendarTime, _calendarRetryAt;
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

  /// Never let a pre-open response authorize a sample in a new session.
  static bool verificationCurrent(
    StockModel stock,
    DateTime checked,
    DateTime now,
  ) {
    final age = now.difference(checked);
    if (age.isNegative || age >= const Duration(hours: 6)) return false;
    final zone = ExchangeSession.exchangeZone(stock);
    if (zone == null) return checked.toUtc().day == now.toUtc().day;
    return !checked.isBefore(StockSession.at(zone, now, official: true).open);
  }

  Future<CorporateActionResult> fetch(
    StockModel stock, {
    bool force = false,
  }) async {
    final key = stock.securityKey;
    if (_pending[key] case final pending?) return pending;
    final previous = _cache[key];
    if (!force &&
        previous?.partial == false &&
        previous?.requestedAt != null &&
        previous!.canVerifyHistory &&
        verificationCurrent(stock, previous.requestedAt!, _clock())) {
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
          calendarMissingOnly: result.calendarMissingOnly,
          conflictingIds: {
            ...previous.conflictingIds,
            for (final e in result.events)
              if (previous.events.any(
                (old) =>
                    old.id == e.id && (old.factor - e.factor).abs() > 1e-10,
              ))
                e.id,
          },
          cached: true,
          requestedAt: result.calendarMissingOnly
              ? result.requestedAt
              : previous.requestedAt,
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
  /// Unverified history and unresolved splits block sampling.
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
        unavailable |=
            !result.canVerifyHistory ||
            (result.requestedAt != null &&
                !verificationCurrent(
                  positions.first,
                  result.requestedAt!,
                  _clock(),
                ));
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
    var currentHistory = false;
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
        final chart = (data['chart']['result'] as List).single as Map;
        currentHistory = _coversUsSession(chart, time);
        break;
      } catch (_) {
        /* Try the next explicit market-qualified symbol. */
      }
    }
    var partial = symbols.isNotEmpty && !success;
    if (MarketUtil.isUSMarket(stock.marketType) &&
        stock.marketType != MarketUtil.exchangeOTCBB) {
      try {
        if (_calendarRetryAt?.isAfter(time) == true) {
          throw const FormatException('Calendar cooling down');
        }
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
        if (_calendarRetryAt?.isAfter(time) != true) {
          _calendarRetryAt = _clock().add(const Duration(minutes: 5));
        }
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
      calendarMissingOnly: partial && currentHistory,
      conflictingIds: conflicts,
      requestedAt: success ? time : null,
    );
  }

  // A calendar lists upcoming actions. Only rely on the security's own
  // history without that calendar if it covers the latest US session.
  static bool _coversUsSession(Map chart, DateTime now) {
    final meta = chart['meta'] as Map;
    final stamp = StockQuote.epochTime(meta['regularMarketTime']);
    final timestamps = chart['timestamp'];
    if (stamp == null ||
        meta['exchangeTimezoneName'] != 'America/New_York' ||
        timestamps is! List ||
        timestamps.isEmpty ||
        StockQuote.epochTime(timestamps.last) == null ||
        stamp.isAfter(now.add(const Duration(minutes: 2)))) {
      return false;
    }
    return !stamp.isBefore(
      StockSession.at('America/New_York', now, official: true).open,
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
