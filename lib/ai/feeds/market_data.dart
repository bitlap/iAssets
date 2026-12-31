import 'dart:convert';
import 'dart:isolate';

import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

import 'official_data.dart';

part 'market_tables.dart';
part 'ownership.dart';

abstract final class MarketData {
  static const pce =
      'https://www.bea.gov/data/personal-consumption-expenditures-price-index';
  static const core =
      'https://www.bea.gov/data/personal-consumption-expenditures-price-index-excluding-food-and-energy';
  static const gdp = 'https://www.bea.gov/data/gdp/gross-domestic-product';
  static const trade =
      'https://www.bea.gov/data/intl-trade-investment/international-trade-goods-and-services';
  static const ip = 'https://www.federalreserve.gov/releases/g17/current/';
  static const fed = 'https://www.federalreserve.gov/releases/h41/current/';
  static const forex = 'https://www.federalreserve.gov/releases/h10/current/';
  static const credit = 'https://www.federalreserve.gov/releases/g19/current/';
  static const banks = 'https://www.federalreserve.gov/releases/h8/current/';
  static const sofr =
      'https://markets.newyorkfed.org/api/rates/secured/sofr/last/30.json';
  static const effr =
      'https://markets.newyorkfed.org/api/rates/unsecured/effr/last/30.json';
  static const repo =
      'https://markets.newyorkfed.org/api/rp/all/all/results/last/30.json';
  static const rrp =
      'https://markets.newyorkfed.org/api/rp/reverserepo/all/results/last/20.json';
  static const tga =
      'https://api.fiscaldata.treasury.gov/services/api/fiscal_service/v1/accounting/dts/operating_cash_balance?sort=-record_date&page%5Bsize%5D=50';
  static const auctions =
      'https://www.treasurydirect.gov/TA_WS/securities/auctioned?format=json';
  static const crude =
      'https://www.eia.gov/dnav/pet/hist/LeafHandler.ashx?n=PET&s=WCESTUS1&f=W';
  static const storage =
      'https://www.eia.gov/dnav/ng/hist/nw2_epg0_swo_r48_bcfw.htm';
  static const hub = 'https://www.eia.gov/dnav/ng/hist/rngwhhdw.htm';
  static const wti =
      'https://www.eia.gov/dnav/pet/hist/LeafHandler.ashx?n=PET&s=RWTC&f=W';
  static const holdings =
      'https://www.sec.gov/cgi-bin/browse-edgar?action=getcurrent&type=13F-HR&owner=include&count=40&output=atom';
  static const active =
      'https://www.sec.gov/cgi-bin/browse-edgar?action=getcurrent&type=SCHEDULE%2013D&owner=include&count=40&output=atom';
  static const passive =
      'https://www.sec.gov/cgi-bin/browse-edgar?action=getcurrent&type=SCHEDULE%2013G&owner=include&count=40&output=atom';
  static const insider =
      'https://www.sec.gov/cgi-bin/browse-edgar?action=getcurrent&type=4&owner=include&count=40&output=atom';
  static const funds =
      'https://www.sec.gov/cgi-bin/browse-edgar?action=getcurrent&type=NPORT-P&owner=include&count=40&output=atom';
  static const prospectus =
      'https://www.sec.gov/cgi-bin/browse-edgar?action=getcurrent&type=497K&owner=include&count=40&output=atom';

  static const _monthly = {pce, core, gdp, trade, ip, credit};
  static const _weekly = {fed, banks, forex, crude, storage, hub, wti};
  static const _daily = {sofr, effr, repo, rrp, tga, auctions};
  static const _forms = {
    holdings: '13F-HR',
    active: 'SCHEDULE 13D',
    passive: 'SCHEDULE 13G',
    insider: '4',
    funds: 'NPORT-P',
    prospectus: '497K',
  };
  static String company(String cik) =>
      'https://data.sec.gov/submissions/CIK$cik.json';
  static final _issuer = RegExp(
    r'^https://data\.sec\.gov/submissions/CIK(\d{10})\.json$',
  );
  static bool ownership(String url) => _issuer.hasMatch(url);
  static int cacheHours(String url) => _monthly.contains(url)
      ? 24
      : _weekly.contains(url) || _daily.contains(url)
      ? 6
      : ownership(url) || _forms.containsKey(url)
      ? 1
      : 0;
  static bool matches(String url) => cacheHours(url) > 0;
  static bool observation(Uri uri) =>
      cacheHours(uri.removeFragment().toString()) >= 6;
  static Future<List<Observation>> read(String url, String body) =>
      Isolate.run(() => parse(url, body));
  static List<Observation> parse(String url, String body) {
    if (!matches(url)) throw const FormatException('Unknown market series');
    try {
      return _decode(url, body);
    } on StateError {
      throw const FormatException('Market table layout');
    } on RangeError {
      throw const FormatException('Market table columns');
    } on TypeError {
      throw const FormatException('Market data schema');
    }
  }

