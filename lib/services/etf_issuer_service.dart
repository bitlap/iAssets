import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../models/dividend_announcement.dart';
import 'public_request_queue.dart';
import 'public_data_client.dart';
import 'spdr_distributions.dart';

const _spdrUrl =
    'https://www.ssga.com/library-content/products/fund-data/etfs/us/spdr-etf-historical-distributions.xlsx';
const _timeout = Duration(seconds: 4);

/// 基金名称只决定向哪个发行人查询。最终匹配必须通过产品页或工作簿的代码校验。
enum EtfIssuer {
  vanguard,
  invesco,
  stateStreet;

  static EtfIssuer? identify(String name) {
    final lower = name.trim().toLowerCase();
    if (lower.startsWith('vanguard ')) return vanguard;
    if (lower.startsWith('invesco ')) return invesco;
    if (lower.startsWith('state street ') ||
        RegExp(r'\bspdr\b').hasMatch(lower)) {
      return stateStreet;
    }
    return null;
  }
}

class EtfIssuerService {
  final http.Client _client;
  final DateTime Function() _clock;
  EtfIssuerService(this._client, this._clock);

  final _sources = <EtfIssuer, PublicDataClient>{};
  final _queues = <EtfIssuer, PublicRequestQueue>{};
  late final _incomeCache = PublicLookup<List<DividendAnnouncement>>(
    _clock,
    ttl: const Duration(minutes: 5),
  );
  late final _book = PublicLookup<Map<String, List<SpdrIncome>>>(
    _clock,
    ttl: const Duration(minutes: 5),
  );
  late final _products = PublicLookup<String>(_clock);

  void dispose() {
    for (final queue in _queues.values) {
      queue.dispose();
    }
  }

  Future<T> _read<T extends Object>(
    EtfIssuer issuer,
    Uri uri,
    FutureOr<T> Function(Uint8List) parse,
  ) async {
    final data = _sources.putIfAbsent(
      issuer,
      () => PublicDataClient(_client, _clock, issuer.name),
    );
    final queue = _queues.putIfAbsent(
      issuer,
      () => PublicRequestQueue(_clock, () => data.isInCooldown),
    );
    final result = await queue.run(
      uri.toString(),
      () => data.read(uri, timeout: _timeout, parse: parse),
    );
    if (result == null) throw http.ClientException('Issuer cooling down');
    return result;
  }

  Future<List<DividendAnnouncement>> fetch(String symbol, String name) async {
    final issuer = EtfIssuer.identify(name);
    if (issuer == null || !RegExp(r'^[A-Z0-9.-]{1,15}$').hasMatch(symbol)) {
      return [];
    }
    return _incomeCache.get(
      '${issuer.name}/$symbol',
      () => _distributions(issuer, symbol, name),
    );
  }

  Future<List<DividendAnnouncement>> _distributions(
    EtfIssuer issuer,
    String symbol,
    String name,
  ) async {
    final now = _clock();
    switch (issuer) {
      case EtfIssuer.vanguard:
        final url =
            'https://investor.vanguard.com/investment-products/etfs/profile/${symbol.toLowerCase()}';
        return _read(
          issuer,
          Uri.parse(url),
          (bytes) => _parseVanguard(bytes, symbol, url, now),
        );
      case EtfIssuer.invesco:
        final slug = name
            .toLowerCase()
            .replaceAll('&', '')
            .replaceAll(RegExp('[^a-z0-9]+'), '-')
            .replaceFirst(RegExp(r'-$'), '');
        final url =
            'https://www.invesco.com/us/en/financial-products/etfs/$slug.html';
        final cusip = await _products.get(
          '$symbol/$slug',
          () => _read(
            issuer,
            Uri.parse(url),
            (bytes) => _invescoId(bytes, symbol),
          ),
        );
        final uri = Uri.https(
          'dng-api.invesco.com',
          '/cache/v1/accounts/en_US/shareclasses/$cusip/distribution',
          {'idType': 'cusip', 'productType': 'ETF'},
        );
        return _read(issuer, uri, (bytes) {
          final data = jsonDecode(utf8.decode(bytes)) as Map;
          if (data['cusip'] != cusip || data['currencyCode'] != 'USD') {
            throw const FormatException('Invalid Invesco fund');
          }
          return [
            for (final row in (data['distributions'] as List).whereType<Map>())
              ?_income(
                symbol,
                'Invesco',
                url,
                now,
                row['exDate'],
                row['payDate'],
                row['ordinaryIncomeDistribution'],
              ),
          ];
        });
      case EtfIssuer.stateStreet:
        final book = await _book.get(
          _spdrUrl,
          () => _read(issuer, Uri.parse(_spdrUrl), _decodeBook),
        );
        return [
          for (final row in book[symbol] ?? const <SpdrIncome>[])
            ?_income(
              symbol,
              'State Street',
              'https://www.ssga.com/us/en/intermediary/resources/documents/etf-dividend-distributions',
              now,
              row.ex,
              row.pay,
              row.income,
            ),
        ];
    }
  }
}

