import 'package:assets/ai/platform/research_channel.dart';

import 'dart:io';

import 'package:assets/ai/storage/headline_translations.dart';
import 'package:assets/ai/storage/research_database.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ResearchDatabase db;
  late Directory temp;
  late List<(String, List<String>)> batches;
  Future<Map<String, String>> translate(List<String> lines, String tag) async {
    batches.add((tag, lines));
    return {for (final text in lines) text: '$tag $text'};
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('headline-tests');
    db = ResearchDatabase(temp);
    batches = [];
  });
  tearDown(() async => temp.delete(recursive: true));

  test(
    'reading language follows app until pinned and survives restart',
    () async {
      final first = HeadlineTranslations(db, translate: translate);
      await first.initialize();
      expect(first.resolve('zh-Hans'), 'zh-Hans');
      await first.setTarget('ja');
      await first.setAutomatic(false);
      final next = HeadlineTranslations(db, translate: translate);
      await next.initialize();
      expect(next.resolve('de'), 'ja');
      expect(next.automatic, isFalse);
      await next.setTarget(null);
      final last = HeadlineTranslations(db, translate: translate);
      await last.initialize();
      expect(last.resolve('de'), 'de');
      expect(last.automatic, isFalse);
    },
  );

  test(
    'language catalog and download use selected target without article text',
    () async {
      final service = HeadlineTranslations(db, translate: translate);
      await service.initialize();
      await service.setTarget('fr');
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(exploreChannel, (call) async {
        calls.add(call.method);
        expect(call.arguments['target'], 'fr');
        expect(call.arguments['lines'], isNull);
        if (call.method == 'readingLanguages') {
          expect(call.arguments['locale'], 'en');
          return [
            {'tag': 'ja', 'name': 'Japanese', 'status': 'download'},
          ];
        }
        expect(call.arguments['source'], 'ja');
        return 'ready';
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(exploreChannel, null),
      );
      final rows = await service.languages('en');
      expect(rows.single.status, 'download');
      expect(calls, ['readingLanguages']);
      expect(await service.download(rows.single.tag, 'en', 'Cancel'), 'ready');
      expect(calls.last, 'downloadReadingLanguage');
    },
  );

  test('offline misses never prompt until a tap and can be retried', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var prepared = false;
    messenger.setMockMethodCallHandler(exploreChannel, (call) async {
      expect(call.method, 'prepareReadingTranslation');
      expect(call.arguments['target'], 'zh-CN');
      expect(call.arguments['lines'], hasLength(12));
      prepared = true;
      return 'ready';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(exploreChannel, null));
    final service = HeadlineTranslations(
      db,
      translate: (lines, tag) async => prepared ? {'news': '资讯'} : {},
    );
    await service.initialize();
    expect(await service.lookup('news', 'zh-CN'), isNull);
    expect(prepared, isFalse);
    expect(
      await service.prepare(
        List.generate(15, (i) => 'headline $i'),
        'zh-CN',
        '取消',
      ),
      'ready',
    );
    expect(await service.lookup('news', 'zh-CN'), '资讯');
  });

  test('coalesces by target, chunks at 12 and persists only translated public titles', () async {
    final first = HeadlineTranslations(db, translate: translate);
    await first.initialize();
    expect(first.automatic, isTrue);
    final results = await Future.wait([
      for (var i = 0; i < 25; i++)
        first.lookup('news $i', 'zh-CN', publicTitle: true),
      first.lookup('news 0', 'zh-CN', publicTitle: true),
      first.lookup('news 0', 'zh-Hant-TW', publicTitle: true),
    ]);
    expect(batches.map((b) => b.$2.length), [12, 12, 1, 1]);
    expect(results.last, 'zh-Hant-TW news 0');
    expect(results.first, results[25]);
    expect(first.peek('news 0', 'zh-CN'), 'zh-CN news 0');
    await first.setAutomatic(false);
    final next = HeadlineTranslations(db, translate: translate);
    await next.initialize();
    expect(next.automatic, isFalse);
    expect(
      await next.lookup('news 0', 'zh-CN', publicTitle: true),
      'zh-CN news 0',
    );
    expect(batches.length, 4);
    expect(
      await next.lookup('updated', 'zh-CN', publicTitle: true),
      'zh-CN updated',
    );
    expect(batches.length, 5);
    await next.setAutomatic(true);
    final fresh = HeadlineTranslations(db, translate: translate);
    await fresh.initialize();
    expect(fresh.automatic, isTrue);
    expect(
      await db.run(
        (d) => d.select('SELECT count(*) n FROM model_usage').single['n'],
      ),
      0,
    );
  });
  test('does not persist missing packs or failures, retries after pack installation', () async {
    var attempts = 0;
    final service = HeadlineTranslations(
      db,
      translate: (lines, target) async {
        attempts++;
        if (attempts == 1) throw StateError('unavailable');
        if (attempts == 2) return {};
        return {'story': '新闻'};
      },
    );
    await service.initialize();
    expect(await service.lookup('story', 'zh', publicTitle: true), isNull);
    expect(await service.lookup('story', 'zh', publicTitle: true), isNull);
    expect(await service.lookup('story', 'zh', publicTitle: true), '新闻');
    expect(await service.lookup('story', 'zh', publicTitle: true), '新闻');
    expect(attempts, 3);
  });

  test(
    'summaries and claims stay in memory, only public titles reach SQLite',
    () async {
      final service = HeadlineTranslations(db, translate: translate);
      await service.initialize();
      await Future.wait([
        service.lookup('title', 'zh', publicTitle: true),
        service.lookup('summary', 'zh'),
        service.lookup('claim', 'zh'),
      ]);
      expect(batches.length, 1);
      expect(await service.lookup('claim', 'zh'), 'zh claim');
      expect(batches.length, 1);
      expect(
        await db.run(
          (d) => d
              .select('SELECT title FROM headline_translations')
              .map((r) => r['title'])
              .toList(),
        ),
        ['zh title'],
      );
      final next = HeadlineTranslations(db, translate: translate);
      await next.initialize();
      await Future.wait([
        next.lookup('title', 'zh', publicTitle: true),
        next.lookup('claim', 'zh'),
      ]);
      expect(batches.last.$2, ['claim']);
    },
  );
}
