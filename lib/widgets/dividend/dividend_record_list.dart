import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../../utils/currency_util.dart';
import '../common/app_borders.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/detail_panel.dart';
import '../common/sensitive_text.dart';

/// 每股税后金额仅用于解释实收。右侧始终直接显示记录的税后总额。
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
        final amount = row.afterTaxAmount;
        final net = amount / row.shares;
        final perShare = CurrencyUtil.formatMoney(net, row.currency, digits: 4);
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppLayout.cardRadius),
            border: Border.fromBorderSide(AppBorders.side()),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppLayout.sectionGap,
            children: [
              DetailRow(
                date.format(row.date),
                CurrencyUtil.formatMoney(amount, row.currency),
                sensitive: true,
              ),
              if (row.shares > 0 && net.isFinite)
                SensitiveText(
                  '${CurrencyUtil.formatStockShares(row.shares)} × $perShare  ${L10n.t('dividendNetPerShare')}',
                  style: TextStyles.bodySmall,
                ),
              if (row.receivedAmount != null)
                Text(
                  L10n.t('dividendReceivedAmount'),
                  style: TextStyles.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
