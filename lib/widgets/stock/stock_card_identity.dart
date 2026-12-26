import 'package:material_ui/material_ui.dart';

import '../../config/institution.dart';
import '../../models/stock_model.dart';
import '../../utils/market_util.dart';
import '../asset/institution_picker.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import 'market_badges.dart';
import 'stock_columns.dart';
import 'stock_logo.dart';

/// 各页股票图标、名称及代码的统一布局：40 点图标、12 号加粗名称和 11 号代码。
class StockCardIdentity extends StatelessWidget {
  const StockCardIdentity({
    super.key,
    required this.stock,
    this.title,
    this.subtitle,
  });
  static String symbolAndMarket(StockModel stock) =>
      '${stock.symbol} · ${MarketUtil.marketLabel(stock.marketType)}';

  final StockModel stock;
  final String? title;
  final String? subtitle;

  /// 列表、卡片和表单共用的股票图标。
  static Widget logo(StockModel stock) => Container(
    width: StockColumns.logoWidth,
    height: 40,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(10),
      gradient: LinearGradient(
        colors: [
          stock.isPositive
              ? AppColors.rise.withValues(alpha: 0.7)
              : AppColors.fall.withValues(alpha: 0.7),
          stock.isPositive
              ? AppColors.rise.withValues(alpha: 0.4)
              : AppColors.fall.withValues(alpha: 0.4),
        ],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: StockLogo(stock: stock),
    ),
  );

  @override
  Widget build(BuildContext context) => Row(
    children: [
      logo(stock),
      const SizedBox(width: StockColumns.logoGap),
      Expanded(child: _buildCompanyInfo()),
    ],
  );

  Widget _buildCompanyInfo() {
    return DefaultTextHeightBehavior(
      textHeightBehavior: const TextHeightBehavior(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title ?? stock.companyName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyles.smallBold.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: AppLayout.listItemGap),
          Text(
            subtitle ?? stock.symbol,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyles.caption,
          ),
        ],
      ),
    );
  }
}

/// 持仓列表与平仓列表共用货币、市场与证券账户标识。
class StockCardBadges extends StatelessWidget {
  const StockCardBadges({
    super.key,
    required this.stock,
    this.showAccount = true,
  });
  final StockModel stock;
  final bool showAccount;

  @override
  Widget build(BuildContext context) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    runSpacing: 4,
    children: [
      MarketAndCurrencyBadges(
        market: stock.marketType,
        currency: stock.currency,
      ),
      if ((showAccount ? Institution.find(stock.institutionId) : null)
          case final item?)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: .7, height: 13, color: AppColors.separator),
            const SizedBox(width: 8),
            InstitutionIcon(item, size: 17),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                item.displayName,
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: TextStyles.caption.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
    ],
  );
}