  static List<Observation> _decode(String url, String body) {
    if (_forms[url] case final form?) return _filings(body, form);
    if (_issuer.firstMatch(url)?[1] case final cik?) {
      return _ownership(body, cik);
    }
    final rows =
        (_daily.contains(url)
                ? _money(url, jsonDecode(body))
                : _tables(url, body))
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    if (rows.isEmpty) {
      throw const FormatException('Missing market observations');
    }
    return rows.take(30).toList();
  }

  static const census =
      'https://www.census.gov/economic-indicators/indicator.xml';
  static ({String period, String title})? retail(String description) {
    final text = html.parseFragment(description).text ?? '';
    final match = RegExp(
      r'retail and food services sales for ([A-Za-z]+ \d{4}) were \$([\d,.]+) billion',
      caseSensitive: false,
    ).firstMatch(text);
    if (match == null) return null;
    final period = match[1]!;
    final rate = RegExp(
      '$period: '
      r'([+-]?\d+(?:\.\d+)?)(\*?)\s*% Change',
    ).firstMatch(text);
    return (
      period: period,
      title:
          'US retail and food services sales · $period · USD ${match[2]} billion${rate == null ? '' : ' · ${rate[1]}%${rate[2]} MoM'}',
    );
  }
}

String _day(DateTime date) => date.toIso8601String().substring(0, 10);
Observation _row(String url, DateTime date, String value, [String id = '']) => (
  date: date,
  headline: '$value · ${_day(date)}',
  link: Uri.parse(url).replace(fragment: '${_day(date)}$id'),
);
bool _numeric(Object? value) =>
    num.tryParse('$value'.replaceAll(',', ''))?.isFinite == true;

Iterable<Observation> _money(String url, dynamic json) sync* {
  final rows = switch (url) {
    MarketData.auctions => json,
    MarketData.tga => json['data'],
    MarketData.sofr || MarketData.effr => json['refRates'],
    _ => json['repo']['operations'],
  } as List;
  for (final r in rows) {
    final day =
        '${r['effectiveDate'] ?? r['record_date'] ?? r['operationDate'] ?? r['competitiveAuctionCloseDate']}'
            .split('T')
            .first;
    final date = DateTime.tryParse('${day}T12:00:00Z');
    if (date == null) continue;
    if (url == MarketData.auctions) {
      final bill = r['securityType'] == 'Bill';
      final rate = bill ? r['highRate'] : r['highYield'];
      if (!_numeric(rate) ||
          !_numeric(r['bidToCoverRatio']) ||
          r['cusip'] == null) {
        continue;
      }
      yield _row(
        url,
        date,
        'US Treasury ${r['securityTerm']} ${r['securityType']} ${r['cusip']} · high ${bill ? 'discount rate' : 'yield'} $rate% · bid/cover ${r['bidToCoverRatio']}',
        '-${r['cusip']}',
      );
    } else if (url == MarketData.tga) {
      // DTS publishes each line in open_today_bal, including the closing balance line.
      if (r['account_type'] ==
              'Treasury General Account (TGA) Closing Balance' &&
          _numeric(r['open_today_bal'])) {
        yield _row(
          url,
          date,
          'TGA closing balance · USD ${r['open_today_bal']} million',
        );
      }
    } else if (url == MarketData.sofr || url == MarketData.effr) {
      final type = url == MarketData.sofr ? 'SOFR' : 'EFFR';
      if (r['type'] == type && _numeric(r['percentRate'])) {
        yield _row(url, date, 'NY Fed · $type ${r['percentRate']}%');
      }
    } else {
      final type = url == MarketData.repo ? 'Repo' : 'Reverse Repo';
      if (r['operationType'] == type &&
          r['term'] == 'Overnight' &&
          r['auctionStatus'] == 'Results' &&
          _numeric(r['totalAmtAccepted']) &&
          r['operationId'] != null) {
        yield _row(
          url,
          date,
          'NY Fed · Overnight $type ${r['closeTime']} ET · accepted USD ${r['totalAmtAccepted']}',
          '-${r['operationId']}',
        );
      }
    }
  }
}
