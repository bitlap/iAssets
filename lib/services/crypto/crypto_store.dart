import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../config/app_config.dart';
import '../../models/crypto/crypto_models.dart';
import '../../utils/trading_day_util.dart';
import '../pro_service.dart';
import 'exchange_client.dart';

abstract interface class CryptoPersistence {
  Future<String?> readConnections();
  Future<void> saveConnection(String id, String value);
  Future<void> removeConnections(List<String> ids);
  Future<void> clearLegacyCache();
}

/// iOS 使用可同步的钥匙串，Android 使用仅本机的 AndroidKeyStore。
class DeviceCryptoPersistence implements CryptoPersistence {
  static const _channel = MethodChannel('org.bitlap.assets/crypto-storage');
  @override
  Future<String?> readConnections() =>
      _channel.invokeMethod<String>('readConnections');
  @override
  Future<void> saveConnection(String id, String value) =>
      _channel.invokeMethod<void>('saveConnection', {'id': id, 'value': value});
  @override
  Future<void> removeConnections(List<String> ids) =>
      _channel.invokeMethod<void>('removeConnections', ids);
  @override
  Future<void> clearLegacyCache() =>
      _channel.invokeMethod<void>('clearLegacyCache');
}

class TestedConnection {
  final ExchangeConnection connection;
  final CryptoSnapshot snapshot;
  final DateTime testedAt;
  final String _fingerprint;
  TestedConnection._(this.connection, this.snapshot, this.testedAt)
    : _fingerprint = _identity(connection);
}

String _identity(ExchangeConnection c) =>
    sha256.convert(utf8.encode(jsonEncode(c.toSecureJson()))).toString();

class CryptoStore extends ChangeNotifier {
  static final instance = CryptoStore();
  final ExchangeReader reader;
  final CryptoPersistence persistence;
  final DateTime Function() now;
  final bool Function() canAccess;
  CryptoStore({
    ExchangeReader? reader,
    CryptoPersistence? persistence,
    DateTime Function()? clock,
    bool Function()? canAccess,
  }) : reader = reader ?? ExchangeClient(),
       persistence = persistence ?? DeviceCryptoPersistence(),
       now = clock ?? DateTime.now,
       canAccess = canAccess ?? (() => ProService.instance.isPro);

  List<ExchangeConnection> _connections = [];
  List<ExchangeConnection> _storedConnections = [];
  Map<String, List<String>> _connectionAliases = {};
  final Map<String, CryptoSnapshot> _snapshots = {};
  final Map<String, CryptoSnapshot> _valuationSnapshots = {};
  final Map<String, CryptoSyncException> _errors = {};
  List<ExchangeConnection> get connections => List.unmodifiable(_connections);
  Map<String, CryptoSyncException> get errors => Map.unmodifiable(_errors);

  /// A portfolio snapshot stores the scope digest, never the connection details.
  static final emptyValuationCoverage = sha256
      .convert(utf8.encode('[]'))
      .toString();

  String get valuationCoverage {
    final accounts =
        _connections
            .map(
              (account) => jsonEncode([
                account.exchange.name,
                account.region,
                account.accountId,
              ]),
            )
            .toList()
          ..sort();
    return sha256.convert(utf8.encode(jsonEncode(accounts))).toString();
  }

  CryptoSyncException? storageError;
  bool initialized = false;
  bool syncing = false;
  Future<void>? _initializing;
  Future<bool>? _refreshing;
  DateTime? _lastCompleteRefresh;

  bool get isRefreshDue {
    final last = _lastCompleteRefresh;
    if (last == null || !initialized || incomplete) return true;
    final current = now().toLocal();
    final previous = last.toLocal();
    final age = current.difference(previous);
    return age.isNegative ||
        age >= const Duration(minutes: AppConfig.quoteCacheTTLMin) ||
        current.year != previous.year ||
        current.month != previous.month ||
        current.day != previous.day ||
        TradingDayUtil.tradingDayKey(current) !=
            TradingDayUtil.tradingDayKey(previous);
  }

