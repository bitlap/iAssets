import 'dart:io';
import 'dart:math' as math;

import 'package:path_provider/path_provider.dart';

import '../config/asset_config.dart';
import '../models/asset_account.dart';
import '../models/asset_category.dart';
import '../models/stock_model.dart';
import '../utils/asset_calculator.dart';
import 'exchange_rate_service.dart';
import 'serde/file_io.dart';
import 'serde/replicated_document.dart';
import 'serde/replicated_file_store.dart';
import 'serde/storage_transaction.dart';

const portfolioStateFile = 'portfolio_history.json';
typedef AssetPoint = ({DateTime date, double value});
typedef AssetGroup = ({String kind, String? name});
typedef DailyAssetChange = ({
  double total,
  double? percent,
  double? exchangeRateChange,
  Map<AssetGroup, double> amounts,
});
typedef AssetBucket = ({
  String kind,
  String currency,
  String? name,
  String? market,
  String? account,
});

String _day(DateTime date) => date.toIso8601String().substring(0, 10);
DateTime _parseDay(String day) {
  final d = DateTime.tryParse(day);
  if (d == null || _day(d) != day) {
    throw const FormatException('Invalid portfolio date');
  }
  return d;
}

bool _currency(String code) =>
    ExchangeRateService.supportedCurrencies.contains(code) ||
    code == 'GBp' ||
    code == 'GBX';

/// One complete observation. Calendar day is local to the recording device;
/// ordering between observations uses UTC, never the file modification time.
class PortfolioDay {
  final String day;
  final DateTime captured;
  final DateTime? fetched, source;
  final Map<String, double> rates;
  final Map<AssetBucket, double> amounts;
  final Map<String, double>? legacy;
  PortfolioDay._(
    this.day,
    this.captured,
    this.fetched,
    this.source,
    this.rates,
    this.amounts, [
    this.legacy,
  ]);
  DateTime get date => _parseDay(day);

  static PortfolioDay? capture({
    required List<AssetBase> assets,
    required List<AssetCategory> categories,
    required List<StockModel> stocks,
    required double cryptoUsd,
    required DateTime now,
    required Map<String, double> rates,
    DateTime? fetched,
    DateTime? source,
  }) {
    final amounts = <AssetBucket, double>{};
    void add(
      String kind,
      String currency,
      double value, {
      String? name,
      String? market,
      String? account,
    }) {
      if (value == 0) return;
      final key = (
        kind: kind,
        currency: currency,
        name: name,
        market: market,
        account: account,
      );
      amounts[key] = (amounts[key] ?? 0) + value;
    }

    final names = {
      for (final c in categories)
        if (!c.isBuiltIn) c.id: AssetConfig.labelForCategory(c),
    };
    for (final a in assets) {
      add(
        a.type.name,
        a.currency,
        AssetCalculator.getAssetValue(a, a.currency),
        name: names[a.categoryKey],
      );
    }
    for (final s in stocks) {
      if (s.shares > 0) {
        add(
          'stock',
          s.currency,
          s.totalValue,
          market: s.marketType,
          account: s.institutionId,
        );
      }
    }
    // The exchange module provides a USD valuation. Never persist credentials,
    // connection identifiers, token balances or positions in portfolio history.
    add('crypto', 'USD', cryptoUsd);
    final fx = {
      for (final e in rates.entries)
        if (ExchangeRateService.supportedCurrencies.contains(e.key))
          e.key: e.value,
    };
    final result = PortfolioDay._(
      _day(now),
      now.toUtc(),
      fetched?.toUtc(),
      source?.toUtc(),
      Map.unmodifiable(fx),
      Map.unmodifiable(amounts),
    );
    if (!result.valid) return null;
    return result;
  }

  static PortfolioDay? current(
    List<AssetBase> assets,
    List<AssetCategory> categories,
    List<StockModel> stocks,
    double cryptoUsd, {
    DateTime? now,
  }) {
    final fx = ExchangeRateService();
    return capture(
      assets: assets,
      categories: categories,
      stocks: stocks,
      cryptoUsd: cryptoUsd,
      now: now ?? DateTime.now(),
      rates: fx.effectiveRates,
      fetched: fx.lastUpdatedAt,
      source: fx.sourceUpdatedAt,
    );
  }

