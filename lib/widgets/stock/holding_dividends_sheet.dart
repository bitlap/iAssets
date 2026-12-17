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
import '../common/form_sheet.dart';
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
    builder: (context) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      child: AppFormSheet(
        title: StockConfig.assetTotalDividends,
        onClose: () => Navigator.pop(context),
        child: Padding(
          padding: AppFormSpacing.bodyPadding,
          child: LayoutBuilder(
            builder: (context, box) {
              // 横屏或大字体时随列表滚动合计和说明，避免挤掉股票行。
              final compact =
                  box.maxHeight <
                  320 * MediaQuery.textScalerOf(context).scale(14) / 14;
              final total = DetailPanel(
                children: [
                  DetailAmount(
                    "${L10n.t('incomeNetDividends')} · $currency",
                    money(dividends.total),
                    color: AppColors.warningText,
                  ),
                ],
              );
              final note = DetailNote(StockConfig.assetTotalDividendsHelp);
              final list = DetailPanel.list(
                child: ListView.separated(
                  shrinkWrap: true,
                  primary: false,
                  physics: compact
                      ? const NeverScrollableScrollPhysics()
                      : null,
                  padding: EdgeInsets.zero,
                  itemCount: rows.isEmpty ? 1 : rows.length,
                  separatorBuilder: (_, _) => const AppDivider(height: 1),
                  itemBuilder: (context, index) {
                    if (rows.isEmpty) {
                      return EmptyStateWidget(
                        icon: Icons.payments_outlined,
                        title: L10n.t('dividendOverviewEmpty'),
                      );
                    }
                    final row = rows[index];
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppFormSpacing.action,
                      ),
                      child: StockDetailRow(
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
                      ),
                    );
                  },
                ),
              );
              final body = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppLayout.sectionGap,
                children: [
                  total,
                  compact ? list : Flexible(child: list),
                  note,
                ],
              );
              return compact ? SingleChildScrollView(child: body) : body;
            },
          ),
        ),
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
