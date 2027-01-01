import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../feeds/feed_source.dart';
import '../feeds/statistic_labels.dart';
import '../platform/research_channel.dart';
import 'research_database.dart';

typedef TranslateBatch = Future<Map<String, String>> Function(
  List<String> lines,
  String target,
);

typedef ReadingLanguage = ({String tag, String name, bool selected});

/// Only public headlines may be persisted. Other reading translations stay in memory.
class HeadlineTranslations extends ChangeNotifier {
  HeadlineTranslations(this.db, {TranslateBatch? translate})
    : _translate = translate ?? translateOnDevice,
      _injected = translate != null;
  final ResearchDatabase? db;
  final TranslateBatch _translate;
  final bool _injected;
  static const _prefix = 'reading-target:';
  String? _target;
  String? get target => _target;
  String resolve(String appLocale) => _target ?? appLocale;
  bool available = false;
  bool automatic = true;
  bool saving = false;
  Future<void>? _ready;
  Future<void> initialize() => _ready ??= _load();

  Future<void> _load() async {
    if (!_injected && !Platform.isIOS) return;
    try {
      if (!_injected &&
          await exploreChannel.invokeMethod<bool>('canTranslateHeadlines') !=
              true) {
        return;
      }
      final settings = await db?.run(
        (d) => d
            .select(
              "SELECT key FROM settings WHERE key='original-headlines' OR key GLOB '$_prefix*'",
            )
            .map((row) => row['key'] as String)
            .toList(),
      );
      automatic = !(settings?.contains('original-headlines') ?? false);
      _target = settings
          ?.where((s) => s.startsWith(_prefix))
          .firstOrNull
          ?.substring(_prefix.length);
      available = true;
      notifyListeners();
    } catch (_) {
      // A missing bridge or unreadable preference must never hide a headline.
    }
  }

  Future<void> setAutomatic(bool next) => _save(next, _target);
  Future<void> setTarget(String? next) => _save(automatic, next);

  Future<void> _save(bool enabled, String? tag) async {
    if (saving || (enabled == automatic && tag == _target)) return;
    saving = true;
    notifyListeners();
    try {
      await db?.run((d) {
        d.execute(
          enabled
              ? "DELETE FROM settings WHERE key='original-headlines'"
              : "INSERT OR IGNORE INTO settings VALUES('original-headlines')",
        );
        d.execute("DELETE FROM settings WHERE key GLOB '$_prefix*'");
        if (tag != null) {
          d.execute('INSERT INTO settings VALUES(?)', ['$_prefix$tag']);
        }
      });
      automatic = enabled;
      _target = tag;
    } finally {
      saving = false;
      notifyListeners();
    }
  }

  Future<List<ReadingLanguage>> languages(String locale) async {
    final rows = await exploreChannel
        .invokeListMethod<dynamic>('readingLanguages', {
          'target': resolve(locale),
          'locale': locale,
        })
        .timeout(const Duration(seconds: 15));
    return [
      for (final row in rows ?? const [])
        (
          tag: row['tag'] as String,
          name: row['name'] as String,
          selected: row['selected'] == true,
        ),
    ];
  }

  Future<String> prepareTarget(
    String? next,
    String locale,
    String cancel,
  ) async =>
      await exploreChannel.invokeMethod<String>('prepareReadingTarget', {
        'locale': locale,
        'target': next ?? locale,
        'cancel': cancel,
      }) ??
      'unavailable';

  /// Only a direct tap may bring up the system language download sheet.
  Future<String> prepare(
    Iterable<String> texts,
    String tag,
    String cancel,
  ) async {
    try {
      return await exploreChannel.invokeMethod<String>(
            'prepareReadingTranslation',
            {
              'lines': texts.toSet().take(12).toList(),
              'target': tag,
              'cancel': cancel,
            },
          ) ??
          'unavailable';
    } catch (_) {
      return 'unavailable';
    }
  }

  static Future<Map<String, String>> translateOnDevice(
    List<String> lines,
    String target,
  ) async =>
      await exploreChannel
          .invokeMapMethod<String, String>('reportTranslations', {
            'lines': lines,
            'target': target,
          })
          .timeout(const Duration(seconds: 12)) ??
      const {};

  final _memory = <(String, String), String>{};
  final _publicTitles = <(String, String)>{};
  final _pending = <(String, String), Completer<String?>>{};
  bool _working = false;

  String? peek(String text, String target) =>
      StatisticLabels.local(text, target) ?? _memory[(text, target)];
  Future<String?> lookup(
    String text,
    String target, {
    bool publicTitle = false,
  }) {
    final key = (text, target);
    if (!available || text.trim().isEmpty || target.isEmpty) {
      return Future.value();
    }
    final hit = peek(text, target);
    if (hit != null) return Future.value(hit);
    if (publicTitle) _publicTitles.add(key);
    final future = _pending.putIfAbsent(key, Completer<String?>.new).future;
    if (!_working) {
      _working = true;
      Timer.run(_drain);
    }
    return future;
  }

  Future<void> _drain() async {
    while (_pending.isNotEmpty) {
      final target = _pending.keys.first.$2;
      final lines = _pending.keys
          .where((k) => k.$2 == target)
          .take(12)
          .map((k) => k.$1)
          .toList();
      final keys = {
        for (final text in lines)
          if (_publicTitles.contains((text, target)))
            text: researchId('headline-v1\u0000$target\u0000$text'),
      };
      final values = <String, String>{};
      try {
        final cached = await _read(db, keys.values.toList());
        for (final text in lines) {
          if (cached[keys[text]] case final value?) values[text] = value;
        }
        final missing = lines
            .where((line) => !values.containsKey(line))
            .toList();
        if (missing.isNotEmpty) {
          final translated = await _translate(missing, target);
          final writes = <String, String>{};
          for (final original in missing) {
            final value = translated[original]?.trim();
            if (value == null || value.isEmpty || value == original) continue;
            values[original] = value;
            if (keys[original] case final digest?) writes[digest] = value;
          }
          if (writes.isNotEmpty) await _write(db, writes);
        }
      } catch (_) {
        // No negative entries: a language pack may be installed later.
      } finally {
        for (final text in lines) {
          final key = (text, target);
          final value = values[text];
          if (value != null) _memory[key] = value;
          _publicTitles.remove(key);
          _pending.remove(key)!.complete(value);
        }
        while (_memory.length > 256) {
          _memory.remove(_memory.keys.first);
        }
      }
    }
    _working = false;
  }

  static Future<Map<String, String>> _read(
    ResearchDatabase? db,
    List<String> keys,
  ) async {
    if (db == null || keys.isEmpty) return {};
    try {
      return await db.run((d) {
        final placeholders = List.filled(keys.length, '?').join(',');
        return {
          for (final row in d.select(
            'SELECT digest,title FROM headline_translations WHERE digest IN ($placeholders)',
            keys,
          ))
            row['digest'] as String: row['title'] as String,
        };
      });
    } catch (_) {
      return {};
    }
  }

  static Future<void> _write(
    ResearchDatabase? db,
    Map<String, String> entries,
  ) async {
    await db?.run((d) {
      for (final e in entries.entries) {
        d.execute('INSERT OR REPLACE INTO headline_translations VALUES(?,?)', [
          e.key,
          e.value,
        ]);
      }
      d.execute(
        'DELETE FROM headline_translations WHERE rowid IN (SELECT rowid FROM headline_translations ORDER BY rowid DESC LIMIT -1 OFFSET 2048)',
      );
    });
  }
}