  Future<void> _writes = Future.value();

  CryptoSnapshot? snapshot(String id) {
    if (_connections.any(
      (c) => c.id == id && c.exchange != CryptoExchange.binance,
    )) {
      return null;
    }
    final s = _snapshots[id];
    return s == null || now().isBefore(s.updatedAt) ? null : s;
  }

  DateTime? updatedAt(String id) => _snapshots[id]?.updatedAt;
  Decimal get totalUsd => _connections.fold(
    Decimal.zero,
    (value, c) => value + (snapshot(c.id)?.totalUsd ?? Decimal.zero),
  );
  Decimal subtotal(CryptoWalletKind kind) => _connections.fold(
    Decimal.zero,
    (value, c) => value + (snapshot(c.id)?.subtotal(kind) ?? Decimal.zero),
  );
  bool get incomplete =>
      storageError != null ||
      _connections.any(
        (c) =>
            snapshot(c.id) == null ||
            !snapshot(c.id)!.complete ||
            _errors.containsKey(c.id),
      );
  DateTime? get oldestUpdate {
    final times = _connections
        .map((c) => snapshot(c.id)?.updatedAt)
        .whereType<DateTime>()
        .toList();
    if (times.isEmpty) return null;
    times.sort();
    return times.first;
  }

  /// 缺少任一账户的可用估值时返回空值，让组件继续显示已有共享快照。
  CryptoValuation? get cachedValuation {
    if (!initialized || storageError != null) return null;
    var total = Decimal.zero;
    DateTime? updatedAt;
    for (final connection in _connections) {
      final value = _valuationSnapshots[connection.id];
      if (connection.exchange != CryptoExchange.binance ||
          value == null ||
          now().isBefore(value.updatedAt)) {
        return null;
      }
      total += value.totalUsd;
      if (updatedAt == null || value.updatedAt.isBefore(updatedAt)) {
        updatedAt = value.updatedAt;
      }
    }
    return CryptoValuation(totalUsd: total, updatedAt: updatedAt);
  }

  void _acceptSnapshot(String id, CryptoSnapshot next) {
    _snapshots[id] = next;
    final previous = _valuationSnapshots[id];
    if (!next.complete) {
      // 缺价得到的零值不能覆盖已知金额；首次不完整同步仍可展示已估值部分。
      if (!next.coverageComplete || next.totalUsd == Decimal.zero) return;
      if (previous != null) {
        final lostWalletValue = previous.wallets.any(
          (old) =>
              old.equityUsd != null &&
              !next.wallets.any(
                (wallet) =>
                    wallet.name == old.name &&
                    wallet.kind == old.kind &&
                    wallet.equityUsd != null,
              ),
        );
        final lostPrice = next.balances.any(
          (balance) =>
              balance.priceUsd == null &&
              previous.balances.any(
                (old) =>
                    old.wallet == balance.wallet &&
                    old.asset == balance.asset &&
                    old.priceUsd != null,
              ),
        );
        if (lostWalletValue || lostPrice) return;
      }
    }
    _valuationSnapshots[id] = next;
  }

  Future<void> initialize() => _initializing ??= _initialize();

  static bool _sameAccount(ExchangeConnection a, ExchangeConnection b) =>
      a.exchange == b.exchange &&
      a.region == b.region &&
      ((a.accountId.isNotEmpty && a.accountId == b.accountId) ||
          a.accountReferences.any(b.accountReferences.contains) ||
          (a.apiKey.isNotEmpty &&
              a.apiKey == b.apiKey &&
              a.secret == b.secret));

