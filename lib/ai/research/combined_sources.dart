import '../core/research_runtime.dart';

/// A candidate's newest headline is an upper bound on its newest relevant one.
/// Keep the final inputs in subscription order for stable synthesis batches.
class CombinedSources {
  CombinedSources(this.limit);
  final int limit;
  final _times = <String, DateTime>{};
  final _order = <String, int>{};

  static DateTime _latest(List<PublicEvidence> items) =>
      items.map((e) => e.publishedAt).reduce((a, b) => a.isAfter(b) ? a : b);

  int _compare(String a, String b, Map<String, DateTime> dates) {
    final time = dates[b]!.compareTo(dates[a]!);
    return time != 0 ? time : _order[a]!.compareTo(_order[b]!);
  }

  Iterable<MapEntry<String, List<PublicEvidence>>> candidates(
    Map<String, List<PublicEvidence>> packets,
  ) sync* {
    if (packets.length <= limit) {
      yield* packets.entries;
      return;
    }
    final bounds = <String, DateTime>{};
    for (final entry in packets.entries) {
      if (entry.value.isEmpty) continue;
      _order[entry.key] = _order.length;
      bounds[entry.key] = _latest(entry.value);
    }
    final ids = bounds.keys.toList()..sort((a, b) => _compare(a, b, bounds));
    for (final id in ids) {
      if (_times.length == limit) {
        final last = _last;
        final t = bounds[id]!.compareTo(_times[last]!);
        if (t < 0 || (t == 0 && _order[id]! > _order[last]!)) break;
      }
      yield MapEntry(id, packets[id]!);
    }
  }

  String get _last =>
      _times.keys.reduce((a, b) => _compare(a, b, _times) > 0 ? a : b);

  void add(String id, List<PublicEvidence> relevant) {
    if (relevant.isEmpty) return;
    _order.putIfAbsent(id, () => _order.length);
    _times[id] = _latest(relevant);
    if (_times.length > limit) _times.remove(_last);
  }

  Iterable<String> get selected => _order.keys.where(_times.containsKey);
}
