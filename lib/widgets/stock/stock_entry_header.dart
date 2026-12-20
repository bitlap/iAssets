import 'package:material_ui/material_ui.dart';

import '../../models/stock_model.dart';
import '../../utils/currency_util.dart';
import '../../l10n/l10n.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';
import 'stock_card_identity.dart';

/// 交易及公司行动表单使用与股票卡片一致的图标、名称和代码。
class StockEntryHeader extends StatelessWidget {
  final StockModel stock;
  final bool showShares;
  const StockEntryHeader({
    super.key,
    required this.stock,
    this.showShares = true,
  });
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(flex: 2, child: StockCardIdentity(stock: stock)),
      if (showShares) const SizedBox(width: 8),
      if (showShares)
        Expanded(
          child: Column(
            key: const ValueKey('entry-current-position'),
            mainAxisSize: MainAxisSize.min,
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