Future<String> _invescoId(Uint8List bytes, String symbol) => Isolate.run(() {
  final doc = html.parse(utf8.decode(bytes));
  String? meta(String key) =>
      doc.querySelector('meta[name="$key"]')?.attributes['content']?.trim();
  final id = meta('cusip') ?? '';
  if (meta('ticker') != symbol || !validCusip(id)) {
    throw const FormatException('Invalid Invesco identity');
  }
  return id;
});

// 大表和产品页解析不占用 UI 线程。只传输字节和筛选后的字段。
Future<List<DividendAnnouncement>> _parseVanguard(
  Uint8List bytes,
  String symbol,
  String url,
  DateTime now,
) => Isolate.run(() => _vanguardRows(utf8.decode(bytes), symbol, url, now));

Future<Map<String, List<SpdrIncome>>> _decodeBook(Uint8List bytes) =>
    Isolate.run(() => parseSpdrWorkbook(bytes));

List<DividendAnnouncement> _vanguardRows(
  String page,
  String symbol,
  String url,
  DateTime now,
) {
  final profile = html
      .parse(page)
      .querySelector('[data-vgn-funds-profile]')
      ?.attributes['data-vgn-funds-profile'];
  if (profile == null) throw const FormatException('Missing Vanguard profile');
  final data = jsonDecode(profile) as Map;
  if (data['dashboard']?['ticker'] != symbol) {
    throw const FormatException('Invalid Vanguard ticker');
  }
  final rows = data['distributions']?['incomeCapitalGains'] as List;
  return [
    for (final row in rows.whereType<Map>())
      if (row['type'] == 'Dividend' &&
          row['share'] is String &&
          (row['share'] as String).startsWith(r'$'))
        // 记录日、再投资日不等同于除息日。
        ?_income(
          symbol,
          'Vanguard',
          url,
          now,
          row['exDividendDate'],
          row['payableDate'],
          row['share'],
          record: row['recordDate'],
        ),
  ];
}

final _usDate = DateFormat('MM/dd/yyyy', 'en_US'),
    _isoDate = DateFormat('yyyy-MM-dd', 'en_US');
DateTime? _date(Object? raw) {
  if (raw is! String) return null;
  return (raw.contains('/') ? _usDate : _isoDate).tryParseStrict(raw);
}

DividendAnnouncement? _income(
  String symbol,
  String source,
  String url,
  DateTime now,
  Object? ex,
  Object? pay,
  Object? amount, {
  Object? record,
}) {
  final value = double.tryParse(
    amount.toString().replaceFirst(RegExp(r'^\$'), ''),
  );
  final payment = _date(pay), exDate = _date(ex), recordDate = _date(record);
  // 允许来源缺值，但不把明确给出的非法日期解释为缺值。
  bool malformed(Object? raw, DateTime? parsed) =>
      parsed == null && raw != null && raw.toString().trim().isNotEmpty;
  if (value == null ||
      !value.isFinite ||
      value <= 0 ||
      malformed(ex, exDate) ||
      malformed(pay, payment) ||
      (payment == null && exDate == null && recordDate == null) ||
      (payment != null && exDate != null && exDate.isAfter(payment))) {
    return null;
  }
  return DividendAnnouncement(
    symbol: symbol,
    source: source,
    sourceUrl: url,
    fetchedAt: now,
    exDate: exDate,
    paymentDate: payment,
    recordDate: recordDate,
    amount: value,
    currency: 'USD',
  );
}
