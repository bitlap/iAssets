import 'package:material_ui/material_ui.dart';

import '../../config/stock_config.dart';
import '../../utils/currency_util.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';

/// 持仓盈亏与持仓股息共用。标题与数值分行布局，长译文换行时三列数字仍对齐。
class HoldingSummaryRow extends StatelessWidget {
  const HoldingSummaryRow({
    super.key,
    required this.marketValue,
    required this.currency,
    required this.amountLabel,
    required this.amount,
    required this.rateLabel,
    required this.rate,
    required this.color,
  });

  final double marketValue;
  final String currency;
  final String amountLabel;
  final String amount;
  final String rateLabel;
  final String rate;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final columns = [
      (
        StockConfig.stockTotalValue,
        CurrencyUtil.formatMoney(marketValue, currency, compact: true),
        TextAlign.start,
        AlignmentDirectional.centerStart,
        AppColors.textPrimary,
      ),
      (
        amountLabel,
        amount,
        TextAlign.center,
        AlignmentDirectional.center,
        color,
      ),
      (rateLabel, rate, TextAlign.end, AlignmentDirectional.centerEnd, color),
    ];
    Widget row({required bool numbers}) => Row(
      spacing: AppLayout.sectionGap,
      children: [
        for (final (label, value, align, position, tint) in columns)
          Expanded(
            child: Align(
              alignment: position,
              child: numbers
                  ? SensitiveText(
                      value,
                      fitWidth: true,
                      textAlign: align,
                      style: TextStyles.subtitle.copyWith(color: tint),
                    )
                  : Text(label, style: TextStyles.caption, textAlign: align),
            ),
          ),
      ],
    );
    return Padding(
      // 上方间距由 RecordList 或空状态容器提供。
      padding: const EdgeInsets.fromLTRB(4, 0, 4, AppLayout.sectionGap),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: AppLayout.listItemGap,
        children: [row(numbers: false), row(numbers: true)],
      ),
    );
  }
}
