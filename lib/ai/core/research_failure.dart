import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:sqlite3/sqlite3.dart' show SqliteException;
import 'package:xml/xml.dart';

/// A valid, explicit abstention. Never infer this from transport or parsing failures.
class InsufficientEvidence implements Exception {
  const InsufficientEvidence();
}

/// Only status and scheduling metadata may reach UI state. Never retain
/// request URLs, headers, raw exceptions or provider response bodies.
class ResearchFailure implements Exception {
  const ResearchFailure(this.key, {this.status, this.retryAt});
  final String key;
  final int? status;
  final DateTime? retryAt;

  factory ResearchFailure.httpStatus(
    int status, {
    String? retryAfter,
    DateTime? now,
  }) {
    final time = now ?? DateTime.now();
    DateTime? until;
    if (status == 429 || status == 503 && retryAfter != null) {
      final delay = int.tryParse(retryAfter ?? '');
      if (delay != null) {
        until = time.add(Duration(seconds: delay.clamp(1, 86400)));
      } else if (retryAfter != null) {
        try {
          until = HttpDate.parse(retryAfter);
        } on HttpException {
          /* default below */
        }
      }
      if (until == null || !until.isAfter(time)) {
        until = time.add(const Duration(minutes: 1));
      }
    }
    return ResearchFailure(
      switch (status) {
        401 || 403 => 'aiAccessDenied',
        408 || 504 => 'operationTimeout',
        429 => 'searchRateLimitShort',
        _ => 'aiServiceError',
      },
      status: status,
      retryAt: until,
    );
  }

  static ResearchFailure from(Object error) => switch (error) {
    ResearchFailure failure => failure,
    TimeoutException() => const ResearchFailure('operationTimeout'),
    HandshakeException() => const ResearchFailure('cryptoErrorNetworkTls'),
    SocketException() ||
    http.ClientException() ||
    HttpException() => const ResearchFailure('operationNetwork'),
    FormatException() ||
    XmlException() => const ResearchFailure('aiInvalidResponse'),
    FileSystemException() ||
    SqliteException() => const ResearchFailure('operationStorageError'),
    _ => const ResearchFailure('exploreFailure'),
  };
}

/// Session-only cooldown. A blocked retry never dispatches a request.
class ResearchCooldown<K> {
  final _blocked = <K, ResearchFailure>{};
  void check(K key) {
    final failure = _blocked[key];
    if (failure == null) return;
    if (failure.retryAt!.isAfter(DateTime.now())) throw failure;
    _blocked.remove(key);
  }

  Future<T> run<T>(K key, Future<T> Function() send) async {
    check(key);
    try {
      return await send();
    } on ResearchFailure catch (failure) {
      if (failure.retryAt != null) {
        _blocked.removeWhere((_, v) => !v.retryAt!.isAfter(DateTime.now()));
        final existing = _blocked[key];
        if (existing == null || existing.retryAt!.isBefore(failure.retryAt!)) {
          _blocked[key] = failure;
        }
      }
      rethrow;
    }
  }
}
