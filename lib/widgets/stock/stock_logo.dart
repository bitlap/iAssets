import 'dart:typed_data';

import '../../utils/custom_stock_image.dart';

import 'package:material_ui/material_ui.dart';

import '../../models/stock_model.dart';
import '../../utils/logo_cacher.dart';
import '../../utils/market_util.dart';
import '../../utils/stock_logo_urls.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';

/// 所有股票入口共用本地图标、市场缓存、下载和文字回退规则。
class StockLogo extends StatefulWidget {
  final StockModel stock;
  const StockLogo({super.key, required this.stock});
  @override
  State<StockLogo> createState() => _StockLogoState();
}

class _StockLogoState extends State<StockLogo> {
  String? _embeddedSource;
  Uint8List? _embeddedBytes;

  @override
  Widget build(BuildContext context) {
    final stock = widget.stock;
    final source = stock.isCustom ? stock.customLogo : null;
    if (source != _embeddedSource) {
      _embeddedSource = source;
      _embeddedBytes = null;
      if (source != null) {
        try {
          _embeddedBytes = CustomStockImage.decode(source);
        } on FormatException {
          /* 损坏图片显示文字占位，不显示过时的缓存。 */
        }
      }
    }
    final fallbackChar = StockLogoUrls.fallbackText(
      stock.companyName,
      stock.symbol,
    );
    // 同步/备份携带的图片优先于旧本机缓存，恢复后不能继续显示过时图片。
    if (stock.isCustom && stock.customLogo != null) {
      if (_embeddedBytes == null) return _buildFallbackChar(fallbackChar);
      return Image.memory(
        _embeddedBytes!,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _buildFallbackChar(fallbackChar),
      );
    }
    if (stock.isCustom && stock.customLogoSpecified) {
      return _buildFallbackChar(fallbackChar);
    }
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
