import 'package:material_ui/material_ui.dart';

import '../../models/stock_model.dart';
import '../../utils/market_util.dart';
import '../common/app_ui.dart';
import 'stock_card_identity.dart';
import 'trading_account.dart';

/// 收入日历、持仓股息和试算共用与股票卡片一致的图标、名称和代码布局。
class StockDetailRow extends StatelessWidget {
  final StockModel stock;
  final Widget trailing;
  final int? accountCount;
  const StockDetailRow({
    super.key,
    required this.stock,
    this.accountCount,
    required this.trailing,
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
              subtitle: accountCount == null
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
