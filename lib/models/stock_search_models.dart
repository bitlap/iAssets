import '../utils/market_util.dart';
import '../utils/stock_name.dart';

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
  final String market;
  final String? logoUrl;

  StockQuote({
    required this.code,
    required this.name,
    required this.currentPrice,
    required this.changePercent,
    required this.market,
    this.logoUrl,
    String? currency,
  }) : currency = currency ?? MarketUtil.currencyForMarket(market);
}
