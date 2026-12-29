import '../asset_history.dart';
import 'closed_position.dart';
import 'replicated_document.dart';
import '../../models/stock_model.dart';
import '../../utils/stock_calculator.dart';
import '../../utils/exchange_session.dart';
import 'converters.dart';

class StockSnapshot {
  final List<StockModel> stocks;
  final Map<String, List<OperationRecord>> operations;
  final Map<String, List<DividendRecord>> dividends;
  final List<ClosedPosition> closed;
  final ReplicatedDocument? revision;
  final Map<String, Object?>? ordering;
  const StockSnapshot(
    this.stocks,
    this.operations,
    this.dividends, {
    this.closed = const [],
    this.revision,
    this.ordering,
  });
  StockSnapshot withRevision(ReplicatedDocument? value) => StockSnapshot(
    stocks,
    operations,
    dividends,
    closed: closed,
    revision: value,
    ordering: ordering,
  );

  StockSnapshot get recalculated => StockSnapshot(
    stocks.map((original) {
      final prefix = 'operation/${Uri.encodeComponent(original.positionKey)}/';
      final conflicted =
          revision?.records.keys.any(
            (id) => id.startsWith(prefix) && revision!.needsResolution(id),
          ) ??
          false;
      final stock = original.copyWith(hasTradeConflict: conflicted);
      final rows = operations[stock.positionKey];
      if (rows != null && rows.isNotEmpty) {
        return StockCalculator.recalculateFromRecords(stock, rows);
      }
      final knownHistory =
          revision?.records.keys.any((id) => id.startsWith(prefix)) ?? false;
      // 明确删除最后一条交易与旧版从未保存交易历史不同，不能继续导出旧的非零汇总。
      return knownHistory
          ? stock.copyWith(
              shares: 0,
              totalValue: 0,
              profitLossAmount: 0,
              profitLossPercent: 0,
              isPositive: true,
            )
          : stock;
    }).toList(),
    operations,
    dividends,
    closed: closed,
    revision: revision,
    ordering: ordering,
  );

  String get valuationKey => storageFingerprint([
    for (final stock in stocks)
      [
        stock.positionKey,
        stock.secid,
        stock.marketType,
        stock.institutionId,
        stock.shares,
        stock.currentPrice,
        stock.totalValue,
        stock.profitLossAmount,
        stock.currency,
        stock.hasTradeConflict,
      ],
    recordsToJson(operations),
    dividendRecordsToJson(dividends),
  ]);

  String get closeBackfillKey => storageFingerprint([
    for (final stock in stocks)
      [
        stock.positionKey,
        stock.securityKey,
        stock.currency,
        stock.shares,
        stock.isCustom,
        stock.hasTradeConflict,
      ],
    recordsToJson(operations),
    dividendRecordsToJson(dividends),
    for (final item in closed)
      [item.toJson(), revision?.needsResolution('closed/${item.id}') ?? false],
  ]);

  bool hasConfirmedFinalClose(DateTime now) {
    if (stocks.any((stock) => stock.shares != 0 || stock.hasTradeConflict)) {
      return false;
    }
    final sessions = <String, StockSession>{};
    return closed.any((position) {
      final saved = position.sale.date;
      final traded = position.sale.executedAt ?? saved;
      if (saved.isAfter(now) ||
          traded.isAfter(now) ||
          traded.isBefore(now.subtract(const Duration(days: 30)))) {
        return false;
      }
      final zone = ExchangeSession.exchangeZone(position.stock);
      final active = zone == null
          ? localPortfolioDay(saved) == localPortfolioDay(now)
          : traded.isAfter(
              sessions
                  .putIfAbsent(zone, () => StockSession.at(zone, now))
                  .previousClose,
            );
      return active &&
          revision?.needsResolution('closed/${position.id}') != true;
    });
  }

  Map<String, Object?> get entities {
    final result = <String, Object?>{};
    for (final position in closed) {
      final key = 'closed/${position.id}';
      if (result.containsKey(key)) {
        throw const FormatException('Duplicate closed position');
      }
      result[key] = {'data': position.toJson(), 'order': 0};
    }
    final stocksJson = stocksToJson(stocks);
    for (var i = 0; i < stocksJson.length; i++) {
      final data = stocksJson[i];
      final key =
          'stock/${Uri.encodeComponent((data['positionId'] ?? data['symbol']) as String)}';
      if (result.containsKey(key)) {
        throw const FormatException('Ambiguous security identity');
      }
      result[key] = {'data': data, 'order': i};
    }
    void add(String kind, List<Map<String, dynamic>> groups) {
      for (final group in groups) {
        final symbol = group['symbol'] as String;
        final rows = group['records'] as List;
        for (var i = 0; i < rows.length; i++) {
          final data = rows[i] as Map;
          final id = data['id'] as String;
          final key =
              '$kind/${Uri.encodeComponent(symbol)}/${Uri.encodeComponent(id)}';
          if (id.isEmpty || result.containsKey(key)) {
            throw const FormatException('Duplicate record identity');
          }
          final previous = ordering?[key];
          result[key] = {
            'symbol': symbol,
            'data': data,
            'order': previous is Map && previous['order'] is int
                ? previous['order']
                : i,
          };
        }
      }
    }

    add('operation', recordsToJson(operations));
    add('dividend', dividendRecordsToJson(dividends));
    return result;
  }

