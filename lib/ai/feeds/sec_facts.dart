import 'dart:convert';
import 'dart:isolate';

import 'package:intl/intl.dart';

import 'official_data.dart';

/// Company Facts contains comparative periods and year-to-date amounts in
/// the same accession. Only compare like periods within the same filing.
abstract final class SecFacts {
  static const prefix = 'https://data.sec.gov/api/xbrl/companyfacts/CIK';
  static String url(String cik) => '$prefix$cik.json';
  static String? cik(String address) {
    if (!address.startsWith(prefix)) return null;
    return RegExp(r'^(\d{10})\.json$')
        .firstMatch(address.substring(prefix.length))
        ?.group(1);
  }

  static const _metrics = {
    'Revenue': [
      'RevenueFromContractWithCustomerExcludingAssessedTax',
      'Revenues',
      'SalesRevenueNet',
      'Revenue',
    ],
    'Net income': ['NetIncomeLoss', 'ProfitLoss'],
    'Diluted EPS': ['EarningsPerShareDiluted', 'DilutedEarningsLossPerShare'],
    'Assets': ['Assets'],
    'Liabilities': ['Liabilities'],
    'Equity': ['StockholdersEquity', 'Equity'],
    'Cash': ['CashAndCashEquivalentsAtCarryingValue', 'CashAndCashEquivalents'],
    'Operating cash flow': [
      'NetCashProvidedByUsedInOperatingActivities',
      'CashFlowsFromUsedInOperatingActivities',
    ],
    'Capex': [
      'PaymentsToAcquirePropertyPlantAndEquipment',
      'PurchaseOfPropertyPlantAndEquipment',
    ],
  };

  static Future<List<Observation>> parse(String body, String id) =>
      Isolate.run(() => _read(body, id));
  static List<Observation> _read(String body, String id) {
    final root = jsonDecode(body);
    if (root is! Map ||
        root['cik'].toString().padLeft(10, '0') != id ||
        root['facts'] is! Map) {
      throw const FormatException('SEC issuer');
    }
    final format = NumberFormat('#,##0.########', 'en_US');
    final facts = root['facts'] as Map;
    final name = (root['entityName'] as String?)?.trim() ?? 'CIK $id';
    final groups = <String, Map<String, String>>{};
    final info =
        <String, ({DateTime filed, String form, String end, String acc})>{};
    final accession = RegExp(r'^\d{10}-\d\d-\d{6}$');
    for (final metric in _metrics.entries) {
      for (final tag in metric.value) {
        final concept = facts['us-gaap']?[tag] ?? facts['ifrs-full']?[tag];
        final units = concept?['units'];
        if (units is! Map) continue;
        final eps = metric.key == 'Diluted EPS';
        final rows = units[eps ? 'USD/shares' : 'USD'];
        if (rows is! List) continue;
        for (final row in rows.whereType<Map>()) {
          final form = row['form'];
          final annual = const {
            '10-K',
            '10-K/A',
            '20-F',
            '20-F/A',
          }.contains(form);
          if (!annual && form != '10-Q' && form != '10-Q/A') continue;
          final acc = row['accn'];
          final value = row['val'];
          if (acc is! String ||
              !accession.hasMatch(acc) ||
              value is! num ||
              !value.isFinite) {
            continue;
          }
          final filed = DateTime.tryParse('${row['filed']}T12:00:00Z');
          final end = DateTime.tryParse('${row['end']}T12:00:00Z');
          if (filed == null ||
              end == null ||
              filed.isBefore(end) ||
              filed.difference(end).inDays > 270) {
            continue;
          }
          final instant = const {
            'Cash',
            'Assets',
            'Liabilities',
            'Equity',
          }.contains(metric.key);
          if (instant && row['start'] != null) continue;
          if (!instant) {
            final start = DateTime.tryParse('${row['start']}T12:00:00Z');
            if (start == null) continue;
            final days = end.difference(start).inDays + 1;
            if (annual
                ? (days < 350 || days > 380)
                : (days < 80 || days > 100)) {
              continue;
            }
          }
          final key = '$acc/${row['end']}';
          info[key] = (filed: filed, form: form, end: row['end'], acc: acc);
          (groups[key] ??= {}).putIfAbsent(
            metric.key,
            () => eps
                ? '${format.format(value)} USD/share'
                : '${format.format(value)} USD',
          );
        }
      }
    }
    final keys = info.keys.toList()
      ..sort((a, b) {
        final date = info[b]!.filed.compareTo(info[a]!.filed);
        return date != 0 ? date : info[b]!.end.compareTo(info[a]!.end);
      });
    final seen = <String>{};
    final result = <Observation>[];
    for (final key in keys) {
      final r = info[key]!;
      if (!seen.add(r.acc)) continue;
      final bits = [
        name,
        '${r.form} · ${r.form.startsWith('10-Q') ? 'Quarter' : 'Year'} ended ${r.end}',
        for (final m in groups[key]!.entries) '${m.key} ${m.value}',
      ];
      final path =
          '${int.parse(id)}/${r.acc.replaceAll('-', '')}/${r.acc}-index.htm';
      result.add((
        date: r.filed,
        headline: bits.join(' · '),
        link: Uri.parse('https://www.sec.gov/Archives/edgar/data/$path'),
      ));
      if (result.length >= 12) break;
    }
    // A valid issuer can report in a non-USD currency or have no eligible period yet.
    return result;
  }
}
