import 'package:flutter/material.dart';
import '../../models/stock_model.dart';
import '../../utils/logo_cacher.dart';
import '../../utils/market_util.dart';
import '../../utils/stock_logo_urls.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';

/// 所有股票入口共用本地图标、市场缓存、下载和文字回退规则。
class StockLogo extends StatelessWidget {
  final StockModel stock;
  const StockLogo({super.key, required this.stock});
  @override
  Widget build(BuildContext context) {
    final fallbackChar = StockLogoUrls.fallbackText(
      stock.companyName,
      stock.symbol,
    );
    final key = stock.isCustom
        ? stock.symbol
        : StockLogoUrls.cacheKey(stock.symbol, stock.marketType);
    // 旧版本只下载美股公司图标，已有美股缓存仍可离线使用。
    final cached =
        LogoCacher.syncCached(key) ??
        (!stock.isCustom && MarketUtil.isUSMarket(stock.marketType)
            ? LogoCacher.syncCached(stock.symbol)
            : null);
    if (cached != null) {
      return Image(
        image: cached,
        fit: stock.isCustom ? BoxFit.cover : BoxFit.contain,
        errorBuilder: (_, _, _) => _buildFallbackChar(fallbackChar),
      );
    }
    if (stock.isCustom) return _buildFallbackChar(fallbackChar);
    final urls = StockLogoUrls.forStock(
      stock.symbol,
      stock.marketType,
      secid: stock.secid,
    );
    if (urls.isEmpty) return _buildFallbackChar(fallbackChar);
    final logoFuture = LogoCacher.getStockLogo(
      stock.symbol,
      stock.marketType,
      secid: stock.secid,
    );
    return FutureBuilder<ImageProvider?>(
      future: logoFuture,
      builder: (_, snapshot) {
        if (snapshot.connectionState == ConnectionState.done) {
          if (snapshot.hasData) {
            return Image(
              image: snapshot.data!,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => _buildFallbackChar(fallbackChar),
            );
          }
          return _buildFallbackChar(fallbackChar);
        }
        return Container(color: AppColors.surfaceElevated);
      },
    );
  }

  Widget _buildFallbackChar(String char) {
    return Center(child: Text(char, style: TextStyles.dialogTitle));
  }
}
