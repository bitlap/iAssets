import 'dart:convert';
import 'dart:isolate';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import '../core/research_failure.dart';
import '../storage/research_database.dart';

typedef Observation = ({DateTime date, String headline, Uri link});

/// Fixed public series only. Neither user input nor agent settings enter the request.
abstract final class OfficialData {
  static const _api = 'https://api.bls.gov/publicAPI/v1/timeseries/data/';
  static const cpi = '${_api}CUUR0000SA0';
  static const payroll = '${_api}CES0000000001';
  static const yields =
      'https://home.treasury.gov/resource-center/data-chart-center/interest-rates/pages/xml?data=daily_treasury_yield_curve';
  static const jobless = '${_api}LNS14000000';
  static const participation = '${_api}LNS11300000';
  static const wages = '${_api}CES0500000003';
  static const openings = '${_api}JTS000000000000000JOL';
  static const ppi = '${_api}WPUFD4';
  static const realYields =
      'https://home.treasury.gov/resource-center/data-chart-center/interest-rates/pages/xml?data=daily_treasury_real_yield_curve';
  static const _price = ['WPUFD4', 'WPSFD4', 'WPUFD49104', 'WPSFD49104'];
  static const _labor = {
    jobless: 'US unemployment rate',
    participation: 'US labor force participation rate',
    wages: 'US private hourly earnings',
    openings: 'US JOLTS job openings',
  };
  static const _series = [
    'CUUR0000SA0',
    'CUSR0000SA0',
    'CUUR0000SA0L1E',
    'CUSR0000SA0L1E',
    'CES0000000001',
    ..._price,
    'LNS14000000',
    'LNS11300000',
    'CES0500000003',
    'JTS000000000000000JOL',
  ];
  static bool matches(String url) =>
      url == cpi ||
      url == payroll ||
      url == ppi ||
      _labor.containsKey(url) ||
      treasury(url);
  static bool treasury(String url) => url == yields || url == realYields;
  static bool observation(Uri link) =>
      matches(link.toString().split('?').first) ||
      link.toString().startsWith('$yields&field_tdr_date_value=') ||
      link.toString().startsWith('$realYields&field_tdr_date_value=');

  // January 1 is always on EST.
  static int year(DateTime now) =>
      now.toUtc().subtract(const Duration(hours: 5)).year;
  static String annual(int year, {bool real = false}) =>
      '${real ? realYields : yields}&field_tdr_date_value=$year';

  // Keep network callbacks and the live research desk out of the DB isolate.
  static Future<String?> cachedBatch(ResearchDatabase db, int timestamp) =>
      db.run(
        (d) =>
            d.select(
                  'SELECT payload FROM bls_batch WHERE id=1 AND expires>? AND expires<=?',
                  [
                    timestamp,
                    timestamp + const Duration(hours: 1).inMilliseconds,
                  ],
                ).firstOrNull?['payload']
                as String?,
      );

  // Serialize reservations across Flutter engines without holding a DB lock
  // during HTTP. Count failed requests too (v1 permits 25 requests/day).
  static Future<String> batch(
    ResearchDatabase? db,
    Future<String> Function(http.Request) send, {
    DateTime Function() clock = DateTime.now,
  }) async {
    final now = clock().millisecondsSinceEpoch;
    final until = now + const Duration(hours: 1).inMilliseconds;
    if (db != null) {
      final cached = await db.run((d) {
        final row = d
            .select('SELECT expires,payload FROM bls_batch WHERE id=1')
            .firstOrNull;
        if (row != null && row['expires'] > now && row['expires'] <= until) {
          return (
            expires: row['expires'] as int,
            payload: row['payload'] as String?,
          );
        }
        d.execute('INSERT OR REPLACE INTO bls_batch(id,expires) VALUES(1,?)', [
          until,
        ]);
        return null;
      });
      if (cached != null) {
        if (cached.payload != null) return cached.payload!;
        throw ResearchFailure(
          'searchRateLimitShort',
          retryAt: DateTime.fromMillisecondsSinceEpoch(cached.expires),
        );
      }
    }
    final body = await send(
      http.Request('POST', Uri.parse(_api))
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode({'seriesid': _series}),
    );
    final series = _decode(body);
    if (!series.values.any((s) => s.isNotEmpty)) {
      throw const FormatException('Empty BLS series');
    }
    if (db != null) {
      await db.run(
        (d) => d.execute(
          'UPDATE bls_batch SET payload=? WHERE id=1 AND expires=?',
          [body, until],
        ),
      );
    }
    return body;
  }

