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
import '../../utils/dividend_groups.dart';
import '../dividend/dividend_accounts.dart';

Future<void> showHoldingDividendsSheet(
  BuildContext context, {
  required HoldingDividends dividends,
  required String currency,
}) {
  final rows = HoldingDividendGroup.from(dividends);
  String? expanded;
  Widget amounts(Map<String, DividendAmounts> values) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    spacing: AppLayout.listItemGap,
    children: [
      for (final entry in values.entries)
        _DividendAmount(
          currency: entry.key,
          displayCurrency: currency,
          amounts: entry.value,
        ),
    ],
  );
  String money(double value) => CurrencyUtil.formatMoney(value, currency);
  return showAppBottomSheet<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => DetailListSheet(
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
          final multi = row.accounts.length > 1;
          final key = row.stock.securityKey;
          final open = expanded == key;
          final summary = StockDetailRow(
            stock: row.stock,
            accountCount: multi ? row.accounts.length : null,
            trailing: amounts(row.amounts),
          );
          if (!multi) return summary;
          return Column(
            children: [
              Semantics(
                expanded: open,
                button: true,
                child: InkWell(
                  key: ValueKey('holding-dividends/$key'),
                  onTap: () => update(() => expanded = open ? null : key),
                  child: Row(
                    spacing: 4,
                    children: [
                      Expanded(child: summary),
                      Icon(
                        open
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        size: 18,
                        color: AppColors.accent,
                      ),
                    ],
                  ),
                ),
              ),
              if (open)
                DividendAccounts(
                  children: [
                    for (final account in row.accounts)
                      DividendAccountRow(
                        institutionId: account.stock.institutionId,
                        trailing: amounts(account.byCurrency),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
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