  String get contentKey => storageFingerprint(toJson()..remove('captured'));
  bool get valid =>
      rates['USD'] == 1 &&
      rates.entries.every(
        (e) =>
            ExchangeRateService.supportedCurrencies.contains(e.key) &&
            e.value.isFinite &&
            e.value > 0,
      ) &&
      amounts.entries.every(
        (e) => _currency(e.key.currency) && e.value.isFinite,
      ) &&
      total('USD') != null;

  double? convert(AssetBucket key, String currency) {
    final factor = ExchangeRateService.conversionRateFrom(
      rates,
      key.currency,
      currency,
    );
    if (factor == null) return null;
    final value = amounts[key]! * factor;
    return value.isFinite ? value : null;
  }

  double? total(String currency, {bool includeCrypto = true}) {
    if (legacy != null) return legacy![currency];
    var sum = 0.0;
    for (final key in amounts.keys) {
      if (!includeCrypto && key.kind == 'crypto') continue;
      final value = convert(key, currency);
      if (value == null) return null;
      sum += value;
    }
    return sum.isFinite ? sum : null;
  }

  /// Balance changes include cash flows. Never substitute an older day or a
  /// total-only backup for yesterday's breakdown.
  DailyAssetChange? dailyChange(
    Iterable<PortfolioDay> history,
    String currency, {
    required bool includeCrypto,
  }) {
    final yesterday = _day(DateTime(date.year, date.month, date.day - 1));
    final prior = history.where((d) => d.day == yesterday).firstOrNull;
    if (prior == null || prior.legacy != null || legacy != null) return null;
    final before = prior.total(currency, includeCrypto: includeCrypto);
    final after = total(currency, includeCrypto: includeCrypto);
    if (before == null || after == null || !(after - before).isFinite) {
      return null;
    }
    final changes = <AssetGroup, double>{};
    double? exchangeRateChange = 0;
    for (final frame in [prior, this]) {
      for (final key in frame.amounts.keys) {
        if (!includeCrypto && key.kind == 'crypto') continue;
        final group = (kind: key.kind, name: key.name);
        final value = frame.convert(key, currency)!;
        changes[group] =
            (changes[group] ?? 0) + (frame == prior ? -value : value);
        if (frame == prior && exchangeRateChange != null) {
          // 固定昨日的原币余额，只替换成今天的快照汇率。
          final factor = ExchangeRateService.conversionRateFrom(
            rates,
            key.currency,
            currency,
          );
          exchangeRateChange = factor == null
              ? null
              : exchangeRateChange + (frame.amounts[key]! * factor - value);
        }
      }
    }
    if (changes.values.any((v) => !v.isFinite)) return null;
    return (
      total: after - before,
      percent: before > 0 ? (after - before) / before * 100 : null,
      exchangeRateChange: exchangeRateChange?.isFinite == true
          ? exchangeRateChange
          : null,
      amounts: changes,
    );
  }

  Map<String, dynamic> toJson() => {
    'day': day,
    if (legacy != null)
      'totals': legacy
    else ...{
      'captured': captured.toIso8601String(),
      if (fetched != null) 'fetched': fetched!.toIso8601String(),
      if (source != null) 'source': source!.toIso8601String(),
      'rates': rates,
      'amounts': [
        for (final e in amounts.entries)
          {
            'kind': e.key.kind,
            'currency': e.key.currency,
            'value': e.value,
            if (e.key.name != null) 'name': e.key.name,
            if (e.key.market != null) 'market': e.key.market,
            if (e.key.account != null) 'account': e.key.account,
          },
      ],
    },
  };