  static Map<String, Map<int, ({double value, bool preliminary})>> _decode(
    String body,
  ) {
    final json = jsonDecode(body);
    if (json is! Map || json['status'] != 'REQUEST_SUCCEEDED') {
      if (json is Map &&
          RegExp(
            'threshold|quota|limit',
            caseSensitive: false,
          ).hasMatch('${json['message']}')) {
        throw ResearchFailure.httpStatus(429, retryAfter: '3660');
      }
      throw const FormatException('BLS status');
    }
    final results = json['Results'];
    if (results is! Map || results['series'] is! List) {
      throw const FormatException('BLS results');
    }
    final output = <String, Map<int, ({double value, bool preliminary})>>{};
    for (final series in results['series'] as List) {
      if (series is! Map ||
          !_series.contains(series['seriesID']) ||
          series['data'] is! List) {
        continue;
      }
      final id = series['seriesID'] as String;
      final months = output[id] = {};
      for (final row in series['data'] as List) {
        if (row is! Map) continue;
        final y = int.tryParse('${row['year']}');
        final p = '${row['period']}';
        if (y == null ||
            y < 1900 ||
            y > 9999 ||
            !RegExp(r'^M(0[1-9]|1[0-2])$').hasMatch(p)) {
          continue;
        }
        final n = double.tryParse('${row['value']}');
        if (n == null ||
            !n.isFinite ||
            n <= 0 ||
            ((id == "CES0000000001" || id == "JTS000000000000000JOL") &&
                n != n.roundToDouble())) {
          continue;
        }
        final notes = row['footnotes'];
        months[y * 12 + int.parse(p.substring(1)) - 1] = (
          value: n,
          preliminary:
              notes is List &&
              notes.whereType<Map>().any((note) => note['code'] == 'P'),
        );
      }
    }
    return output;
  }

  static String _signed(num value, int digits) {
    final rounded = value.toStringAsFixed(digits);
    if (double.parse(rounded) == 0) return 0.toStringAsFixed(digits);
    return value > 0 ? '+$rounded' : rounded;
  }

  static List<Observation> monthly(String address, String body) {
    final series = _decode(body);
    final payrolls = address == payroll;
    final base = series[address.substring(_api.length)];
    if (base == null || base.isEmpty) {
      throw const FormatException('Missing BLS series');
    }
    final items = <Observation>[];
    // The rolling API window loses its oldest year every January. Keep
    // comparison months as inputs only, avoiding spurious historical revisions.
    final months = base.keys.toList()..sort((a, b) => b.compareTo(a));
    for (final k in months) {
      if (months.first - k >= 12) break;
      final date = DateTime.utc(k ~/ 12, k % 12 + 2, 0, 12);
      final period = date.toIso8601String().substring(0, 7);
      final row = base[k]!;
      final fields = <String>[];
      if (_labor.containsKey(address)) {
        fields.add('${_labor[address]} (SA) · $period');
        final previous = base[k - 1]?.value;
        if (address == wages) {
          fields.add('USD ${row.value.toStringAsFixed(2)}');
          if (previous != null) {
            fields.add('MoM ${_signed((row.value / previous - 1) * 100, 1)}%');
          }
          final prior = base[k - 12]?.value;
          if (prior != null) {
            fields.add('YoY ${_signed((row.value / prior - 1) * 100, 1)}%');
          }
        } else if (address == openings) {
          fields.add('${(row.value * 1000).round()} openings');
          if (previous != null) {
            fields.add(
              'MoM ${_signed((row.value - previous) * 1000, 0)} openings',
            );
          }
        } else {
          fields.add('${row.value.toStringAsFixed(1)}%');
          if (previous != null) {
            fields.add('MoM ${_signed(row.value - previous, 1)} pp');
          }
        }
      } else if (payrolls) {
        fields.add('US nonfarm payrolls (SA) · $period');
        fields.add('${(row.value * 1000).round()} jobs');
        final previous = base[k - 1];
        if (previous != null) {
          fields.add(
            'MoM ${_signed((row.value - previous.value) * 1000, 0)} jobs',
          );
        }
      } else {
        fields.add(
          '${address == ppi ? 'US PPI final demand' : 'US CPI-U'} · $period · Index (NSA) ${row.value.toStringAsFixed(3)}',
        );
        for (final id in address == ppi ? _price : _series.take(4)) {
          final adjusted = id.startsWith('CUSR') || id.startsWith('WPS');
          final n = series[id]?[k]?.value;
          final prev = series[id]?[k - (adjusted ? 1 : 12)]?.value;
          if (n == null || prev == null) continue;
          final label = adjusted ? 'MoM (SA)' : 'YoY (NSA)';
          fields.add(
            '${id.endsWith('L1E') || id.endsWith('49104') ? 'Core ' : ''}$label ${_signed((n / prev - 1) * 100, 1)}%',
          );
        }
      }
      if (row.preliminary) fields.add('preliminary');
      items.add((
        date: date,
        headline: fields.join(' · '),
        link: Uri.parse(
          '$address?startyear=${date.year - 1}&endyear=${date.year}#$period',
        ),
      ));
    }
    return items;
  }

