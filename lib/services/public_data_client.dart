import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../utils/retry_after.dart';
import 'circuit_breaker.dart';

/// 每个公开来源独立暂停。请求与响应体共用时限，取消不影响其他持仓。
class PublicDataClient {
  final http.Client _client;
  final DateTime Function() _clock;
  final CircuitBreaker _breaker;

  PublicDataClient(this._client, this._clock, String source)
    : _breaker = CircuitBreaker(source: source, clock: _clock);

  bool _serverPause = false;
  bool get isInCooldown => _breaker.isInCooldown;
  bool get serverPaused => _serverPause && isInCooldown;

  void observeRetry(int code, Map<String, String> headers) {
    final retry = retryAfterHeader(headers);
    if (code == 403 || code == 429 || (code == 503 && retry != null)) {
      _serverPause = true;
      _breaker.coolDown(until: retryAfterDate(retry, _clock()));
    }
  }

  Future<T> read<T>(
    Uri uri, {
    required Duration timeout,
    required FutureOr<T> Function(Uint8List bytes) parse,
    String? accept,
    T? onNotFound,
  }) async {
    if (_breaker.isInCooldown) {
      throw http.ClientException('Source cooling down');
    }
    if (timeout <= Duration.zero) throw TimeoutException('Request deadline');
    _serverPause = false;
    final abort = Completer<void>();
    // 手写 Mozilla/5.0 在 Dart 客户端可复现 Nasdaq 响应超时，沿用原生标识。
    final request = http.AbortableRequest(
      'GET',
      uri,
      abortTrigger: abort.future,
    );
    if (accept != null) request.headers['Accept'] = accept;
    try {
      final bytes = await _client
          .send(request)
          .then((response) async {
            final code = response.statusCode;
            observeRetry(code, response.headers);
            if (code != 200) {
              await response.stream.listen(null).cancel();
              if (code == 404 && onNotFound != null) return null;
              throw http.ClientException('HTTP $code');
            }
            final body = BytesBuilder(copy: false);
            await for (final chunk in response.stream) {
              if (body.length + chunk.length > 3 * 1024 * 1024) {
                throw const FormatException('Response too large');
              }
              body.add(chunk);
            }
            return body.takeBytes();
          })
          .timeout(
            timeout,
            onTimeout: () {
              abort.complete();
              throw TimeoutException('Response timeout', timeout);
            },
          );
      final result = bytes == null ? onNotFound! : await parse(bytes);
      // 较早发出的请求可能在收到 429 后才成功。
      if (!_breaker.isInCooldown) _breaker.onSuccess();
      return result;
    } catch (_) {
      if (!_breaker.isInCooldown) _breaker.onFailure();
      rethrow;
    }
  }
}
