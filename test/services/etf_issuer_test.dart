import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:assets/services/dividend_announcement_service.dart';
import 'package:assets/services/etf_issuer_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../support/core_fixtures.dart';

void main() {
  late DateTime now;
  setUp(() => now = DateTime(2026, 12, 18, 12));
  DividendAnnouncementService service(MockClient client) {
    final result = DividendAnnouncementService(
      client: client,
      clock: () => now,
    );
    addTearDown(result.dispose);
    return result;
  }

  final empty = http.Response('{"data":{"dividends":{"rows":[]}}}', 200);

  test('发行人缺派息日时保留可用日期，单独的登记日不触发补查', () async {
    for (final hasEx in [false, true]) {
      final calls = <Uri>[];
      final sut = service(
        MockClient((req) async {
          calls.add(req.url);
          if (req.url.host == 'api.nasdaq.com') return empty;
          if (req.url.host != 'investor.vanguard.com') {
            return http.Response('', 404);
          }
          final data = jsonEncode({
            'dashboard': {'ticker': 'VUG'},
            'distributions': {
              'incomeCapitalGains': [
                {
                  'type': 'Dividend',
                  'share': r'$0.01234567',
                  'recordDate': '12/21/2026',
                  if (hasEx) 'exDividendDate': '12/20/2026',
                },
                {
                  'type': 'Dividend',
                  'share': r'$0.12345',
                  'exDividendDate': '02/30/2026',
                  'payableDate': '12/22/2026',
                },
                {'type': 'Dividend', 'share': r'$0.1'},
              ],
            },
          });
          return http.Response(
            '<div data-vgn-funds-profile="${const HtmlEscape().convert(data)}"></div>',
            200,
          );
        }),
      );
      final fund = stock(
        symbol: 'VUG',
      ).copyWith(englishName: 'Vanguard Example ETF');
      final event = (await sut.fetch(fund)).announcements.single;
      expect(event.paymentDate, isNull);
      expect(event.noticeDate, DateTime(2026, 12, hasEx ? 20 : 21));
      expect(event.calendarDate, hasEx ? DateTime(2026, 12, 20) : null);
      expect(event.amount, 0.01234567);
      if (!hasEx) expect(calls, hasLength(2));
    }
  });

  test('根据名称优先查询 ETF，不根据记录日推算除息日，强刷不重复访问发行人', () async {
    final calls = <Uri>[];
    var paid = false;
    final sut = service(
      MockClient((req) async {
        calls.add(req.url);
        if (req.url.host == 'api.nasdaq.com') return empty;
        if (req.url.host.endsWith('finance.yahoo.com')) {
          return http.Response('', 404);
        }
        final data = jsonEncode({
          'dashboard': {'ticker': 'VUG'},
          'distributions': {
            'incomeCapitalGains': [
              {
                'type': 'Capital Gain',
                'share': r'$2',
                'payableDate': '09/30/2026',
              },
              {
                'type': 'Dividend',
                'recordDate': '09/28/2026',
                'share': r'$0.091000',
                'payableDate': '09/30/2026',
              },
              if (paid)
                {
                  'type': 'Dividend',
                  'share': r'$0.12456',
                  'payableDate': '12/24/2026',
                },
            ],
          },
        });
        return http.Response(
          '<div data-vgn-funds-profile="${const HtmlEscape().convert(data)}"></div>',
          200,
        );
      }),
    );
    final vug = stock(
      symbol: 'VUG',
    ).copyWith(englishName: 'Vanguard Example ETF');
    final events = (await sut.fetch(vug)).announcements;
    expect(calls.map((q) => q.host), [
      'api.nasdaq.com',
      'investor.vanguard.com',
      'query1.finance.yahoo.com',
      'finance.yahoo.com',
    ]);
    expect(calls.first.queryParameters['assetclass'], 'etf');
    expect(events, hasLength(1));
    expect(events.last.amount, 0.091);
    expect(events.last.exDate, isNull);
    paid = true;
    expect(
      (await sut.fetch(vug, force: true)).announcements.single.amount,
      0.091,
    );
    expect(
      calls.where((uri) => uri.host == 'investor.vanguard.com'),
      hasLength(1),
    );
    now = now.add(const Duration(minutes: 5));
    final refreshed = (await sut.fetch(vug, force: true)).announcements;
    expect(refreshed, hasLength(2));
    expect(refreshed.first.amount, 0.12456);
    expect(refreshed.first.estimatedAmount, isNull);
  });

  test('离线且没有公告时不内置派息金额、除息日或未来日程', () async {
    final sut = service(MockClient((req) async => http.Response('', 503)));
    expect((await sut.fetch(stock(symbol: 'VUG'))).announcements, isEmpty);
  });

  test('按动态名称与产品页解析标识，补充 Nasdaq 未覆盖的普通收入', () async {
    final calls = <Uri>[];
    final sut = service(
      MockClient((req) async {
        calls.add(req.url);
        if (req.url.path.endsWith('/info')) {
          return http.Response(
            '{"data":{"symbol":"NEWX","companyName":"Invesco S&P Example ETF","assetClass":"ETF"}}',
            200,
          );
        }
        if (req.url.host == 'api.nasdaq.com') {
          if (req.url.queryParameters['assetclass'] == 'stocks') {
            return http.Response('{"data":null}', 200);
          }
          return http.Response(
            r'{"data":{"dividends":{"rows":[{"type":"Cash","exOrEffDate":"09/21/2026","paymentDate":"10/08/2026","amount":"$0.75143"}]}}}',
            200,
          );
        }
        if (req.url.host == 'www.invesco.com') {
          return http.Response(
            '<meta name="ticker" content="NEWX"><meta name="cusip" content="46090E103">',
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'cusip': '46090E103',
            'currencyCode': 'USD',
            'distributions': [
              {
                'exDate': '2026-09-21',
                'payDate': '2026-10-08',
                'ordinaryIncomeDistribution': 1.0,
              },
              {
                'exDate': '2026-12-21',
                'payDate': '2027-01-05',
                'distributionAmountPerUnit': 3.4,
                'ordinaryIncomeDistribution': 0.2312345678,
              },
              {
                'exDate': '2026-12-31',
                'payDate': '2027-01-15',
                'distributionAmountPerUnit': 5,
              },
              {
                'exDate': '2026-02-30',
                'payDate': '2026-03-01',
                'ordinaryIncomeDistribution': 1,
              },
            ],
          }),
          200,
        );
      }),
    );
    final fund = stock(symbol: 'NEWX');
    final rows = (await sut.fetch(fund)).announcements;
    expect(rows.map((r) => r.source), ['Invesco', 'Nasdaq']);
    expect(rows.map((r) => r.amount), [0.2312345678, 0.75143]);
    expect(calls[3].path, endsWith('/invesco-sp-example-etf.html'));
    expect(calls[calls.length - 2].path, endsWith('/46090E103/distribution'));
    expect(calls.last.path, '/api/calendar/dividends');
    expect(rows.first.announcementConfirmed, isFalse);
    now = now.add(const Duration(minutes: 6));
    await sut.fetch(fund, force: true);
    expect(calls.where((u) => u.path.endsWith('/info')), hasLength(1));
    expect(calls.where((u) => u.host == 'www.invesco.com'), hasLength(1));
    expect(calls.where((u) => u.host == 'dng-api.invesco.com'), hasLength(2));
  });

  test('代码、证券标识、币种任一不匹配均不接受', () async {
    for (final item in [
      ('OTHER', '46090E103', 'USD'),
      ('NEWX', '46090E104', 'USD'),
      ('NEWX', '46090E103', 'EUR'),
      ('NEWX', '46137V357', 'USD'),
    ]) {
      final client = MockClient((req) async {
        if (req.url.host == 'www.invesco.com') {
          return http.Response(
            '<meta name="ticker" content="${item.$1}"><meta name="cusip" content="${item.$2}">',
            200,
          );
        }
        return http.Response(
          '{"cusip":"46090E103","currencyCode":"${item.$3}","distributions":[]}',
          200,
        );
      });
      addTearDown(client.close);
      await expectLater(
        EtfIssuerService(
          client,
          () => now,
        ).fetch('NEWX', 'Invesco Example ETF'),
        throwsFormatException,
      );
    }
  });

  test('错误的 Nasdaq 产品资料不触发跨基金查询', () async {
    for (final data in [
      '{"symbol":"OTHER","assetClass":"ETF"}',
      '{"symbol":"FUND","assetClass":"STOCKS"}',
    ]) {
      final calls = <String>[];
      final sut = service(
        MockClient((r) async {
          calls.add(r.url.host);
          if (r.url.path.endsWith('/info')) {
            return http.Response(
              jsonEncode({
                'data': {
                  ...jsonDecode(data) as Map,
                  'companyName': 'Vanguard Example ETF',
                },
              }),
              200,
            );
          }
          if (r.url.host == 'api.nasdaq.com') return empty;
          return http.Response('', 404);
        }),
      );
      expect((await sut.fetch(stock(symbol: 'FUND'))).announcements, isEmpty);
      expect(calls, isNot(contains('investor.vanguard.com')));
    }
  });

  for (final known in [true, false]) {
    test('iShares 只查询通用来源，已有基金名时跳过资料请求（已知名称 $known）', () async {
      final calls = <Uri>[];
      final sut = service(
        MockClient((req) async {
          calls.add(req.url);
          if (req.url.path.endsWith('/info')) {
            return http.Response(
              '{"data":{"symbol":"FUND","assetClass":"ETF","companyName":"iShares Example ETF"}}',
              200,
            );
          }
          if (req.url.host == 'api.nasdaq.com') return empty;
          return http.Response('', 404);
        }),
      );
      final fund = stock(
        symbol: 'FUND',
      ).copyWith(englishName: known ? 'iShares Example ETF' : null);
      await sut.fetch(fund);
      expect(calls.map((uri) => uri.host), [
        if (!known) 'api.nasdaq.com',
        'api.nasdaq.com',
        if (!known) 'api.nasdaq.com',
        'finance.yahoo.com',
        'query1.finance.yahoo.com',
      ]);
      expect(
        calls.where((uri) => uri.path.endsWith('/info')),
        hasLength(known ? 0 : 1),
      );
      expect(
        calls.first.queryParameters['assetclass'],
        known ? 'etf' : 'stocks',
      );
    });
  }

  test('发行人返回 403 时暂停同站其他产品的查询', () async {
    final calls = <Uri>[];
    final client = MockClient((req) async {
      calls.add(req.url);
      return http.Response('', 403);
    });
    addTearDown(client.close);
    final issuer = EtfIssuerService(client, () => now);
    addTearDown(issuer.dispose);
    for (final symbol in ['ABC', 'DEF']) {
      await expectLater(
        issuer.fetch(symbol, 'Vanguard Example ETF'),
        throwsA(isA<http.ClientException>()),
      );
    }
    expect(calls.single.host, 'investor.vanguard.com');
  });

  test('State Street 多只 ETF 共享工作簿，核对 CUSIP 和现金股息列', () async {
    var calls = 0;
    final client = MockClient((req) async {
      calls++;
      return http.Response.bytes(_book(), 200);
    });
    addTearDown(client.close);
    final issuer = EtfIssuerService(client, () => now);
    final results = await Future.wait([
      issuer.fetch('SPY', 'State Street SPDR Fund'),
      issuer.fetch('DIA', 'SPDR Fund'),
    ]);
    expect(results.first.single.amount, 1.888834);
    expect(results.last.single.amount, 0.54628);
    expect(calls, 1);
  });
}

List<int> _book() {
  final entries = [
    ['TICKER', 'CUSIP', 'EX-DATE', 'PAYABLE DATE', r'DIVIDEND ($)'],
    ['SPY', '78462F103', '09/18/2026', '10/30/2026', '1.888834'],
    ['DIA', '78467X109', '11/20/2026', '12/14/2026', '0.546280'],
    ['SPY', '000000000', '09/18/2026', '10/30/2026', '12'],
  ];
  final strings = entries
      .expand((e) => e)
      .map((s) => '<si><t>$s</t></si>')
      .join();
  var index = 0;
  final rows = StringBuffer();
  for (var r = 1; r <= entries.length; r++) {
    rows.write('<row>');
    for (final col in 'BCDFG'.split('')) {
      rows.write('<c r="$col$r" t="s"><v>${index++}</v></c>');
    }
    rows.write('</row>');
  }
  final book = Archive()
    ..addFile(ArchiveFile.string('xl/sharedStrings.xml', '<sst>$strings</sst>'))
    ..addFile(
      ArchiveFile.string(
        'xl/worksheets/sheet1.xml',
        '<worksheet>$rows</worksheet>',
      ),
    );
  return ZipEncoder().encode(book);
}
