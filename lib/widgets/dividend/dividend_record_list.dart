import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../../utils/currency_util.dart';
import '../common/app_borders.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';

/// 每股税后金额仅用于解释税后总额。右侧始终显示按股数与税率计算的税后总额，
/// 填写实际税后到账时在下方单独显示实收金额。
class DividendRecordList extends StatelessWidget {
  final List<DividendRecord> records;
  const DividendRecordList({super.key, required this.records});

  @override
  Widget build(BuildContext context) {
    final sorted = records.toList()..sort((a, b) => b.date.compareTo(a.date));
    final date = DateFormat.yMMMd(L10n.intlLocale);
    return SliverList.separated(
      itemCount: sorted.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppLayout.sectionGap),
      itemBuilder: (context, index) {
        final row = sorted[index];
        final amount = row.calculatedAfterTaxAmount;
        final received = row.receivedAmount;
        final net = amount / row.shares;
        final perShare = CurrencyUtil.formatMoney(net, row.currency, digits: 4);
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppLayout.cardRadius),
            border: Border.fromBorderSide(AppBorders.side()),
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final maxAmount = box.maxWidth * .45;
              Widget amountText(double value, Color color) => ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxAmount),
                child: SensitiveText(
                  CurrencyUtil.formatMoney(value, row.currency),
                  textAlign: TextAlign.end,
                  fitWidth: true,
                  style: TextStyles.body13Bold.copyWith(
                    height: 1.2,
                    color: color,
                  ),
                ),
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppLayout.sectionGap,
                children: [
                  Row(
                    spacing: AppLayout.sectionGap,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          date.format(row.date),
                          style: TextStyles.body13Grey,
                        ),
                      ),
                      amountText(amount, AppColors.textPrimary),
                    ],
                  ),
                  if (row.shares > 0 && net.isFinite)
                    SensitiveText(
                      '${CurrencyUtil.formatStockShares(row.shares)} × $perShare  ${L10n.t('dividendNetPerShare')}',
                      style: TextStyles.bodySmall,
                    ),
                  if (received != null)
                    Row(
                      spacing: AppLayout.sectionGap,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Text(
                            L10n.t('dividendReceivedAmount'),
                            style: TextStyles.caption.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                        amountText(received, AppColors.warningText),
                      ],
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}
