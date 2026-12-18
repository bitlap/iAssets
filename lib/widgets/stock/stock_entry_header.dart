import '../stock/trading_account.dart';
import 'package:flutter/material.dart';
import '../../models/stock_model.dart';
import '../../utils/currency_util.dart';
import '../../utils/market_util.dart';
import '../../l10n/l10n.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';
import 'stock_style.dart';
import 'stock_logo.dart';
import 'stock_identity_title.dart';

/// 交易及派息表单使用相同的股票标识、市场和持仓信息。
class StockEntryHeader extends StatelessWidget {
  final StockModel stock;
  final String? currency;
  final Color? currencyColor;
  final bool showAccount;
  final bool showShares;
  const StockEntryHeader({
    super.key,
    required this.stock,
    this.currency,
    this.currencyColor,
    this.showAccount = true,
    this.showShares = true,
  });
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: StockLogo(stock: stock),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        flex: 2,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StockIdentityTitle(
              stock: stock,
              currency: currency,
              currencyColor: currencyColor,
            ),
            Wrap(
              spacing: 6,
              children: [
                Text(
                  MarketUtil.marketLabel(stock.marketType),
                  key: const ValueKey('entry-market'),
                  style: TextStyles.caption.copyWith(
                    color: StockStyle.marketColor(stock.marketType),
                  ),
                ),
                if (showAccount && stock.institutionId != null)
                  TradingAccountLabel(
                    stock.institutionId,
                    size: 16,
                    style: TextStyles.caption,
                  ),
              ],
            ),
          ],
        ),
      ),
      if (showShares) const SizedBox(width: 8),
      if (showShares)
        Expanded(
          child: Column(
            key: const ValueKey('entry-current-position'),
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                L10n.t('entryCurrentShares'),
                textAlign: TextAlign.end,
                style: TextStyles.caption,
              ),
              SensitiveText(
                CurrencyUtil.formatQuantity(stock.shares),
                textAlign: TextAlign.end,
                style: TextStyles.body13,
              ),
            ],
          ),
        ),
    ],
  );
}
