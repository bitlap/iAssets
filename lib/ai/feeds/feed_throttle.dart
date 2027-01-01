import 'dart:io';
import 'dart:math';

import '../core/research_failure.dart';
import '../storage/research_database.dart';
import 'company_search.dart';

/// Coordinates foreground and background engines. Only host names, times and
/// HTTP status codes are persisted. Never hold a SQLite lock across a wait.
class FeedThrottle {
  FeedThrottle(this.db, {DateTime Function()? clock, Random? random})
    : _clock = clock ?? DateTime.now,
      _random = random ?? Random();
  final ResearchDatabase db;
  final DateTime Function() _clock;
  final Random _random;

  Future<Duration> reserve(String host) {
    if (host == 'www.sec.gov') host = 'data.sec.gov';
    final now = _clock().millisecondsSinceEpoch;
    final sec = host == 'data.sec.gov';
    final gap = sec ? 1500 : (15 + _random.nextInt(6)) * 1000;
    return db.run((d) {
      final row = d.select('SELECT * FROM feed_throttle WHERE host=?', [
        host,
      ]).firstOrNull;
      if (row != null && row['retry'] > now) {
        final code = row['status'] as int;
        throw ResearchFailure(
          ResearchFailure.httpStatus(code).key,
          status: code,
          retryAt: DateTime.fromMillisecondsSinceEpoch(row['retry']),
        );
      }
      if (!sec && host != CompanySearch.host) return Duration.zero;
      if (row != null && row['next_start'] > now) {
        return Duration(milliseconds: row['next_start'] - now);
      }
      d.execute(
        '''INSERT INTO feed_throttle(host,next_start) VALUES(?,?)
        ON CONFLICT(host) DO UPDATE SET next_start=excluded.next_start''',
        [host, now + gap],
      );
      return Duration.zero;
    });
  }

  Future<ResearchFailure> block(String host, ResearchFailure failure) {
    if (host == 'www.sec.gov') host = 'data.sec.gov';
    final now = _clock().millisecondsSinceEpoch;
    final status = failure.status;
    final requested = failure.retryAt!.millisecondsSinceEpoch;
    return db.run((d) {
      final row = d.select(
        'SELECT retry,strikes FROM feed_throttle WHERE host=?',
        [host],
      ).firstOrNull;
      final previous = row?['retry'] as int? ?? 0;
      var strikes = row?['strikes'] as int? ?? 0;
      var until = max(requested, previous);
      if (host == CompanySearch.host && status == 429 && previous <= now) {
        const minutes = [5, 15, 30, 60];
        strikes = min(strikes + 1, minutes.length);
        until = max(
          until,
          now + Duration(minutes: minutes[strikes - 1]).inMilliseconds,
        );
      }
      d.execute(
        '''INSERT INTO feed_throttle(host,retry,status,strikes) VALUES(?,?,?,?)
        ON CONFLICT(host) DO UPDATE SET retry=excluded.retry,status=excluded.status,strikes=excluded.strikes''',
        [host, until, status, strikes],
      );
      d.execute(
        'DELETE FROM feed_throttle WHERE retry<=? AND next_start<=? AND host<>?',
        [now, now, CompanySearch.host],
      );
      return ResearchFailure(
        failure.key,
        status: status,
        retryAt: DateTime.fromMillisecondsSinceEpoch(until),
      );
    });
  }

  Future<T> run<T>(
    String host,
    Future<T> Function() send, {
    DateTime? deadline,
    bool Function()? stillLinked,
  }) async {
    while (true) {
      if (stillLinked?.call() == false) throw StateError('Unlinked source');
      final wait = await reserve(host);
      if (wait == Duration.zero) break;
      if (deadline != null && !_clock().add(wait).isBefore(deadline)) {
        throw const HttpException('Refresh expired');
      }
      await Future<void>.delayed(wait);
    }
    if (stillLinked?.call() == false) throw StateError('Unlinked source');
    try {
      final result = await send();
      if (host == CompanySearch.host) {
        final now = _clock().millisecondsSinceEpoch;
        await db.run(
          (d) => d.execute(
            'UPDATE feed_throttle SET strikes=0,retry=0 WHERE host=? AND retry<=?',
            [host, now],
          ),
        );
      }
      return result;
    } on ResearchFailure catch (e) {
      if (e.retryAt == null || e.status == null) rethrow;
      throw await block(host, e);
    }
  }
}
