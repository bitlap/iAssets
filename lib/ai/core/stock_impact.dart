import 'research_plan.dart';
import 'research_types.dart';

enum ImpactDirection { positive, negative, neutral, uncertain }

enum ImpactChange { stronger, weaker, stable, reversed }

/// The name and ticker are always taken from the linked company, never generated.
class StockImpact {
  const StockImpact._(
    this.stock,
    this.direction,
    this.severity,
    this.horizon,
    this.reason,
    this.risk,
    this.ids,
    this.change,
  );
  final ResearchStock stock;
  final ImpactDirection direction;
  final int? severity;
  final String horizon, reason, risk;
  final List<String> ids;
  final ImpactChange? change;

  Json toJson() => {
    'stock': {
      'id': stock.id,
      'code': stock.code,
      'name': stock.name,
      'alias': stock.alias,
    },
    'direction': direction.name,
    'severity': severity,
    'horizon': horizon,
    'reason': reason,
    'risk': risk,
    'ids': ids,
    if (change != null) 'change': change!.name,
  };

  /// A bad optional row must not invalidate other companies or the report.
  /// Only the local snapshot may provide identities. Model references are
  /// one-based and must agree with the ticker and the cited report evidence.
  static List<StockImpact> parse(
    Object? rows, {
    required Set<String> cited,
    List<ResearchStock>? stocks,
    List<String> evidence = const [],
    Set<String> previous = const {},
  }) {
    if (rows is! List || stocks?.isEmpty == true) return const [];
    final result = <StockImpact>[];
    final seen = <String>{};
    final link = RegExp(r'https?://|www\.', caseSensitive: false);
    for (final row in rows.whereType<Json>()) {
      final ResearchStock stock;
      if (stocks == null) {
        if (row['stock'] case {
          'id': String id,
          'code': String code,
          'name': String name,
        }) {
          final alias = row['stock']['alias'];
          stock = ResearchStock(id, code, name, alias is String ? alias : '');
        } else {
          continue;
        }
      } else {
        final index = row['stock'];
        if (index is! int || index < 1 || index > stocks.length) continue;
        stock = stocks[index - 1];
        if (row['symbol'] != stock.code) continue;
      }
      final dir = ImpactDirection.values
          .where((d) => d.name == row['direction'])
          .firstOrNull;
      final n = row['severity'];
      if (dir == null ||
          !(switch (dir) {
            ImpactDirection.uncertain => n == null,
            ImpactDirection.neutral => n is int && n == 0,
            _ => n is int && n >= 1 && n <= 3,
          })) {
        continue;
      }
      final refs = row['ids'];
      if (refs is! List ||
          refs.length > cited.length ||
          (refs.isEmpty && dir != ImpactDirection.uncertain)) {
        continue;
      }
      final ids = <String>{
        for (final id in refs)
          if (stocks == null && id is String)
            id
          else if (stocks != null &&
              id is int &&
              id >= 1 &&
              id <= evidence.length)
            evidence[id - 1],
      };
      if (ids.length != refs.length || !cited.containsAll(ids)) continue;
      final reason = row['reason'],
          risk = row['risk'] ?? '',
          horizon = row['horizon'] ?? '';
      if (reason is! String ||
          risk is! String ||
          horizon is! String ||
          reason.trim().isEmpty ||
          reason.length > 320 ||
          risk.length > 240 ||
          horizon.length > 64 ||
          link.hasMatch('$reason $risk $horizon') ||
          !seen.add(stock.id)) {
        continue;
      }
      final paired =
          stocks == null ||
          (ids.any(previous.contains) &&
              ids.any((id) => !previous.contains(id)));
      final change = paired && (n ?? 0) > 0
          ? ImpactChange.values
                .where((c) => c.name == row['change'])
                .firstOrNull
          : null;
      result.add(
        StockImpact._(
          stock,
          dir,
          n,
          horizon.trim(),
          reason.trim(),
          risk.trim(),
          List.unmodifiable(ids),
          change,
        ),
      );
    }
    result.sort((a, b) {
      final order = (b.severity ?? -1).compareTo(a.severity ?? -1);
      return order != 0 ? order : a.stock.code.compareTo(b.stock.code);
    });
    return List.unmodifiable(result);
  }
}
