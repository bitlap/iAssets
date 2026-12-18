import 'dart:collection';

/// 每个来源单独排队。额度用尽或同一资源刚请求过时返回 null，不把它当作空数据。
class PublicRequestQueue {
  PublicRequestQueue(this._clock, this._paused);
  static const maxPerMinute = 10;
  static const spacing = Duration(seconds: 1);
  final bool Function() _paused;
  final DateTime Function() _clock;
  final _starts = Queue<DateTime>();
  final _lastAttempt = <String, DateTime>{};
  Future<void> _tail = Future.value();
  bool _disposed = false;

  void dispose() => _disposed = true;

  Future<T?> run<T>(String key, Future<T> Function() load) {
    final request = _tail.then((_) => _request(key, load));
    _tail = request.then<void>((_) {}, onError: (Object _) {});
    return request;
  }

  Future<T?> _request<T>(String key, Future<T> Function() load) async {
    if (_disposed || _paused()) return null;
    final now = _clock();
    _lastAttempt.removeWhere(
      (_, time) => now.difference(time) >= const Duration(minutes: 5),
    );
    if (_lastAttempt.containsKey(key)) return null;
    while (_starts.isNotEmpty &&
        now.difference(_starts.first) >= const Duration(minutes: 1)) {
      _starts.removeFirst();
    }
    // 超出预算就使用现有缓存，不排队等待下一分钟。
    if (_starts.length >= maxPerMinute) return null;
    if (_starts.isNotEmpty) {
      final wait = _starts.last.add(spacing).difference(now);
      if (wait > Duration.zero) {
        await Future<void>.delayed(wait > spacing ? spacing : wait);
      }
    }
    if (_disposed || _paused()) return null;
    final started = _clock();
    _starts.add(started);
    _lastAttempt[key] = started;
    return load();
  }
}

/// 同一资源共用在途请求，只有成功解析才缓存。失败仍受来源队列的冷却约束。
class PublicLookup<T extends Object> {
  PublicLookup(this._clock, {this.ttl = const Duration(hours: 6)});
  final DateTime Function() _clock;
  final Duration ttl;
  final _values = <String, (DateTime, T)>{};
  final _pending = <String, Future<T>>{};

  T? cached(String key) {
    final hit = _values[key];
    if (hit == null || !_clock().isBefore(hit.$1)) return null;
    return hit.$2;
  }

  Future<T> get(String key, Future<T> Function() load) async {
    if (cached(key) case final value?) return value;
    if (_pending[key] case final pending?) return pending;
    final request = _pending[key] = load();
    try {
      final value = await request;
      _values.removeWhere((_, entry) => !_clock().isBefore(entry.$1));
      _values[key] = (_clock().add(ttl), value);
      return value;
    } finally {
      _pending.remove(key);
    }
  }
}
