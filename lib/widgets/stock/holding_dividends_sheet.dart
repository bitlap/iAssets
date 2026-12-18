import 'package:flutter/material.dart';

import '../../config/stock_config.dart';
import '../../l10n/l10n.dart';
import '../../models/calculator_models.dart';
import '../../utils/currency_util.dart';
import '../common/action_sheet.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/detail_panel.dart';
import '../common/empty_state_widget.dart';
import '../common/detail_list_sheet.dart';
import '../common/sensitive_text.dart';
import 'stock_detail_row.dart';

Future<void> showHoldingDividendsSheet(
  BuildContext context, {
  required HoldingDividends dividends,
  required String currency,
}) {
  final rows = dividends.items.toList()
    ..sort((a, b) {
      if (a.amount.isFinite != b.amount.isFinite) {
        return a.amount.isFinite ? -1 : 1;
      }
      final byAmount = b.amount.compareTo(a.amount);
      return byAmount != 0
          ? byAmount
          : a.stock.symbol.compareTo(b.stock.symbol);
    });
  String money(double value) => CurrencyUtil.formatMoney(value, currency);
  return showAppBottomSheet<void>(
    context: context,
    builder: (context) => DetailListSheet(
      title: StockConfig.assetTotalDividends,
      header: rows.isEmpty
          ? null
          : DetailPanel(
              children: [
                DetailAmount(
                  L10n.t('incomeNetDividends'),
                  money(dividends.total),
                  color: AppColors.warningText,
                ),
              ],
            ),
      note: StockConfig.assetTotalDividendsHelp,
      empty: EmptyStateWidget(
        icon: Icons.payments_outlined,
        title: L10n.t('dividendOverviewEmpty'),
      ),
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final row = rows[index];
        return StockDetailRow(
          stock: row.stock,
          trailing: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: AppLayout.listItemGap,
            children: [
              for (final entry in row.byCurrency.entries)
                _DividendAmount(
                  currency: entry.key,
                  displayCurrency: currency,
                  amounts: entry.value,
                ),
            ],
          ),
        );
      },
    ),
  );
}

class _DividendAmount extends StatelessWidget {
  const _DividendAmount({
    required this.currency,
    required this.displayCurrency,
    required this.amounts,
  });

  final String currency;
  final String displayCurrency;
  final DividendAmounts amounts;

  @override
  Widget build(BuildContext context) {
    final converted = CurrencyUtil.formatMoney(
      amounts.converted,
      displayCurrency,
    );
    // 外层按界面方向对齐，金额内部的符号与数字始终从左向右排列。
    Widget line(String value, TextStyle style) => Directionality(
      textDirection: TextDirection.ltr,
      child: SensitiveText(
        value,
        fitWidth: true,
        textAlign: TextAlign.end,
        style: style,
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        line(
          CurrencyUtil.formatMoney(amounts.original, currency),
          TextStyles.subtitle.copyWith(color: AppColors.warningText),
        ),
        if (currency != displayCurrency)
          line(
            amounts.converted.isFinite ? '≈ $converted' : '—',
            TextStyles.caption,
          ),
      ],
    );
  }
}
