import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../../utils/currency_util.dart';
import '../common/app_borders.dart';
import '../stock/trading_account.dart';
import '../../utils/dividend_groups.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';

/// 每股税后金额仅用于解释实收。右侧始终直接显示记录的税后总额。
class DividendRecordList extends StatelessWidget {
  final List<DividendRecord> records;
  final Map<DividendRecord, DividendAccount>? origins;
  const DividendRecordList({super.key, required this.records, this.origins});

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
              if (origins?[row] case final account?)
                Row(
                  spacing: 6,
                  children: [
                    Expanded(
                      child: TradingAccountLabel(
                        account.$1,
                        size: 16,
                        style: TextStyles.caption,
                      ),
                    ),
                    if (!account.$2)
                      Flexible(
                        child: Text(
                          L10n.t('closedScope'),
                          style: TextStyles.caption,
                        ),
                      ),
                  ],
                ),
              LayoutBuilder(
                builder: (context, box) => Row(
                  spacing: AppLayout.sectionGap,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: AppLayout.sectionGap,
                        children: [
                          Text(
                            date.format(row.date),
                            style: TextStyles.body13Grey,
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
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * .45),
                      child: SensitiveText(
                        CurrencyUtil.formatMoney(amount, row.currency),
                        textAlign: TextAlign.end,
                        fitWidth: true,
                        style: TextStyles.body13Bold.copyWith(height: 1.2),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