  factory StockSnapshot.fromEntities(Map<String, Object?> entities) {
    final closed = <ClosedPosition>[];
    final stocks = <Map<String, dynamic>>[];
    final operations = <String, List<Map<String, dynamic>>>{};
    final dividends = <String, List<Map<String, dynamic>>>{};
    final values = entities.entries.toList()
      ..sort((a, b) {
        final aParts = a.key.split('/'), bParts = b.key.split('/');
        final kind = aParts.first.compareTo(bParts.first);
        if (kind != 0) return kind;
        if ((aParts.first == 'operation' || aParts.first == 'dividend') &&
            aParts.length > 1 &&
            bParts.length > 1) {
          final group = aParts[1].compareTo(bParts[1]);
          if (group != 0) return group;
          int created(Object? value) {
            final data = value is Map ? value['data'] : null;
            if (data is! Map || data['operationTime'] is! String) return 0;
            final raw = data['operationTime'] as String;
            final explicitZone =
                raw.endsWith('Z') || RegExp(r'[+-]\d{2}:?\d{2}$').hasMatch(raw);
            // 旧版未附时区的字段按原始墙上时间排序，不随当前设备时区改变顺序。
            final stable = explicitZone
                ? raw
                : '$raw${raw.contains('T') ? 'Z' : 'T00:00:00Z'}';
            return DateTime.tryParse(stable)?.microsecondsSinceEpoch ?? 0;
          }

          final time = created(b.value).compareTo(created(a.value));
          if (time != 0) return time;
        }
        int order(Object? value) =>
            value is Map && value['order'] is int ? value['order'] as int : -1;
        final comparison = order(a.value).compareTo(order(b.value));
        return comparison == 0 ? a.key.compareTo(b.key) : comparison;
      });
    for (final e in values) {
      final value = e.value;
      if (value is! Map ||
          value['data'] is! Map ||
          value['order'] is! int ||
          (value['order'] as int) < 0) {
        throw const FormatException('Invalid stock entity');
      }
      final data = (value['data'] as Map).cast<String, dynamic>();
      if (e.key.startsWith('closed/')) {
        final position = ClosedPosition.fromJson(data);
        if (e.key != 'closed/${position.id}') {
          throw const FormatException('Closed position identity mismatch');
        }
        closed.add(position);
      } else if (e.key.startsWith('stock/')) {
        if (e.key !=
            'stock/${Uri.encodeComponent((data['positionId'] ?? data['symbol']) as String)}') {
          throw const FormatException('Stock identity mismatch');
        }
        stocks.add(data);
      } else {
        final kind = e.key.split('/').first;
        if (kind != 'operation' && kind != 'dividend') {
          throw const FormatException('Unknown stock entity');
        }
        final symbol = value['symbol'] as String;
        final id = data['id'] as String;
        if (e.key !=
            '$kind/${Uri.encodeComponent(symbol)}/${Uri.encodeComponent(id)}') {
          throw const FormatException('Record identity mismatch');
        }
        (kind == 'operation' ? operations : dividends)
            .putIfAbsent(symbol, () => [])
            .add(data);
      }
    }
    final snapshot = StockSnapshot(
      stocksFromJson(stocks),
      recordsFromJson([
        for (final e in operations.entries)
          {'symbol': e.key, 'records': e.value},
      ]),
      dividendRecordsFromJson([
        for (final e in dividends.entries)
          {'symbol': e.key, 'records': e.value},
      ]),
      closed: closed..sort((a, b) => b.sale.date.compareTo(a.sale.date)),
      ordering: entities,
    );
    // 严格编码也拒绝 NaN/Infinity，避免在下一次保存时才发现损坏。
    for (final stock in snapshot.stocks) {
      if (!stock.hasValidPositionIdentity) {
        throw const FormatException('Invalid position identity');
      }
      if (![
        stock.currentPrice,
        stock.shares,
        stock.totalValue,
        stock.profitLossAmount,
        stock.profitLossPercent,
        stock.changePercent,
      ].every((n) => n.isFinite)) {
        throw const FormatException('Non-finite stock data');
      }
    }
    for (final row in snapshot.operations.values.expand((v) => v)) {
      if (![row.amount, row.shares, row.fee].every((n) => n.isFinite)) {
        throw const FormatException('Non-finite operation data');
      }
    }
    for (final row in snapshot.dividends.values.expand((v) => v)) {
      if (![row.amount, row.shares, row.taxRate].every((n) => n.isFinite)) {
        throw const FormatException('Non-finite dividend data');
      }
    }
    return snapshot;
  }
}
