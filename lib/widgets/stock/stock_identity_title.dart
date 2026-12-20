import 'package:material_ui/material_ui.dart';

import '../../models/stock_model.dart';
import '../common/app_ui.dart';

String stockIdentityTitle(StockModel stock, {String? currency}) =>
    '${stock.companyName} · ${stock.symbol} · ${currency ?? stock.currency}';

/// 股票名称、代码和币种按阅读方向排列，正常宽度下优先保留代码和币种。
class StockIdentityTitle extends StatelessWidget {
  const StockIdentityTitle({
    super.key,
    required this.stock,
    this.currency,
    this.currencyColor,
  });

  final StockModel stock;
  final String? currency;
  final Color? currencyColor;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final caption = TextStyles.caption;
      final suffix = ' · ${stock.symbol} · ${currency ?? stock.currency}';
      final painter = TextPainter(
        text: TextSpan(text: suffix, style: caption),
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: Directionality.of(context),
      )..layout();
      final fits =
          box.maxWidth - painter.width >=
          MediaQuery.textScalerOf(context).scale(48);
      painter.dispose();
      if (!fits) {
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          runSpacing: 4,
          children: [
            Text(stock.companyName, style: TextStyles.subtitle),
            Text('· ${stock.symbol} ·', style: caption),
            Text(
              currency ?? stock.currency,
              style: caption.copyWith(color: currencyColor),
            ),
          ],
        );
      }
      return Row(
        children: [
          Flexible(
            child: Text(
              stock.companyName,
              style: TextStyles.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(' · ${stock.symbol} · ', style: caption),
          Text(
            currency ?? stock.currency,
            style: caption.copyWith(color: currencyColor),
          ),
        ],
      );
    },
  );
}