  static PortfolioDay fromJson(Object? raw) {
    const invalid = FormatException('Invalid portfolio observation');
    if (raw is! Map || raw['day'] is! String) throw invalid;
    final day = raw['day'] as String;
    final date = _parseDay(day);
    Map<String, double> numbers(Object? input) {
      if (input is! Map || input.isEmpty) throw invalid;
      final map = <String, double>{};
      for (final e in input.entries) {
        if (e.key is! String ||
            !_currency(e.key) ||
            e.value is! num ||
            !(e.value as num).isFinite) {
          throw invalid;
        }
        map[e.key] = (e.value as num).toDouble();
      }
      return Map.unmodifiable(map);
    }

    if (raw.containsKey('totals')) {
      if (raw.length != 2) throw invalid;
      return PortfolioDay._(
        day,
        date.toUtc(),
        null,
        null,
        const {},
        const {},
        numbers(raw['totals']),
      );
    }
    DateTime time(Object? value) {
      if (value is! String || !value.endsWith('Z')) throw invalid;
      return DateTime.parse(value);
    }

    if (raw['amounts'] is! List) throw invalid;
    final amounts = <AssetBucket, double>{};
    for (final v in raw['amounts'] as List) {
      if (v is! Map ||
          v['kind'] is! String ||
          v['currency'] is! String ||
          v['value'] is! num) {
        throw invalid;
      }
      final kind = v['kind'] as String;
      if (![
        'stock',
        'crypto',
        ...AssetType.values.map((t) => t.name),
      ].contains(kind)) {
        throw invalid;
      }
      if (kind == 'crypto' && v['currency'] != 'USD') throw invalid;
      if (kind != 'stock' && (v['market'] != null || v['account'] != null)) {
        throw invalid;
      }
      if ((kind == 'stock' || kind == 'crypto') && v['name'] != null) {
        throw invalid;
      }
      for (final k in ['name', 'market', 'account']) {
        if (v[k] != null && v[k] is! String) throw invalid;
      }
      final AssetBucket bucket = (
        kind: kind,
        currency: v['currency'],
        name: v['name'],
        market: v['market'],
        account: v['account'],
      );
      if (amounts.containsKey(bucket)) throw invalid;
      amounts[bucket] = (v['value'] as num).toDouble();
    }
    final captured = time(raw['captured']);
    if (captured
            .difference(DateTime.utc(date.year, date.month, date.day))
            .inHours
            .abs() >
        38) {
      throw invalid;
    }
    final result = PortfolioDay._(
      day,
      captured,
      raw['fetched'] == null ? null : time(raw['fetched']),
      raw['source'] == null ? null : time(raw['source']),
      numbers(raw['rates']),
      Map.unmodifiable(amounts),
    );
    if (!result.valid) throw invalid;
    return result;
  }

  List<PortfolioDay> demo() {
    final random = math.Random(74);
    final factors = <String, double>{};
    final rows = <PortfolioDay>[];
    for (int i = 0; i <= 540; i++) {
      final d = DateTime(date.year, date.month, date.day - i);
      final data = <AssetBucket, double>{};
      final fx = <String, double>{};
      for (final e in rates.entries) {
        fx[e.key] = e.key == 'USD'
            ? 1
            : e.value *
                  (1 +
                      .018 *
                          math.sin(i * .038 + e.key.codeUnitAt(0)) *
                          (1 - math.exp(-i * .1)));
      }
      for (final kind in amounts.keys.map((k) => k.kind).toSet()) {
        factors[kind] = i == 0
            ? 1
            : factors[kind]! *
                  (.9995 +
                      (random.nextDouble() - .5) *
                          (kind == 'crypto'
                              ? 0.034
                              : kind == 'stock'
                              ? 0.021
                              : 0.004));
      }
      for (final e in amounts.entries) {
        data[e.key] = e.value * factors[e.key.kind]!;
      }
      rows.add(PortfolioDay._(_day(d), d.toUtc(), d.toUtc(), null, fx, data));
    }
    return rows.reversed.toList();
  }
}

