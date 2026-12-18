import '../stock/trading_account.dart';
import 'package:flutter/material.dart';

import '../../models/stock_model.dart';
import '../../utils/market_util.dart';
import '../common/app_ui.dart';
import 'stock_logo.dart';

/// 收入日历与持仓股息的股票图标、名称和市场信息使用相同布局。
class StockDetailRow extends StatelessWidget {
  final StockModel stock;
  final Widget trailing;
  const StockDetailRow({
    super.key,
    required this.stock,
    required this.trailing,
  });

  static Widget icon(StockModel stock) => SizedBox.square(
    dimension: 34,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: StockLogo(stock: stock),
    ),
  );

  @override
  Widget build(BuildContext context) => Row(
    children: [
      icon(stock),
      const SizedBox(width: AppLayout.sectionGap),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(stock.companyName, style: TextStyles.subtitle),
            Text(
              withAccount(
                '${stock.symbol} · ${MarketUtil.marketLabel(stock.marketType)}',
                stock,
              ),
              style: TextStyles.caption,
            ),
          ],
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: trailing,
        ),
      ),
    ],
  );
}
