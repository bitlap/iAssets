import '../../utils/date_time_util.dart';
import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../common/app_colors.dart';
import '../../config/app_config.dart';
import '../../utils/currency_util.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';
import '../common/empty_state_widget.dart';

/// 展开的股息记录列表
class DividendRecordList extends StatelessWidget {
  final List<DividendRecord> records;
  final String currency;

  const DividendRecordList({
    super.key,
    required this.records,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    if (records.isEmpty) {
      return EmptyStateWidget(
        icon: Icons.attach_money,
        title: StockConfig.recordsEmptyDiv,
        subtitle: StockConfig.recordsEmptyDivHint,
      );
    }
    final sorted = List<DividendRecord>.from(records)
      ..sort((a, b) => b.date.compareTo(a.date));
    return Column(
      children: [
        const AppDivider(height: 0.5),
        const SizedBox(height: 4),
        ...sorted.map(
          (r) => _DividendRecordItem(record: r, currency: currency),
        ),
      ],
    );
  }
}

/// 单条股息记录
class _DividendRecordItem extends StatelessWidget {
  final DividendRecord record;
  final String currency;

  const _DividendRecordItem({required this.record, required this.currency});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 3,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(top: 6),
                  decoration: BoxDecoration(
                    color: AppColors.warning,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppDateTime.date(record.date),
                        style: TextStyles.valueSmall,
                      ),
                      const SizedBox(height: 2),
                      SensitiveText(
                        record.receivedAmount != null
                            ? L10n.t('dividendReceivedAmount')
                            : '${CurrencyUtil.formatRate(record.shares)}${StockConfig.recordsTimesSign}${CurrencyUtil.formatPrice(record.amount)}${StockConfig.recordsTimesSign}${1 - record.taxRate}',
                        style: TextStyles.caption,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppLayout.sectionGap),
          Expanded(
            flex: 2,
            child: SensitiveText(
              '${CurrencyUtil.formatMoney(record.afterTaxAmount, record.currency, compact: true)} ${record.currency}',
              textAlign: TextAlign.end,
              fitWidth: true,
              style: TextStyles.whiteBold12.copyWith(color: AppColors.warning),
            ),
          ),
        ],
      ),
    );
  }
}
