import 'dart:async';
import 'dart:io';

import 'company_search.dart';

/// Share the start rate across simultaneous agent refreshes in this engine.
class FeedPacer {
  static final shared = FeedPacer();
  final _clock = Stopwatch()..start();
  final _active = <String, Completer<void>>{};
  final _nextHost = <String, Duration>{};
  Duration _next = Duration.zero;

  Future<T> run<T>(
    String host,
    Future<T> Function() send, {
    DateTime? deadline,
    bool Function()? stillLinked,
  }) async {
    while (true) {
      if (stillLinked?.call() == false) throw StateError('Unlinked source');
      final remaining = deadline?.difference(DateTime.now());
      if (remaining != null && remaining <= Duration.zero) {
        throw const HttpException('Refresh expired');
      }
      final sameHost = _active[host];
      if (sameHost != null || _active.length >= 2) {
        final slot =
            sameHost?.future ??
            Future.any(_active.values.map((entry) => entry.future));
        await (remaining == null ? slot : slot.timeout(remaining));
        continue;
      }
      final site = _nextHost[host] ?? Duration.zero;
      final wait = (site > _next ? site : _next) - _clock.elapsed;
      if (wait <= Duration.zero) break;
      if (remaining != null && wait >= remaining) {
        throw const HttpException('Refresh expired');
      }
      await Future<void>.delayed(wait);
    }
    final start = _clock.elapsed;
    _next = start + const Duration(milliseconds: 350);
    _nextHost.removeWhere((_, until) => until <= start);
    _nextHost[host] =
        start +
        (host == CompanySearch.host
            ? const Duration(seconds: 6)
            : const Duration(milliseconds: 1500));
    final done = _active[host] = Completer<void>();
    try {
      return await send();
    } finally {
      _active.remove(host);
      done.complete();
    }
  }
}
