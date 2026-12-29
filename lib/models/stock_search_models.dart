import '../utils/market_util.dart';
import '../utils/stock_name.dart';
import '../utils/trading_day_util.dart';
import '../utils/exchange_session.dart';

/// 股票搜索结果模型
class StockSearchResult {
  final String code; // 股票代码，如 AAPL, 00700
  final String originalName; // 保留搜索来源名称，不随语言切换覆盖。
  final String? englishName;
  String get name => localizedStockName(originalName, englishName);
  final String market; // 提供方的原始市场名称，如 JPX、HK、沪A、深A
  final String secid; // 东方财富 secid，如 105.AAPL, 116.00700

  StockSearchResult({
    required this.code,
    required String name,
    this.englishName,
    required this.market,
    required this.secid,
  }) : originalName = name;
}

/// 股票实时行情
class StockQuote {
  final String currency;
  final String code;
  final String name;
  final double currentPrice;
  final double changePercent;
  final double? previousClose;
  final String market;
  final String? logoUrl;
  final DateTime? marketTime;
  final ({DateTime start, DateTime end})? regularSession;
  final bool fromProvider;

  StockQuote({
    required this.code,
    required this.name,
    required this.currentPrice,
    required this.changePercent,
    required this.market,
    this.previousClose,
    this.logoUrl,
    this.marketTime,
    this.regularSession,
    this.fromProvider = false,
    String? currency,
  }) : currency = currency ?? MarketUtil.currencyForMarket(market);

  static DateTime? epochTime(Object? value) {
    final seconds = num.tryParse(value.toString());
    if (seconds == null ||
        !seconds.isFinite ||
        seconds < 946684800 ||
        seconds >= 4102444800) {
      return null;
    }
    return DateTime.fromMillisecondsSinceEpoch(
      seconds.toInt() * 1000,
      isUtc: true,
    );
  }

  static DateTime? tencentTime(String value, String prefix) {
    final digits = value.replaceAll(RegExp(r'[-/: ]'), '');
    if (!RegExp(r'^\d{14}$').hasMatch(digits)) return null;
    final date = DateTime.tryParse(
      '${digits.substring(0, 8)}T${digits.substring(8)}Z',
    );
    if (date == null ||
        date
                .toIso8601String()
                .replaceAll(RegExp(r'[-:T]'), '')
                .substring(0, 14) !=
            digits) {
      return null;
    }
    if (prefix == 'us') {
      final standard = date.add(const Duration(hours: 5));
      return TradingDayUtil.isEasternDST(standard)
          ? standard.subtract(const Duration(hours: 1))
          : standard;
    }
    return date.subtract(const Duration(hours: 8));
  }

  bool get hasPreviousClose =>
      previousClose != null && previousClose!.isFinite && previousClose! > 0;

  bool canSampleAt(DateTime now) {
    final time = marketTime;
    if (time == null) return !fromProvider;
    final age = now.difference(time);
    if (age < const Duration(minutes: -2)) return false;
    final zone = ExchangeSession.zoneForMarket(market);
    if (zone != null) {
      final window = StockSession.at(zone, now, official: true);
      if (time.isBefore(window.open)) return false;
      if (!now.isBefore(window.close)) {
        // A known holiday can span more than ten days. Only the last
        // regular session is eligible, never a holiday or after-hours tick.
        return !time.isAfter(window.close);
      }
      if (zone == 'America/New_York') return age <= const Duration(minutes: 45);
    } else if (age > const Duration(days: 10)) {
      return false;
    }
    final session = regularSession;
    final trading =
        session == null ||
            now.difference(session.end) >= const Duration(hours: 18)
        ? _normallyTrading(now)
        : !now.isBefore(session.start.add(const Duration(minutes: 15))) &&
              now.isBefore(session.end);
    return !trading || age <= const Duration(minutes: 45);
  }

  bool _normallyTrading(DateTime time) {
    final hk =
        market == MarketUtil.exchangeHK || market == MarketUtil.searchMarketHK;
    final cn = MarketUtil.isChineseMarket(market);
    if (!hk && !cn) return false;
    final local = time.toUtc().add(const Duration(hours: 8));
    if (local.weekday > DateTime.friday) return false;
    final minute = local.hour * 60 + local.minute;
    return (minute >= 9 * 60 + 45 && minute < (hk ? 12 * 60 : 11 * 60 + 30)) ||
        (minute >= 13 * 60 + 15 && minute < (hk ? 16 : 15) * 60);
  }
}
