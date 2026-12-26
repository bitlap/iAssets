import 'package:material_ui/material_ui.dart';

import '../../models/stock_model.dart';
import '../../utils/market_util.dart';
import '../common/app_borders.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import 'stock_card_identity.dart';
import 'trading_account.dart';

/// 收益日历、持仓股息和试算共用与股票卡片一致的图标、名称和代码布局。
class StockDetailRow extends StatelessWidget {
  final StockModel stock;
  final Widget trailing;
  final bool accountFirst;
  final int? accountCount;
  const StockDetailRow({
    super.key,
    required this.stock,
    this.accountCount,
    required this.trailing,
    this.accountFirst = false,
  });

  static Widget icon(StockModel stock) => StockCardIdentity.logo(stock);

  @override
  Widget build(BuildContext context) {
    final market =
        '${stock.symbol} · ${MarketUtil.marketLabel(stock.marketType)}';
    return LayoutBuilder(
      builder: (context, box) => Row(
        spacing: AppLayout.sectionGap,
        children: [
          Expanded(
            child: StockCardIdentity(
              stock: stock,
              title: accountCount == null
                  ? stock.companyName
                  : '${stock.companyName} ($accountCount)',
              subtitle: accountFirst
                  ? '${stock.symbol} · ${accountName(stock.institutionId)} · ${MarketUtil.marketLabel(stock.marketType)}'
                  : accountCount == null
                  ? withAccount(market, stock)
                  : market,
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: (box.maxWidth - AppLayout.sectionGap) / 2,
            ),
            child: trailing,
          ),
        ],
      ),
    );
  }
}

/// 与交易记录、股息记录弹窗共用卡片外观、列表留白和跟随列表的说明。
class HoldingStockCard extends StatelessWidget {
  const HoldingStockCard({
    super.key,
    required this.stock,
    required this.trailing,
  });

  final StockModel stock;
  final Widget trailing;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: AppLayout.listItemGap),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppLayout.cardRadius),
      border: Border.all(color: AppColors.border, width: AppBorders.width),
    ),
    child: StockDetailRow(stock: stock, trailing: trailing, accountFirst: true),
  );
}