/// Independent records for concurrent devices. A single observation supplies
/// both the chart and breakdown; totals from two devices are never added.
class AssetHistory {
  final String directory;
  final Future<Directory> Function() support;
  late final ReplicatedFileStore store;
  AssetHistory(
    this.directory, {
    this.support = getApplicationSupportDirectory,
    String? cloudDirectory,
    Future<String> Function()? deviceIdentity,
    Future<void> Function(String, String, String)? writeReplica,
    Future<String> Function(String, String)? readReplica,
    void Function(Object?)? onCloudError,
  }) {
    store = ReplicatedFileStore(
      directory,
      portfolioStateFile,
      cloudDirectory: cloudDirectory,
      deviceIdentity: deviceIdentity,
      readReplica: readReplica,
      writeReplica: writeReplica,
      onCloudError: onCloudError,
      readLegacy: _legacy,
      checkExternalLegacy: true,
      compatibilityFiles: (_, _) => {},
      validateEntities: (data) {
        for (final e in data.entries) {
          final day = PortfolioDay.fromJson(e.value);
          if (!e.key.startsWith('${day.day}/') ||
              !RegExp(r'^[a-f0-9]{64}$').hasMatch(e.key.substring(11))) {
            throw const FormatException('Invalid portfolio identity');
          }
        }
      },
    );
  }

  Future<Map<String, Object?>> _legacy() async {
    final folder = await support();
    final totals = <String, Map<String, double>>{};
    if (await folder.exists()) {
      await for (final f in folder.list(followLinks: false)) {
        if (f is! File) continue;
        final file = f.uri.pathSegments.last;
        final code = RegExp(r'^portfolio_daily_([A-Z]{3})\.json$')
            .firstMatch(file)
            ?.group(1);
        if (code == null || !_currency(code)) continue;
        for (final row in await readJson(folder.path, file)) {
          final date = row['day'] as String;
          _parseDay(date);
          totals.putIfAbsent(date, () => {})[code] = (row['value'] as num)
              .toDouble();
        }
      }
    }
    return {
      for (final e in totals.entries)
        '${e.key}/${storageFingerprint(e.value)}': {
          'day': e.key,
          'totals': e.value,
        },
    };
  }

  static List<PortfolioDay> parseBackup(Object? raw) {
    if (raw is! List) throw const FormatException('Invalid portfolio history');
    final rows = raw.map(PortfolioDay.fromJson).toList();
    if (rows.map((r) => r.day).toSet().length != rows.length) {
      throw const FormatException('Duplicate portfolio date');
    }
    return rows;
  }

  static List<PortfolioDay> _days(Map<String, Object?> data) {
    final byDay = <String, PortfolioDay>{};
    for (final key in data.keys.toList()..sort()) {
      final item = PortfolioDay.fromJson(data[key]);
      final old = byDay[item.day];
      if (old?.legacy != null && item.legacy != null) {
        byDay[item.day] = PortfolioDay.fromJson({
          'day': item.day,
          'totals': {...old!.legacy!, ...item.legacy!},
        });
      } else if (old == null ||
          old.legacy != null ||
          item.legacy == null && !item.captured.isBefore(old.captured)) {
        byDay[item.day] = item;
      }
    }
    return byDay.values.toList();
  }

  Future<List<PortfolioDay>> read() async =>
      _days((await store.read()).visible);

  Future<List<PortfolioDay>> observe(
    PortfolioDay observation, {
    bool Function()? isCurrent,
  }) => StorageTransaction.guard(directory, () async {
    final state = await store.read();
    final key = '${observation.day}/${await store.writerSlot()}';
    if (isCurrent?.call() == false) return _days(state.visible);
    final json = observation.toJson();
    if (state.visible[key] case final Map old) {
      final previous = PortfolioDay.fromJson(old);
      if (previous.captured.isAfter(observation.captured) ||
          storageFingerprint({...old}..remove('captured')) ==
              storageFingerprint({...json}..remove('captured'))) {
        return _days(state.visible);
      }
    }
    final updated = await store.update(
      (current) => {...current, key: json},
      baseRevision: state.revision,
    );
    return _days(updated.visible);
  });

  Future<void> restore(List<PortfolioDay> days) =>
      StorageTransaction.guard(directory, () async {
        final state = await store.read();
        await store.update(
          (_) => {
            for (final d in days)
              '${d.day}/${storageFingerprint(d.toJson())}': d.toJson(),
          },
          baseRevision: state.revision,
        );
      });
}