  Future<void> _readConnections() async {
    try {
      final raw = await persistence.readConnections();
      final rows = raw == null
          ? <ExchangeConnection>[]
          : (jsonDecode(raw) as List)
                .map(
                  (j) => ExchangeConnection.fromSecureJson(
                    Map<String, dynamic>.from(j),
                  ),
                )
                .toList();
      if (rows.map((c) => c.id).toSet().length != rows.length) {
        throw const FormatException();
      }
      rows.sort((a, b) => a.id.compareTo(b.id));
      // 两台离线设备可能分别添加同一交易所账户，合并后只估值一次。
      final groups = <List<ExchangeConnection>>[];
      for (final row in rows) {
        final matches = groups
            .where((g) => g.any((c) => _sameAccount(c, row)))
            .toList();
        final group = <ExchangeConnection>[row, for (final g in matches) ...g]
          ..sort((a, b) => a.id.compareTo(b.id));
        groups.removeWhere(matches.contains);
        groups.add(group);
      }
      final next = [for (final group in groups) group.first];
      final retained = {
        for (final c in next)
          if (_connections.any(
            (old) => old.id == c.id && _identity(old) == _identity(c),
          ))
            c.id,
      };
      _snapshots.removeWhere((id, _) => !retained.contains(id));
      _valuationSnapshots.removeWhere((id, _) => !retained.contains(id));
      _errors.removeWhere((id, _) => !retained.contains(id));
      _connectionAliases = {
        for (final group in groups)
          group.first.id: [for (final c in group) c.id],
      };
      _connections = next;
      _storedConnections = rows;
      storageError = null;
      if (initialized) notifyListeners();
    } catch (_) {
      storageError = const CryptoSyncException('storage');
      if (initialized) notifyListeners();
      throw const CryptoSyncException('storage');
    }
  }

  Future<void> _initialize() async {
    try {
      await _readConnections();
    } catch (_) {
      storageError = const CryptoSyncException('storage');
      _initializing = null;
      notifyListeners();
      return; // 钥匙串条目无法访问时，不得用空列表覆盖。
    }
    try {
      await persistence.clearLegacyCache();
    } catch (_) {
      // 下次启动时重试清理旧文件；不读取或写入任何资产快照文件。
    }
    initialized = true;
    storageError = null;
    notifyListeners();
  }

  Future<TestedConnection> test(ExchangeConnection c) async {
    if (!canAccess()) throw const ProRequiredException();
    await initialize();
    if (!canAccess()) throw const ProRequiredException();
    if (!initialized) throw const CryptoSyncException('storage');
    await _serialize(_readConnections);
    if (!canAccess()) throw const ProRequiredException();
    _requireSupported(c);
    _checkDuplicateCredentials(c);
    final s = await reader.read(c);
    if (!canAccess()) throw const ProRequiredException();
    if (s.accountId.isEmpty) throw const CryptoSyncException('response');
    final identified = c.identified(s.accountId, s.accountReferences);
    _checkDuplicate(identified);
    return TestedConnection._(identified, s, now());
  }

  void _requireSupported(ExchangeConnection connection) {
    if (connection.exchange != CryptoExchange.binance) {
      throw const CryptoSyncException('unsupportedExchange');
    }
  }

  void _checkDuplicate(ExchangeConnection c) {
    _checkDuplicateCredentials(c);
    if (_storedConnections.any(
      (existing) =>
          existing.id == c.id ||
          (existing.exchange == c.exchange &&
              existing.region == c.region &&
              (existing.accountId == c.accountId ||
                  existing.accountReferences.any(
                    c.accountReferences.contains,
                  ))),
    )) {
      throw const CryptoSyncException('duplicate');
    }
  }

  void _checkDuplicateCredentials(ExchangeConnection c) {
    if (_storedConnections.any(
      (existing) =>
          existing.exchange == c.exchange &&
          existing.region == c.region &&
          existing.apiKey == c.apiKey &&
          existing.secret == c.secret,
    )) {
      throw const CryptoSyncException('duplicateCredentials');
    }
  }

