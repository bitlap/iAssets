import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../../utils/currency_util.dart';
import '../../utils/date_time_util.dart';
import '../common/action_sheet.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/detail_panel.dart';
import '../common/form_sheet.dart';
import '../stock/stock_entry_header.dart';

/// 已登记股息沿用派息详情的标题、股票标识和边框面板。
Future<void> showDividendRecordDetails(
  BuildContext context, {
  required StockModel stock,
  required DividendRecord record,
}) => showAppBottomSheet<void>(
  context: context,
  builder: (context) => DividendRecordSheet(stock: stock, record: record),
);

class DividendRecordSheet extends StatelessWidget {
  final StockModel stock;
  final DividendRecord record;
  const DividendRecordSheet({
    super.key,
    required this.stock,
    required this.record,
  });

  @override
  Widget build(BuildContext context) {
    final currency = record.currency;
    String money(double value) => CurrencyUtil.formatMoney(value, currency);
    final perShare = CurrencyUtil.moneyFromNumericText(
      CurrencyUtil.formatExactDecimal(record.amount, grouped: false),
      currency,
    );
    return AppFormSheet(
      title: L10n.t('analysisDetails'),
      onClose: () => Navigator.pop(context),
      child: AppSheetBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppLayout.sectionGap,
          children: [
            StockEntryHeader(stock: stock),
            DetailPanel(
              children: [
                DetailAmount(L10n.t('dividendAmountLabel'), perShare),
                const AppDivider(height: 1),
                DetailRow(
                  L10n.t('analysisPaymentDate'),
                  AppDateTime.date(record.date),
                ),
                DetailRow(
                  L10n.t('dividendEditSharesLabel'),
                  CurrencyUtil.formatQuantity(record.shares),
                  sensitive: true,
                ),
                DetailRow(
                  L10n.t('dividendTaxRateLabel'),
                  '${CurrencyUtil.formatExactDecimal(record.taxRate, asPercent: true)}%',
                ),
                DetailRow(
                  L10n.t('entryGrossDividend'),
                  money(record.totalAmount),
                  sensitive: true,
                  color: AppColors.accent,
                ),
                DetailRow(
                  L10n.t(
                    record.receivedAmount != null
                        ? 'dividendReceivedAmount'
                        : 'analysisAfterTaxReceived',
                  ),
                  money(record.afterTaxAmount),
                  sensitive: true,
                  color: AppColors.warningText,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
