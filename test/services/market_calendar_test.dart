import 'dart:convert';
import 'dart:io';

import 'package:assets/models/stock_model.dart';
import 'package:assets/services/market_calendar_service.dart';
import 'package:assets/utils/exchange_session.dart';
import 'package:assets/utils/market_calendar.dart';
import 'package:assets/utils/market_calendar_data.dart';
import 'package:assets/utils/market_hours.dart';
import 'package:assets/utils/us_equity_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const zone = 'America/New_York';
  const monday = '2027-03-15';
  final instant = DateTime.utc(2027, 3, 15, 15);
  late Directory dir;
  late DateTime now;
  late List<http.Request> requests;
  late http.Response reply;
  late File file;
  final base = MarketCalendar.bundled.version;
  Map<String, dynamic> update([int? version]) {
    final data = jsonDecode(bundledCalendar) as Map<String, dynamic>;
    data['version'] = version ?? base + 1;
    data['markets'][zone][monday] = 'closed';
    return data;
  }

  MarketCalendarService create() => MarketCalendarService(
    directory: dir,
    clock: () => now,
    client: MockClient((r) async {
      requests.add(r);
      return reply;
    }),
  );
  setUp(() async {
    now = instant;
    requests = [];
    reply = http.Response(jsonEncode(update()), 200, headers: {'etag': '"a"'});
    dir = await Directory.systemTemp.createTemp('calendar-');
    file = File('${dir.path}/market-calendar-v1.json');
  });
  tearDown(() async {
    MarketCalendar.resetForTest();
    await dir.delete(recursive: true);
  });
  test('GitHub JSON 与离线版本相同', () {
    expect(
      File('calendar/v1.json').readAsStringSync().trim(),
      bundledCalendar.trim(),
    );
    expect(MarketCalendar.active.version, base);
  });
  test('并发合并，复用七天，离线重启，条件验证，休市修订延长上周结果', () async {
    final service = create();
    await service.restore();
    final fri = StockSession.at(
      zone,
      instant.subtract(const Duration(days: 3)),
      official: true,
    );
    final result = SessionProfit(
      fri.open,
      fri.nextOpen,
      10,
      100,
      schedule: MarketHours.signature([zone]),
    );
    expect(StockSession.isCurrent(result, instant), isFalse);
    expect(StockSession.at(zone, instant, official: true).open, fri.nextOpen);
    await Future.wait([service.refresh(), service.refresh()]);
    expect(requests, hasLength(1));
    expect(requests.single.url, MarketCalendarService.endpoint);
    expect(requests.single.url.query, isEmpty);
    expect(requests.single.followRedirects, isFalse);
    expect(StockSession.isCurrent(result, instant), isTrue);
    expect(StockSession.at(zone, instant, official: true).open, fri.open);
    expect(UsEquitySession.forInstant(instant), isNull);
    MarketCalendar.resetForTest();
    now = now.add(const Duration(days: 6));
    final restart = create();
    await restart.restore();
    await restart.refresh();
    expect(requests, hasLength(1));
    expect(MarketCalendar.active.version, base + 1);
    now = now.add(const Duration(days: 1));
    reply = http.Response('', 304);
    await restart.refresh();
    expect(requests.last.headers['If-None-Match'], '"a"');
    now = now.add(const Duration(hours: 7));
    await restart.refresh();
    expect(requests, hasLength(2));
  });
  test('异常、回滚、同版本篡改、缺失日期与超长响应均保留上次有效数据，重启后继续退避', () async {
    final service = create();
    await service.restore();
    await service.refresh();
    now = now.add(const Duration(days: 8));
    final missing = update(base + 2);
    missing['markets'][zone].remove(monday);
    final conflict = update();
    conflict['markets'][zone][monday] = 'regular';
    final invalid = update(base + 2);
    invalid['markets'][zone]['2027-02-30'] = 'closed';
    for (final bad in [
      http.Response('', 429),
      http.Response('x' * 131073, 200),
      http.Response('{', 200),
      for (final body in [missing, invalid, conflict, update(base - 1)])
        http.Response(jsonEncode(body), 200),
    ]) {
      reply = bad;
      final count = requests.length;
      await service.refresh();
      expect(requests, hasLength(count + 1));
      MarketCalendar.resetForTest();
      final restart = create();
      await restart.restore();
      await restart.refresh();
      expect(requests, hasLength(count + 1));
      expect(UsEquitySession.forInstant(instant), isNull);
      now = now.add(const Duration(hours: 6));
    }
  });
  test('损坏缓存降级，特殊开收盘与恢复正常交易跨市场生效', () async {
    await file.writeAsString('broken');
    final service = create();
    await service.restore();
    expect(MarketCalendar.active.version, base);
    final special = update();
    special['markets'][zone][monday] = {'open': '10:30', 'close': '14:00'};
    special['markets']['Asia/Shanghai']['2027-02-05'] = 'regular';
    special['markets']['Asia/Tokyo'][monday] = {'close': '12:00'};
    reply = http.Response(jsonEncode(special), 200);
    await service.refresh();
    final s = StockSession.at(zone, instant);
    expect(s.open, DateTime.utc(2027, 3, 15, 14, 30));
    expect(s.close, DateTime.utc(2027, 3, 15, 18));
    expect(
      ExchangeSession.closeOn('Asia/Tokyo', instant),
      DateTime.utc(2027, 3, 15, 3),
    );
    expect(
      ExchangeSession.closeOn('Asia/Shanghai', DateTime.utc(2027, 2, 5)),
      isNotNull,
    );
  });
  test('非法时段和未知市场拒绝整包', () {
    for (final rule in [
      {'open': '25:00'},
      {'open': '15:00', 'close': '10:00'},
      'other',
      {'close': null},
    ]) {
      final data = update();
      data['markets'][zone][monday] = rule;
      expect(() => MarketCalendar.parse(data), throwsFormatException);
    }
    final data = update();
    data['markets']['unknown'] = {};
    expect(() => MarketCalendar.parse(data), throwsFormatException);
  });
}
