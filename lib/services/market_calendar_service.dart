import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../utils/market_calendar.dart';

/// Only the foreground writes. Background isolates can read the last atomic
/// snapshot without competing for network or holding a storage transaction.
final class MarketCalendarService {
  MarketCalendarService({
    this.directory,
    this.client,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;
  static final shared = MarketCalendarService();
  static final endpoint = Uri.https(
    'raw.githubusercontent.com',
    '/bitlap/iAssets/market-calendar/v1.json',
  );
  static const interval = Duration(days: 7), retry = Duration(hours: 6);
  static const _limit = 128 * 1024;
  final Directory? directory;
  final http.Client? client;
  final DateTime Function() _clock;
  File? _file;
  DateTime? _next;
  String? _etag;
  Object? _data;
  Future<void>? _pending;
  Future<void>? _loading;

  Future<void> restore() =>
      _loading ??= _read().whenComplete(() => _loading = null);
  Future<void> _read() async {
    try {
      final root = directory ?? await getApplicationSupportDirectory();
      final file = _file = File('${root.path}/market-calendar-v1.json');
      if (!await file.exists() || await file.length() > _limit * 2) return;
      final state = jsonDecode(await file.readAsString()) as Map;
      final data = state['calendar'];
      if (data != null) {
        final calendar = MarketCalendar.parse(data);
        if (calendar.version < MarketCalendar.active.version ||
            !calendar.covers(MarketCalendar.active) ||
            (calendar.version == MarketCalendar.active.version &&
                !calendar.sameRules(MarketCalendar.active))) {
          return;
        }
        MarketCalendar.install(calendar);
      } else if (MarketCalendar.active.version !=
          MarketCalendar.bundled.version) {
        return;
      }
      _data = data;
      _etag = _safeTag(state['etag']);
      final next = DateTime.tryParse(state['next'] as String);
      if (next != null && !next.isAfter(_clock().add(interval))) _next = next;
    } catch (_) {
      // Missing, unreadable or incompatible cache: retain the built-in rules.
    }
  }

  static String? _safeTag(Object? value) =>
      value is String && RegExp(r'^(?:W/)?"[!-~]{1,160}"$').hasMatch(value)
      ? value
      : null;

  Future<void> refresh() =>
      _pending ??= _refresh().whenComplete(() => _pending = null);

  Future<void> _refresh() async {
    if (_loading != null) await _loading;
    if (_file == null) return;
    final now = _clock().toUtc();
    if (_next != null &&
        now.isBefore(_next!) &&
        _next!.difference(now) <= interval) {
      return;
    }
    _next = now.add(retry);
    final transport = client ?? http.Client();
    try {
      final result = await _download(transport)
          .timeout(const Duration(seconds: 10));
      await _save(result.data, result.etag, now.add(interval));
      _data = result.data;
      _etag = result.etag;
      _next = now.add(interval);
      if (result.calendar != null) MarketCalendar.install(result.calendar!);
    } catch (_) {
      try {
        await _save(_data, _etag, _next!);
      } catch (_) {
        // A failed write leaves the previous file intact and throttles in memory.
      }
    } finally {
      if (client == null) transport.close();
    }
  }

  Future<({Object? data, String? etag, MarketCalendar? calendar})> _download(
    http.Client transport,
  ) async {
    final request = http.Request('GET', endpoint)..followRedirects = false;
    if (_etag != null) request.headers['If-None-Match'] = _etag!;
    final response = await transport.send(request);
    if (response.statusCode == 304 && _etag != null && _data != null) {
      return (data: _data, etag: _etag, calendar: null);
    }
    if (response.statusCode != 200 || (response.contentLength ?? 0) > _limit) {
      throw const FormatException();
    }
    final bytes = <int>[];
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > _limit) throw const FormatException();
      bytes.addAll(chunk);
    }
    final data = jsonDecode(utf8.decode(bytes));
    final calendar = MarketCalendar.parse(data);
    final previous = MarketCalendar.active;
    if (calendar.version < previous.version ||
        !calendar.covers(previous) ||
        (calendar.version == previous.version &&
            !calendar.sameRules(previous))) {
      throw const FormatException();
    }
    return (
      data: data,
      etag: _safeTag(response.headers['etag']),
      calendar: calendar,
    );
  }

  Future<void> _save(Object? data, String? etag, DateTime next) async {
    final file = _file;
    if (file == null) throw const FileSystemException();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'calendar': data,
        'etag': etag,
        'next': next.toIso8601String(),
      }),
      flush: true,
    );
    await tmp.rename(file.path);
  }
}
