import 'package:assets/services/serde/replicated_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ReplicatedDocument seed() => ReplicatedDocument().apply('a', {}, {'one': 1});

  test(
    'independent offline edits converge without clocks or lost additions',
    () {
      final base = seed();
      final a = base.apply('a', base.visible, {...base.visible, 'two': 2});
      final b = base.apply('b', base.visible, {...base.visible, 'three': 3});
      final merged = a.merge(b);
      expect(merged.visible, {'one': 1, 'two': 2, 'three': 3});
      expect(
        storageFingerprint(merged.toJson()),
        storageFingerprint(b.merge(a).toJson()),
      );
      expect(
        storageFingerprint(merged.toJson()),
        storageFingerprint(merged.merge(a).toJson()),
      );
    },
  );

  test(
    'concurrent values converge and remain recoverable after resolution',
    () {
      final base = seed();
      final a = base.apply('a', base.visible, {'one': 2});
      final b = base.apply('b', base.visible, {'one': 3});
      final merged = a.merge(b);
      expect(
        merged.conflicts['one']!.values.map((v) => v.value),
        containsAll([2, 3]),
      );
      expect(merged.visible, b.merge(a).visible);
      final resolved = merged.apply('a', merged.visible, {'one': 4});
      expect(resolved.merge(b).visible, {'one': 4});
      expect(resolved.conflicts['one']!.length, 2);
    },
  );

  test('deleting the last record survives stale and concurrent devices', () {
    final base = seed();
    final deleted = base.apply('a', base.visible, {});
    final edited = base.apply('b', base.visible, {'one': 2, 'new': 3});
    final merged = deleted.merge(edited).merge(base);
    expect(merged.visible, {'new': 3});
    expect(merged.winner('one')!.deleted, isTrue);
    expect(merged.conflicts['one']!.length, 2);
    final roundtrip = ReplicatedDocument.fromJson(merged.toJson());
    expect(roundtrip.merge(base).visible, {'new': 3});
  });

  test('unchanged local snapshot does not erase unseen remote additions', () {
    final base = seed();
    final remote = base.apply('b', base.visible, {'one': 1, 'new': 2});
    final unchanged = base.apply('a', base.visible, base.visible);
    expect(unchanged.merge(remote).visible, remote.visible);
  });

  test(
    'legitimate empty document is distinct from placeholders and damage',
    () {
      expect(
        ReplicatedDocument.fromJson(ReplicatedDocument().toJson()).visible,
        isEmpty,
      );
      for (final bad in [
        <String, dynamic>{},
        {'schema': 1, 'records': {}, 'conflicts': []},
      ]) {
        expect(() => ReplicatedDocument.fromJson(bad), throwsFormatException);
      }
    },
  );
}
