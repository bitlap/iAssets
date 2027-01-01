part of 'market_data.dart';

int _month(String text) {
  final m =
      'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec'
          .split(' ')
          .indexOf(text.substring(0, 3)) +
      1;
  if (m == 0) throw const FormatException('Month');
  return m;
}

Iterable<Observation> _tables(String url, String body) sync* {
  final doc = html.parse(body);
  final bea = url.startsWith('https://www.bea.gov/');
  final rows = doc
      .querySelectorAll(bea ? 'tr.item-fact-row' : 'tr')
      .map(
        (r) => r
            .querySelectorAll('th,td')
            .map((c) => c.text.replaceAll(RegExp(r'\s+'), ' ').trim())
            .toList(),
      )
      .where((r) => r.isNotEmpty)
      .toList();
  if (bea) {
    for (final r in rows) {
      if (r.length != 2) continue;
      final period = r.first.split(' ');
      final gdp = url == MarketData.gdp;
      final month = gdp
          ? int.parse(period.first.substring(1)) * 3
          : _month(period.first);
      final label = switch (url) {
        MarketData.gdp => 'US real GDP · QoQ annualized',
        MarketData.trade =>
          'US goods and services trade balance · USD billions',
        MarketData.core => 'US core PCE price index · YoY',
        _ => 'US PCE price index · YoY',
      };
      if (!RegExp(
        url == MarketData.trade ? r'^[+-]?\$[\d,.]+ B$' : r'^[+-]?[\d.]+%$',
      ).hasMatch(r.last)) {
        continue;
      }
      yield _row(
        url,
        DateTime.utc(int.parse(period[1]), month + 1, 0, 12),
        '$label · ${r.first} · ${r.last}',
      );
    }
  } else if (url.startsWith('https://www.eia.gov/')) {
    final label = switch (url) {
      MarketData.crude =>
        'US commercial crude excluding SPR · thousand barrels',
      MarketData.storage => 'Lower 48 working gas · Bcf',
      MarketData.hub => 'Henry Hub · USD/MMBtu',
      _ => 'WTI Cushing · USD/barrel',
    };
    final series = <DateTime, String>{};
    for (final r in rows.reversed) {
      if (!RegExp(r'^\d{4}-[A-Za-z]{3}$').hasMatch(r.first)) continue;
      for (var i = 1; i + 1 < r.length; i += 2) {
        if (!RegExp(r'^\d\d/\d\d$').hasMatch(r[i]) || !_numeric(r[i + 1])) {
          continue;
        }
        series[DateTime.utc(
              int.parse(r.first.substring(0, 4)),
              int.parse(r[i].substring(0, 2)),
              int.parse(r[i].substring(3)),
              12,
            )] =
            r[i + 1];
      }
      if (series.length >= 13) break;
    }
    for (final date in (series.keys.toList()..sort()).reversed.take(12)) {
      final value = series[date]!;
      final prev = series[date.subtract(const Duration(days: 7))];
      final delta = prev == null
          ? null
          : num.parse(value.replaceAll(',', '')) -
                num.parse(prev.replaceAll(',', ''));
      yield _row(
        url,
        date,
        '$label $value${delta == null ? '' : ' · weekly change ${delta.toStringAsFixed(value.contains('.') ? 2 : 0)}'}',
      );
    }
  } else if (url == MarketData.forex) {
    final release = RegExp(r'([A-Za-z]+) \d+, (\d{4})$')
        .firstMatch(doc.querySelector('title')!.text.trim())!;
    final index = rows.firstWhere(
      (r) => r.first.contains('BROAD') && r[1] == 'JAN06=100',
    );
    for (var i = 2; i < index.length; i++) {
      if (!_numeric(index[i])) continue;
      final parts = rows.first[i].split(' ');
      final m = _month(parts.first);
      final year = int.parse(release[2]!) - (m > _month(release[1]!) ? 1 : 0);
      yield _row(
        url,
        DateTime.utc(year, m, int.parse(parts.last), 12),
        'Fed broad US dollar index · ${index[i]} (Jan 2006 = 100)',
      );
    }
  } else if (url == MarketData.fed) {
    final day = RegExp(r'([A-Z][a-z]{2}) (\d+), (\d{4})$')
        .firstMatch(rows[1].last)!;
    final reserves = rows
        .firstWhere(
          (r) =>
              r.first.startsWith('Reserve balances with Federal Reserve Banks'),
        )
        .last;
    final assets = rows.firstWhere(
      (r) => r.first == 'Total assets' && r.length == 5,
    )[2];
    if (_numeric(assets) && _numeric(reserves)) {
      yield _row(
        url,
        DateTime.utc(
          int.parse(day[3]!),
          _month(day[1]!),
          int.parse(day[2]!),
          12,
        ),
        'Fed assets $assets · reserve balances $reserves · USD millions',
      );
    }
  } else if (url == MarketData.ip) {
    final r = rows.firstWhere(
      (r) => r.first == 'Total index' && r.length == 14,
    );
    final date = RegExp(r"([A-Z][a-z]+)\.? '(\d\d)$").firstMatch(rows[1].last)!;
    if ([r[6], r[12], r.last].every(_numeric)) {
      yield _row(
        url,
        DateTime.utc(2000 + int.parse(date[2]!), _month(date[1]!) + 1, 0, 12),
        'US industrial production ${r[6]} · ${r[12]}% MoM · ${r.last}% YoY',
      );
    }
  } else {
    final bank = url == MarketData.banks;
    final year = int.parse(rows.first.last.substring(0, 4));
    final m = _month(bank ? rows.first.last.split(' ').last : rows[1].last);
    final value = rows[2].last;
    if (_numeric(value) &&
        (bank
            ? rows[2][1] == 'Bank credit'
            : rows[2].first.startsWith('Total percent change (annual rate)'))) {
      yield _row(
        url,
        DateTime.utc(year, m + 1, 0, 12),
        'US ${bank ? 'bank' : 'consumer'} credit · annualized change $value%',
      );
    }
  }
}
