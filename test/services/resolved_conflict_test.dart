import 'dart:io';
import 'package:assets/services/serde/replicated_file_store.dart';
import 'package:assets/services/serde/replicated_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'resolved items stay out of pending lists across restart, stale replicas and later conflicts',
    () async {
      final root = await Directory.systemTemp.createTemp('resolved-conflicts-');
      addTearDown(() => root.delete(recursive: true));
      final cloud = await Directory('${root.path}/cloud').create();
      for (final name in ['a', 'b', 'stale', 'fresh']) {
        await Directory('${root.path}/$name').create();
      }
      ReplicatedFileStore make(String device) => ReplicatedFileStore(
        '${root.path}/$device',
        'state.json',
        validateEntities: (_) {},
        readLegacy: () async => {},
        compatibilityFiles: (data, _) => {'data.json': data},
        cloudDirectory: cloud.path,
      );
      final a = make('a'), b = make('b'), stale = make('stale');
      a.cloudDirectory = b.cloudDirectory = null;
      await a.update((_) => {'item/x': 'A'});
      await b.update((_) => {'item/x': 'B'});
      a.cloudDirectory = b.cloudDirectory = cloud.path;
      await a.read();
      await b.read();
      await a.read();
      final archived = (await a.conflicts())['item/x']!;
      expect(await a.conflicts(unresolvedOnly: true), isNotEmpty);
      await stale
          .read(); // Keep an unresolved replica offline during the decision.
      final old = await stale.read();
      stale.cloudDirectory = null;
      final chosen = archived.firstWhere((v) => v['value'] == 'A');
      // 本机恢复完成即移出待解决列表；不需要等待另一台设备接收。
      a.cloudDirectory = null;
      final projection = File('${root.path}/a/data.json');
      await projection.delete();
      await Directory(projection.path).create();
      await expectLater(
        a.resolve('item/x', storageFingerprint(chosen)),
        throwsA(isA<FileSystemException>()),
      );
      expect(await a.conflicts(unresolvedOnly: true), isNotEmpty);
      await Directory(projection.path).delete();
      await a.resolve('item/x', storageFingerprint(chosen));
      expect(await a.conflicts(unresolvedOnly: true), isEmpty);
      expect(await a.recoveryArchive(), isNotEmpty);
      a.cloudDirectory = cloud.path;
      await a.read();
      await b.read();
      expect(await b.conflicts(unresolvedOnly: true), isEmpty);
      expect(await make('a').conflicts(unresolvedOnly: true), isEmpty);
      final fresh = make('fresh');
      await fresh.read();
      expect(await fresh.conflicts(unresolvedOnly: true), isEmpty);
      // 历史归档导入仅保留恢复备选，不将已解决项重新标成待处理。
      final archive = await a.recoveryArchive();
      await fresh.importRecoveryArchive(archive);
      expect(await fresh.conflicts(unresolvedOnly: true), isEmpty);
      // 已知决策之外的离线改动是真正的新冲突，应重新出现。
      await stale.update(
        (data) => {...data, 'item/x': 'new offline edit'},
        baseRevision: old.revision,
      );
      stale.cloudDirectory = cloud.path;
      await stale.read();
      await a.read();
      final next = await a.conflicts(unresolvedOnly: true);
      expect(next, isNotEmpty);
      expect(next['item/x'], hasLength(2));
      expect(next['item/x']!.map((v) => v['value']), isNot(contains('B')));
      expect(
        next['item/x']!.map(storageFingerprint),
        isNot(contains(storageFingerprint(chosen))),
      );
    },
  );

  test(
    'rollback-dominated pending values still need review; archived history alone does not',
    () {
      final before = RecordVersion({'device': 1}, 'before');
      final current = RecordVersion({'device': 2}, 'after');
      final doc = ReplicatedDocument(
        records: {
          'x': [current],
        },
        pending: {
          'x': [before],
        },
        conflicts: {
          'x': {before.fingerprint: before, current.fingerprint: current},
        },
      );
      expect(doc.needsResolution('x'), isTrue);
      doc.pending.clear();
      expect(doc.needsResolution('x'), isFalse);
      doc.pending['x'] = [
        RecordVersion({'device': 1}, 'after'),
      ];
      expect(doc.needsResolution('x'), isFalse);
    },
  );
}
