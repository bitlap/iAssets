import 'dart:convert';
import 'dart:io';
import 'package:assets/config/app_config.dart';
import 'package:assets/models/dividend_announcement.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/dividend_announcement_service.dart';
import 'package:assets/services/serde/converters.dart';
import 'package:assets/utils/dividend_analysis.dart';
import 'package:assets/utils/market_util.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> fixture(String name) =>
    jsonDecode(
          File(
            'test/fixtures/dividend_announcements/$name.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;
StockModel stock({
  String symbol = 'KO',
  String market = MarketUtil.exchangeNYSE,
  double shares = 40,
}) => StockModel(
  symbol: symbol,
  companyName: symbol,
  currentPrice: 100,
  shares: shares,
  totalValue: shares * 100,
  profitLossPercent: 0,
  profitLossAmount: 0,
  isPositive: true,
  marketType: market,
  secid: '106.$symbol',
);

void main() {
  final now = DateTime(2026, 12, 11);
  test('后续日程包含今天及范围最后一天，排除过去和结束边界，全部不设上限', () {
    final today = DateTime(2026, 12, 11, 23, 59);
    DateTime day(int offset) => DateTime(2026, 12, 11 + offset);
    for (final days in [7, 30, 180]) {
      expect(isUpcomingDividendDate(day(-1), today, days), isFalse);
      expect(isUpcomingDividendDate(day(0), today, days), isTrue);
      expect(isUpcomingDividendDate(day(days - 1), today, days), isTrue);
      expect(isUpcomingDividendDate(day(days), today, days), isFalse);
    }
    expect(isUpcomingDividendDate(day(1000), today, null), isTrue);
    expect(isUpcomingDividendDate(day(-1), today, null), isFalse);
    expect(isUpcomingDividendDate(null, today, null), isFalse);
  });
  for (final stockStatus in [200, 404]) {
    test('普通股空数据或 404 时查询 ETF 派息和资料，保留 ETF 来源链接：$stockStatus', () async {
      final uris = <Uri>[];
      final service = DividendAnnouncementService(
        client: MockClient((request) async {
          uris.add(request.url);
          if (request.url.queryParameters['assetclass'] == 'stocks') {
            return http.Response('{"data":null}', stockStatus);
          }
          if (request.url.path.endsWith('/info')) {
            return http.Response(
              '{"data":{"symbol":"ETFX","companyName":"Example ETF","assetClass":"ETF"}}',
              200,
            );
          }
          // 合成路由测试，金额和日期不是 ETFX 实际公告。
          return http.Response(jsonEncode(fixture('nasdaq-aapl')), 200);
        }),
        clock: () => now,
      );
      addTearDown(service.dispose);
      final security = stock(symbol: 'ETFX', market: MarketUtil.exchangeAMEX);
      final result = await service.fetch(security);
      expect(result.status, DividendSourceStatus.available);
      expect(uris.map((uri) => uri.queryParameters['assetclass']), [
        'stocks',
        'etf',
        'etf',
      ]);
      expect(uris.map((uri) => uri.path), [
        '/api/quote/ETFX/dividends',
        '/api/quote/ETFX/dividends',
        '/api/quote/ETFX/info',
      ]);
      expect(
        result.announcements.first.sourceUrl,
        'https://www.nasdaq.com/market-activity/etf/etfx/dividend-history',
      );
      await service.fetch(security);
      expect(uris.length, 3);
    });
  }
  test('ETF 和普通股都缺失时继续备用源，不伪造 VUG 公告', () async {
    final service = DividendAnnouncementService(
      client: MockClient((request) async {
        if (request.url.host == 'api.nasdaq.com') {
          return http.Response('{"data":{"dividends":{"rows":null}}}', 200);
        }
        return http.Response(
          '<script data-sveltekit-fetched data-url="quoteSummary">'
          '${jsonEncode({
            'body': jsonEncode({
              'quoteSummary': {
                'result': [
                  {
                    'price': {'symbol': 'VUG'},
                    'calendarEvents': null,
                  },
                ],
              },
            }),
          })}'
          '</script>',
          200,
        );
      }),
      clock: () => now,
    );
    addTearDown(service.dispose);
    final result = await service.fetch(
      stock(symbol: 'VUG', market: MarketUtil.exchangeAMEX),
    );
    expect(result.announcements, isEmpty);
    expect(result.status, DividendSourceStatus.failed);
  });
  test('派息日调整仍属同一期，冲突的现金组成不冒充完整金额', () async {
    final json = fixture('nasdaq-aapl');
    final first = Map<String, dynamic>.from(
      json['data']['dividends']['rows'][0] as Map,
    );
    json['data']['dividends']['rows'] = [
      first,
      {...first, 'amount': r'$0.30'},
      {...first, 'amount': r'$0.300012'},
      {...first, 'amount': r'$0.30'},
    ];
    final service = DividendAnnouncementService(
      client: MockClient((_) async => http.Response(jsonEncode(json), 200)),
      clock: () => now,
    );
    addTearDown(service.dispose);
    final result = await service.fetch(
      stock(symbol: 'AAPL', market: MarketUtil.exchangeNASDAQ),
    );
    expect(result.announcements.length, 1);
    expect(result.announcements.single.amount, isNull);
    final row = result.announcements.single;
    expect(row.description, isNull);
    expect(row.components, [
      (amount: .27, currency: 'USD'),
      (amount: .30, currency: 'USD'),
      (amount: .300012, currency: 'USD'),
    ]);
    final restored = DividendAnnouncement.fromJson(row.toJson());
    expect(restored.components, row.components);
    final projection = DividendProjection(restored, null);
    expect(projection.needsAmountReview, isTrue);
    expect(projection.registerAmount, isNull);
    expect(projection.gross(100), isNull);
    final rescheduled = DividendAnnouncement(
      symbol: row.symbol,
      source: row.source,
      sourceUrl: row.sourceUrl,
      fetchedAt: now,
      exDate: row.exDate,
      paymentDate: now.add(const Duration(days: 5)),
    );
    expect(rescheduled.id, row.id);
  });
  test('海外证券首页补齐日、英、场外日程；缺派息日和便士单位不猜', () {
    for (final (symbol, market, currency) in [
      ('7203.T', MarketUtil.exchangeJPX, 'JPY'),
      ('SHEL.L', MarketUtil.exchangeLSE, 'GBP'),
      ('NSRGY', MarketUtil.exchangeOTCBB, 'USD'),
    ]) {
      final html = File(
        'test/fixtures/dividend_announcements/yahoo-${symbol.toLowerCase()}.html',
      ).readAsStringSync();
      final row = DividendAnnouncementService.parseYahooPage(
        html,
        stock: stock(symbol: symbol, market: market),
        providerSymbol: symbol,
        fetchedAt: now,
      )!.single;
      expect(row.currency, symbol == 'SHEL.L' ? null : currency);
      expect(row.announcementConfirmed, isFalse);
      if (symbol != 'NSRGY') expect(row.paymentDate, isNull);
      if (symbol == 'SHEL.L') expect(row.amount, isNull);
    }
  });
  test('A股每十股转每股，缺少派息日不能当作除息日', () {
    final rows = DividendAnnouncementService.parseEastMoney(
      fixture('east-cn'),
      symbol: '600519',
      hk: false,
      fetchedAt: now,
    );
    expect(rows.first.amount, closeTo(28.02423, 1e-8));
    expect(rows.first.currency, 'CNY');
    expect(rows.first.paymentDate, isNull);
    expect(rows.first.exDate, DateTime(2026, 6, 26));
    final json = fixture('east-cn');
    json['result']['data'][0]['PRETAX_BONUS_RMB'] = 10.13;
    final precise = DividendAnnouncementService.parseEastMoney(
      json,
      symbol: '600519',
      hk: false,
      fetchedAt: now,
    ).first;
    expect(precise.amount, 1.013);
    expect(dividendPerShareText(precise, exact: true), endsWith('1.013'));
    json['result']['data'][0]['ASSIGN_PROGRESS'] = '董事会预案';
    expect(
      DividendAnnouncementService.parseEastMoney(
        json,
        symbol: '600519',
        hk: false,
        fetchedAt: now,
      ).length,
      rows.length - 1,
    );
  });
  test('港股过滤不派息方案，币种及日期从本期方案读取', () {
    final rows = DividendAnnouncementService.parseEastMoney(
      fixture('hk-real'),
      symbol: '00700',
      hk: true,
      fetchedAt: now,
    );
    expect(rows.length, 1);
    expect(rows.single.amount, 5.3);
    expect(rows.single.currency, 'HKD');
    expect(rows.single.paymentDate, DateTime(2026, 6, 1));
    final json = fixture('hk-real');
    json['result']['data'][3]['PLAN_EXPLAIN'] = '每股派港币5.3元及实物分派';
    final complex = DividendAnnouncementService.parseEastMoney(
      json,
      symbol: '00700',
      hk: true,
      fetchedAt: now,
    ).single;
    expect(complex.amount, isNull);
    expect(complex.currency, isNull);
  });
  test('Nasdaq现金记录保留本期日期，非现金及无效日期过滤', () {
    final json = fixture('nasdaq-aapl');
    final rows = DividendAnnouncementService.parseNasdaq(
      json,
      symbol: 'AAPL',
      fetchedAt: now,
    );
    expect(rows.first.amount, .27);
    expect(rows.first.paymentDate, DateTime(2026, 11, 16));
    json['data']['dividends']['rows'][0]['exOrEffDate'] = '02/30/2026';
    json['data']['dividends']['rows'][1]['type'] = 'Stock';
    expect(
      DividendAnnouncementService.parseNasdaq(
        json,
        symbol: 'AAPL',
        fetchedAt: now,
      ),
      isEmpty,
    );
  });
  test('缺除息日时保留派息日、公告日或登记日，过滤无日期记录', () {
    final json = fixture('nasdaq-aapl');
    final row = json['data']['dividends']['rows'][0];
    final noEx = {...row as Map, 'exOrEffDate': 'N/A'};
    final noPay = {...noEx, 'paymentDate': null};
    final noDeclaration = {...noPay, 'declarationDate': null};
    json['data']['dividends']['rows'] = [
      noEx,
      noPay,
      noDeclaration,
      {...noDeclaration, 'recordDate': null},
    ];
    final rows = DividendAnnouncementService.parseNasdaq(
      json,
      symbol: 'AAPL',
      fetchedAt: DateTime(2026, 12, 18),
    );
    expect(rows.map((r) => r.noticeDate), [
      DateTime(2026, 11, 16),
      DateTime(2026, 11, 2),
      DateTime(2026, 11, 12),
    ]);
    expect(rows.map((r) => r.id).toSet(), hasLength(3));
    expect(rows.skip(1).every((r) => r.calendarDate == null), isTrue);
    final cn = fixture('east-cn');
    cn['result']['data'] = [
      {
        ...cn['result']['data'][0] as Map,
        'PAY_DATE': null,
        'EX_DIVIDEND_DATE': null,
        'NOTICE_DATE': '2026-06-20',
      },
    ];
    final notice = DividendAnnouncementService.parseEastMoney(
      cn,
      symbol: '600519',
      hk: false,
      fetchedAt: now,
    ).single;
    expect(notice.calendarDate, isNull);
    expect(notice.noticeDate, DateTime(2026, 6, 20));
  });
  test('Yahoo核对证券身份及本期除息日，不能用年化金额推算', () {
    final html = File(
      'test/fixtures/dividend_announcements/yahoo-ko.html',
    ).readAsStringSync();
    final row = DividendAnnouncementService.parseYahooPage(
      html,
      stock: stock(),
      providerSymbol: 'KO',
      fetchedAt: now,
    )!.single;
    expect(row.amount, .53);
    expect(row.paymentDate, DateTime(2026, 12, 15));
    expect(
      DividendAnnouncementService.parseYahooPage(
        html,
        stock: stock(),
        providerSymbol: 'AAPL',
        fetchedAt: now,
      ),
      isNull,
    );
    final mismatch = html
        .replaceAll('1796083200', '1796169600')
        .replaceFirst('1796169600', '1796083200');
    expect(
      DividendAnnouncementService.parseYahooPage(
        mismatch,
        stock: stock(),
        providerSymbol: 'KO',
        fetchedAt: now,
      )!.single.amount,
      isNull,
    );
    expect(
      DividendAnnouncementService.parseYahooPage(
        '<html>Consent required</html>',
        stock: stock(),
        providerSymbol: 'KO',
        fetchedAt: now,
      ),
      isNull,
    );
  });
  test('海外证券映射保持前导零、伦敦代码和美股类别股', () {
    expect(
      DividendAnnouncementService.yahooSymbols(
        stock(symbol: '00700', market: MarketUtil.exchangeHK),
      ),
      ['0700.HK'],
    );
    expect(
      DividendAnnouncementService.yahooSymbols(
        stock(symbol: '005930', market: MarketUtil.exchangeKRX),
      ),
      ['005930.KS', '005930.KQ'],
    );
    expect(
      DividendAnnouncementService.yahooSymbols(
        stock(symbol: '7203', market: MarketUtil.exchangeJPX),
      ),
      ['7203.T'],
    );
    expect(
      DividendAnnouncementService.yahooSymbols(
        stock(symbol: 'BT.A', market: MarketUtil.exchangeLSE),
      ),
      ['BT-A.L'],
    );
    expect(DividendAnnouncementService.yahooSymbols(stock(symbol: 'BRK.B')), [
      'BRK-B',
    ]);
  });
  test('来源失败不能变成无公告；命中缓存不重复请求且刷新失败保留旧数据', () async {
    var requests = 0, fail = false;
    var clock = now;
    final service = DividendAnnouncementService(
      client: MockClient((request) async {
        requests++;
        if (fail) return http.Response('', 429);
        return http.Response(jsonEncode(fixture('nasdaq-aapl')), 200);
      }),
      clock: () => clock,
    );
    addTearDown(service.dispose);
    final security = stock(symbol: 'AAPL', market: MarketUtil.exchangeNASDAQ);
    final second = security.openIn('IBKR');
    final results = await Future.wait([
      service.fetch(security),
      service.fetch(second, force: true),
      service.fetch(security.openIn('FUTU')),
    ]);
    final initial = results.first;
    expect(results, everyElement(same(initial)));
    expect(service.cached(second), same(initial));
    expect(requests, 1);
    expect(initial.status, DividendSourceStatus.available);
    expect(initial.requestedAt, now);
    expect(service.cached(security), same(initial));
    expect(service.cached(stock(symbol: 'AAPL')), isNull);
    clock = now.add(const Duration(hours: 1));
    expect((await service.fetch(security)).requestedAt, now);
    expect(requests, 1);
    fail = true;
    final stale = await service.fetch(security, force: true);
    expect(stale.status, DividendSourceStatus.cached);
    expect(stale.announcements, isNotEmpty);
    expect(stale.requestedAt, now);
    clock = now.add(const Duration(hours: 6));
    expect(service.cached(security), isNull);
    fail = false;
    expect((await service.fetch(security, force: true)).requestedAt, clock);
  });
  test('Yahoo认证接口不可用时只请求公开页面，不获取登录凭证', () async {
    final uris = <Uri>[];
    final service = DividendAnnouncementService(
      client: MockClient((request) async {
        uris.add(request.url);
        if (request.url.host == 'api.nasdaq.com') {
          return http.Response('{"data":{"dividends":{"rows":null}}}', 200);
        }
        return http.Response(
          File(
            'test/fixtures/dividend_announcements/yahoo-ko.html',
          ).readAsStringSync(),
          200,
        );
      }),
      clock: () => now,
    );
    addTearDown(service.dispose);
    expect((await service.fetch(stock())).announcements.single.amount, .53);
    expect(uris.where((uri) => uri.host == 'finance.yahoo.com'), hasLength(1));
    expect(uris.last.path, '/api/calendar/dividends');
    expect(
      uris.any(
        (u) => u.path.contains('crumb') || u.path.contains('quoteSummary'),
      ),
      isFalse,
    );
  });
  test('估算只回放除息日前记录，历史缺失或校正时不猜股数', () {
    final announcement = DividendAnnouncement(
      symbol: 'KO',
      source: 'test',
      sourceUrl: 'https://example.com',
      fetchedAt: now,
      exDate: DateTime(2026, 12, 1),
      paymentDate: DateTime(2026, 12, 15),
      amount: .53,
      currency: 'USD',
    );
    final records = [
      OperationRecord(
        date: DateTime(2026, 11, 1),
        type: StockConfig.opBuyType,
        description: '',
        amount: 100,
        shares: 30,
      ),
      OperationRecord(
        date: DateTime(2026, 12, 1),
        type: StockConfig.opBuyType,
        description: '',
        amount: 100,
        shares: 10,
      ),
    ];
    expect(dividendReferenceShares(stock(), records, announcement, null), 30);
    expect(dividendReferenceShares(stock(), [], announcement, null), isNull);
    expect(
      dividendReferenceShares(stock(shares: 50), records, announcement, null),
      isNull,
    );
    expect(
      dividendReferenceShares(
        stock(),
        [],
        announcement,
        const DividendEstimateOverride(shares: 12, taxRate: .3),
      ),
      12,
    );
  });
  test('公告登记关联在导出导入和编辑后保留，兼容旧备份', () {
    final announcement = DividendAnnouncement(
      symbol: 'KO',
      source: 'test',
      sourceUrl: 'https://example.com',
      fetchedAt: now,
      exDate: DateTime(2026, 12, 1),
      paymentDate: DateTime(2026, 12, 15),
      amount: .53,
      currency: 'USD',
    );
    final record = DividendRecord(
      date: DateTime(2026, 12, 16),
      amount: .53,
      shares: 40,
      currency: 'USD',
      announcementId: announcement.id,
    );
    final restored = dividendRecordsFromJson(
      dividendRecordsToJson({
        'KO': [record.copyWith(amount: .54)],
      }),
    )['KO']!.single;
    expect(restored.announcementId, announcement.id);
    expect(dividendAlreadyRecorded(announcement, [restored]), isTrue);
    final legacy = DividendRecord(
      date: announcement.paymentDate!,
      amount: .53,
      shares: 40,
      currency: 'USD',
    );
    expect(dividendAlreadyRecorded(announcement, [legacy]), isTrue);
    expect(
      DividendAnnouncement.fromJson(announcement.toJson()).id,
      announcement.id,
    );
  });
}