  Future<void> add(TestedConnection tested) async {
    if (!canAccess()) throw const ProRequiredException();
    if (!initialized ||
        now().difference(tested.testedAt) >= const Duration(minutes: 5) ||
        now().isBefore(tested.testedAt) ||
        _identity(tested.connection) != tested._fingerprint) {
      throw const CryptoSyncException('retest');
    }
    await _serialize(() async {
      if (!canAccess()) throw const ProRequiredException();
      await _readConnections();
      if (!canAccess()) throw const ProRequiredException();
      _checkDuplicate(tested.connection);
      final next = [..._connections, tested.connection];
      await persistence.saveConnection(
        tested.connection.id,
        jsonEncode(tested.connection.toSecureJson()),
      );
      _connections = next;
      _storedConnections = [..._storedConnections, tested.connection];
      _connectionAliases[tested.connection.id] = [tested.connection.id];
      _acceptSnapshot(tested.connection.id, tested.snapshot);
      _lastCompleteRefresh = null;
      notifyListeners();
    });
  }

  Future<void> remove(String id) => _serialize(() async {
    final aliases = _connectionAliases[id] ?? [id];
    await _readConnections();
    final ids = <String>{...aliases};
    for (final group in _connectionAliases.values) {
      if (group.any(ids.contains)) ids.addAll(group);
    }
    final next = _connections.where((c) => c.id != id).toList();
    await persistence.removeConnections(ids.toList());
    _connections = next.where((c) => !ids.contains(c.id)).toList();
    _storedConnections.removeWhere((c) => ids.contains(c.id));
    _connectionAliases.removeWhere((key, _) => ids.contains(key));
    _snapshots.removeWhere((key, _) => ids.contains(key));
    _valuationSnapshots.removeWhere((key, _) => ids.contains(key));
    _errors.removeWhere((key, _) => ids.contains(key));
    _lastCompleteRefresh = null;
    notifyListeners();
  });

  Future<void> _serialize(Future<void> Function() operation) {
    final task = _writes.then((_) => operation());
    _writes = task.catchError((Object _) {});
    return task;
  }

  Future<bool> refresh({bool force = true}) {
    if (!canAccess()) return Future.value(false);
    if (_refreshing case final running?) return running;
    if (!force && !isRefreshDue) return Future.value(true);
    final startedAt = now();
    _lastCompleteRefresh = null;
    final future = _refresh()
        .then((complete) {
          if (complete) _lastCompleteRefresh = startedAt;
          return complete;
        })
        .whenComplete(() => _refreshing = null);
    return _refreshing = future;
  }

  Future<bool> _refresh() async {
    if (!canAccess()) return false;
    final loaded = initialized;
    await initialize();
    if (!initialized || !canAccess()) return false;
    if (loaded) {
      try {
        await _serialize(_readConnections);
      } catch (_) {
        notifyListeners();
        return false;
      }
    }
    final targets = List<ExchangeConnection>.of(_connections);
    if (targets.isEmpty) {
      notifyListeners();
      return !incomplete;
    }
    final refreshed = <String, CryptoSnapshot>{};
    syncing = true;
    notifyListeners();
    try {
      // 按账户顺序请求，避免并发请求触发交易所限流。
      for (final c in targets) {
        if (!canAccess()) break;
        bool current() => _connections.any(
          (v) => v.id == c.id && _identity(v) == _identity(c),
        );
        try {
          _requireSupported(c);
          final s = await reader.read(c);
          if (!canAccess()) break;
          if (s.accountId != c.accountId) {
            throw const CryptoSyncException('accountChanged');
          }
          if (!current()) continue;
          _acceptSnapshot(c.id, s);
          refreshed[c.id] = s;
          _errors.remove(c.id);
        } catch (error) {
          if (!current()) continue;
          _errors[c.id] = error is CryptoSyncException
              ? error
              : const CryptoSyncException('network');
        }
        notifyListeners();
      }
      return canAccess() &&
          !incomplete &&
          _connections.every(
            (connection) =>
                identical(refreshed[connection.id], snapshot(connection.id)),
          );
    } finally {
      syncing = false;
      notifyListeners();
    }
  }
}
