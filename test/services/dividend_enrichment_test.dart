import 'dart:convert';
import 'dart:io';
import 'package:assets/models/dividend_announcement.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/dividend_announcement_service.dart';
import 'package:assets/services/dividend_enrichment.dart';
import 'package:assets/utils/dividend_analysis.dart';
import 'package:assets/utils/market_util.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../support/core_fixtures.dart';

void main() {
  final now = DateTime(2026, 12, 18);
  DateTime day(int d) => DateTime(2026, 12, d);
  DividendAnnouncement event({
    String symbol = 'ETF',
    String source = 'A',
    String currency = 'USD',
    int? ex,
    int? paid,
    int? record,
    int? declared,
    double? amount,
    double? approx,
    String? description,
  }) => DividendAnnouncement(
    symbol: symbol,
    source: source,
    sourceUrl: 'https://example.org/$source',
    currency: currency,
    fetchedAt: now,
    exDate: ex == null ? null : day(ex),
    paymentDate: paid == null ? null : day(paid),
    recordDate: record == null ? null : day(record),
    declaredDate: declared == null ? null : day(declared),
    amount: amount,
    estimatedAmount: approx,
    description: description,
  );

  test('补充来源只有登记日不同于空值时保留日期、来源和精确单价', () {
    final original = event(ex: 15, paid: 17, amount: .123456789123);
    final rows = [original];
    final extra = event(ex: 15, record: 16, source: 'B');
    expect(DividendEnrichment.merge(rows, [extra], datesOnly: true), isTrue);
    expect(rows.single.recordDate, day(16));
    expect(rows.single.amount, original.amount);
    expect(rows.single.id, original.id);
    expect(rows.single.sources.keys, ['A', 'B']);
    expect(DividendEnrichment.merge(rows, [extra], datesOnly: true), isFalse);
  });

  test('登记日和近似金额交叉核对除息日，保留原精度、登记标识、手工估算和来源', () {
    final original = event(paid: 17, record: 15, amount: 0.9295);
    final rows = [original];
    expect(
      DividendEnrichment.merge(rows, [
        event(ex: 15, approx: 0.930, source: 'B'),
      ]),
      isTrue,
    );
    final row = DividendAnnouncement.fromJson(
      jsonDecode(jsonEncode(rows.single)),
    );
    expect(row.amount, 0.9295);
    expect(row.estimatedAmount, isNull);
    expect(row.exDate, day(15));
    expect(row.recordDate, day(15));
    expect(row.paymentDate, day(17));
    expect(row.declaredDate, isNull);
    expect(row.sources, {
      'A': 'https://example.org/A',
      'B': 'https://example.org/B',
    });
    const saved = DividendEstimateOverride(shares: 5, taxRate: .1);
    expect(row.estimateIn({original.id: saved}), same(saved));
    final registered = DividendRecord(
      announcementId: original.id,
      date: day(18),
      amount: .92,
      shares: 5,
      currency: 'USD',
    );
    expect(dividendAlreadyRecorded(row, [registered]), isTrue);
  });

  test('只有除息日的主源也可由同额的发行人记录补齐派息日', () {
    final rows = [event(ex: 15, amount: .123456)];
    final issuer = event(
      source: 'Issuer',
      paid: 17,
      record: 15,
      amount: .123456,
    );
    expect(DividendEnrichment.merge(rows, [issuer]), isTrue);
    expect(rows.single.paymentDate, day(17));
    expect(rows.single.amount, .123456);
  });

  test('日期接近、币种或金额冲突、同日多笔、复杂方案都不误配', () {
    final original = event(
      source: 'Issuer',
      paid: 17,
      record: 15,
      amount: .9295,
    );
    final matching = event(ex: 15, approx: .93);
    for (final candidate in [
      event(ex: 14, approx: .93),
      event(ex: 15, approx: .931),
      event(ex: 15, approx: .9296),
      event(ex: 15, approx: .93, currency: 'HKD'),
      event(ex: 15, approx: .93, symbol: 'ABC'),
      event(ex: 15, paid: 18, approx: .93),
      event(ex: 15, paid: 17, declared: 16, amount: .9295),
    ]) {
      expect(DividendEnrichment.merge([original], [candidate]), isFalse);
    }
    expect(DividendEnrichment.merge([original], [matching, matching]), isFalse);
    expect(DividendEnrichment.merge([original, original], [matching]), isFalse);
    expect(
      DividendEnrichment.merge(
        [event(source: 'Issuer', ex: 15, description: 'A / B')],
        [event(ex: 15, paid: 17, amount: .934)],
      ),
      isFalse,
    );
    expect(
      DividendEnrichment.merge([event(paid: 17, amount: .9295)], [matching]),
      isFalse,
    );
  });

  test('日历只补日期；仅普通现金明细可补足金额，参考值不进入登记', () {
    final rows = [event(ex: 15, approx: .93)];
    final exact = event(
      source: 'B',
      ex: 15,
      paid: 17,
      declared: 12,
      amount: .92954321,
    );
    DividendEnrichment.merge(rows, [exact], datesOnly: true);
    expect(rows.single.paymentDate, day(17));
    expect(rows.single.amount, isNull);
    expect(rows.single.announcementConfirmed, isFalse);
    DividendEnrichment.merge(rows, [exact]);
    expect(rows.single.amount, .92954321);
    expect(rows.single.estimatedAmount, isNull);
    expect(rows.single.announcementConfirmed, isTrue);
    expect(dividendPerShareText(rows.single, exact: true), r'$0.92954321');
  });

  http.Response primary({String? amount, String? pay, String? declared}) =>
      http.Response(
        jsonEncode({
          'data': {
            'dividends': {
              'rows': [
                {
                  'type': 'Cash',
                  'currency': 'USD',
                  'exOrEffDate': '12/01/2026',
                  'amount': amount,
                  'paymentDate': pay,
                  'declarationDate': declared,
                },
              ],
            },
          },
        }),
        200,
      );
  DividendAnnouncementService service(MockClient client) {
    final s = DividendAnnouncementService(client: client, clock: () => now);
    addTearDown(s.dispose);
    return s;
  }

  test('Nasdaq 主表中晚于除息日的公告日不可作为已确认公告', () {
    final data = jsonDecode(
      primary(amount: '0.53', pay: '12/15/2026', declared: '12/17/2026').body,
    );
    final row = DividendAnnouncementService.parseNasdaq(
      data,
      symbol: 'KO',
      fetchedAt: now,
    ).single;
    expect(row.declaredDate, isNull);
    expect(row.announcementConfirmed, isFalse);
    expect(row.paymentDate, day(15));
    expect(row.amount, .53);
  });

  test('发行人只有登记日和派息日，Chart 为空时继续核对 Yahoo 首页', () async {
    final hosts = <String>[];
    final sut = service(
      MockClient((request) async {
        final host = request.url.host;
        hosts.add(host);
        if (host == 'investor.vanguard.com') {
          final data = jsonEncode({
            'dashboard': {'ticker': 'ETFX'},
            'distributions': {
              'incomeCapitalGains': [
                {
                  'type': 'Dividend',
                  'recordDate': '12/01/2026',
                  'share': r'$0.53',
                  'payableDate': '12/15/2026',
                },
              ],
            },
          });
          return http.Response(
            '<div data-vgn-funds-profile="${const HtmlEscape().convert(data)}"></div>',
            200,
          );
        }
        if (host == 'query1.finance.yahoo.com') return http.Response('', 404);
        if (host == 'finance.yahoo.com') {
          return http.Response(
            File(
              'test/fixtures/dividend_announcements/yahoo-ko.html',
            ).readAsStringSync().replaceAll('KO', 'ETFX'),
            200,
          );
        }
        return http.Response('{"data":{"dividends":{"rows":[]}}}', 200);
      }),
    );
    final s = stock(
      symbol: 'ETFX',
    ).copyWith(englishName: 'Vanguard Example ETF');
    for (final force in [false, true]) {
      final row = (await sut.fetch(s, force: force)).announcements.single;
      expect(row.amount, .53);
      expect(row.exDate, day(1));
      expect(row.paymentDate, day(15));
      expect(row.sourceLabel, 'Vanguard · Yahoo Finance');
    }
    expect(hosts.where((h) => h.endsWith('finance.yahoo.com')), [
      'query1.finance.yahoo.com',
      'finance.yahoo.com',
    ]);
  });

  test('Yahoo 同期补单价和派息日，手动刷新复用补查，不再查完整的字段', () async {
    final urls = <Uri>[];
    final sut = service(
      MockClient((req) async {
        urls.add(req.url);
        if (req.url.host == 'finance.yahoo.com') {
          return http.Response(
            File(
              'test/fixtures/dividend_announcements/yahoo-ko.html',
            ).readAsStringSync(),
            200,
          );
        }
        return primary(declared: '11/20/2026');
      }),
    );
    for (final force in [false, true]) {
      final row = (await sut.fetch(
        stock(symbol: 'KO'),
        force: force,
      )).announcements.single;
      expect(row.amount, .53);
      expect(row.paymentDate, day(15));
      expect(row.declaredDate, DateTime(2026, 11, 20));
      expect(row.sources.length, 2);
    }
    expect(urls.map((u) => u.host), [
      'api.nasdaq.com',
      'finance.yahoo.com',
      'api.nasdaq.com',
    ]);
  });

  test('同一除息日的并发请求共享日历，不采纳错期公告、重复行和金额冲突', () async {
    var calendars = 0;
    final sut = service(
      MockClient((req) async {
        if (req.url.path != '/api/calendar/dividends') {
          return primary(amount: '0.75143', pay: '12/15/2026');
        }
        calendars++;
        return http.Response(
          jsonEncode({
            'data': {
              'calendar': {
                'rows': [
                  for (final symbol in ['A', 'B', 'C', 'C', 'D', 'E'])
                    {
                      'symbol': symbol,
                      'dividend_Ex_Date': symbol == 'E'
                          ? '12/02/2026'
                          : '12/01/2026',
                      'payment_Date': '12/15/2026',
                      'announcement_Date': symbol == 'B'
                          ? '12/17/2026'
                          : '11/28/2026',
                      'dividend_Rate': symbol == 'D' ? 0.75 : 0.75143,
                    },
                ],
              },
            },
          }),
          200,
        );
      }),
    );
    final results = await Future.wait([
      for (final symbol in ['A', 'B', 'C', 'D', 'E'])
        sut.fetch(stock(symbol: symbol)),
    ]);
    expect(calendars, 1);
    expect(
      results.first.announcements.single.declaredDate,
      DateTime(2026, 11, 28),
    );
    expect(
      results.first.announcements.single.sourceLabel,
      'Nasdaq · Nasdaq Calendar',
    );
    for (final r in results.skip(1)) {
      expect(r.announcements.single.declaredDate, isNull);
      expect(r.announcements.single.amount, .75143);
      expect(r.announcements.single.sources.length, 1);
    }
  });

  test('A 股按交易所和除息日核对实施方案，复用 F10 发放日，不按除息日推算', () async {
    var calls = 0;
    final sut = service(
      MockClient((req) async {
        final primary = req.url.host == 'datacenter-web.eastmoney.com';
        if (!primary) {
          calls++;
          expect(req.url.queryParameters['code'], 'SH600036');
        }
        final rows = [
          for (final d in [10, 11, 12, 13, 14])
            {
              'SECURITY_CODE': '600036',
              'SECUCODE': d == 11 ? '600036.SZ' : '600036.SH',
              'EX_DIVIDEND_DATE': '2026-11-$d',
              'ASSIGN_PROGRESS': primary
                  ? '实施分配'
                  : d == 12
                  ? '董事会预案'
                  : '实施方案',
              'PRETAX_BONUS_RMB': 10.13,
              'IMPL_PLAN_PROFILE': d == 13 ? '10派11元' : '10派10.13元',
              'PAY_CASH_DATE': d == 14 ? null : '2026-11-18',
            },
        ];
        return http.Response.bytes(
          utf8.encode(
            jsonEncode(
              primary
                  ? {
                      'success': true,
                      'result': {'data': rows},
                    }
                  : {'fhyx': rows},
            ),
          ),
          200,
        );
      }),
    );
    final s = stock(
      symbol: '600036',
    ).copyWith(marketType: MarketUtil.exchangeSH, secid: '1.600036');
    for (final force in [false, true]) {
      final rows = (await sut.fetch(s, force: force)).announcements;
      expect(rows.length, 5);
      final r = rows.singleWhere((r) => r.paymentDate != null);
      expect(r.amount, 1.013);
      expect(r.exDate, DateTime(2026, 11, 10));
      expect(r.paymentDate, DateTime(2026, 11, 18));
      expect(r.additionalSources.keys, contains('Eastmoney F10'));
    }
    expect(calls, 1);
  });

  test('Yahoo 补查遇到 429 后，其他代码和 Chart 暂停；已有主源信息可用', () async {
    final urls = <Uri>[];
    final sut = service(
      MockClient((req) async {
        urls.add(req.url);
        if (req.url.host == 'api.nasdaq.com') {
          return primary(pay: '12/12/2026', declared: '11/28/2026');
        }
        return http.Response('', 429, headers: {'retry-after': '120'});
      }),
    );
    for (final symbol in ['A', 'B']) {
      final row = (await sut.fetch(stock(symbol: symbol))).announcements.single;
      expect(row.paymentDate, day(12));
      expect(row.amount, isNull);
    }
    expect(urls.where((u) => u.host.endsWith('yahoo.com')).map((u) => u.host), [
      'finance.yahoo.com',
    ]);
  });
}