  static Future<List<Observation>> curve(
    String body,
    int year, {
    bool real = false,
  }) => Isolate.run(() => daily(body, year: year, real: real));

  static List<Observation> daily(String body, {int? year, bool real = false}) {
    if (RegExp('<!(DOCTYPE|ENTITY)', caseSensitive: false).hasMatch(body)) {
      throw const FormatException('XML declaration');
    }
    final root = XmlDocument.parse(body).rootElement;
    if (root.localName != 'feed' ||
        root.getElement('title')?.innerText.trim() !=
            (real
                ? 'DailyTreasuryRealYieldCurveRateData'
                : 'DailyTreasuryYieldCurveRateData')) {
      throw const FormatException('Treasury feed');
    }
    final entries = root.findElements('entry');
    final items = <String, Observation>{};
    for (final entry in entries) {
      final fields = {
        for (final e in entry.descendantElements)
          e.localName: e.innerText.trim(),
      };
      final day = (fields['NEW_DATE'] ?? '').split('T').first;
      final date = DateTime.tryParse('${day}T12:00:00Z');
      if (date == null ||
          date.toIso8601String().substring(0, 10) != day ||
          year != null && date.year != year) {
        continue;
      }
      final rates = <String, double>{};
      for (final term
          in real
              ? const ['5YEAR', '7YEAR', '10YEAR', '20YEAR', '30YEAR']
              : const [
                  '3MONTH',
                  '1YEAR',
                  '2YEAR',
                  '5YEAR',
                  '10YEAR',
                  '30YEAR',
                ]) {
        final value = double.tryParse(
          fields['${real ? 'TC' : 'BC'}_$term'] ?? '',
        );
        if (value != null && value.isFinite) {
          rates[term.replaceAll('MONTH', 'M').replaceAll('YEAR', 'Y')] = value;
        }
      }
      if (rates.isEmpty) continue;
      final headline = [
        'US Treasury ${real ? 'real' : 'par'} yields · $day',
        for (final r in rates.entries)
          '${r.key} ${r.value.toStringAsFixed(2)}%',
        if (rates.containsKey('10Y') && rates.containsKey('2Y'))
          '10Y−2Y ${_signed((rates['10Y']! - rates['2Y']!) * 100, 0)} bp',
      ].join(' · ');
      items[day] = (
        date: date,
        headline: headline,
        link: Uri.parse('${annual(date.year, real: real)}#$day'),
      );
    }
    if (items.isEmpty && entries.isNotEmpty) {
      throw const FormatException('Missing Treasury observations');
    }
    return (items.values.toList()..sort((a, b) => b.date.compareTo(a.date)))
        .take(60)
        .toList();
  }
}
