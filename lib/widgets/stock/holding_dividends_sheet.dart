import '../common/scroll_edges.dart';

import 'package:material_ui/material_ui.dart';

import '../../config/stock_config.dart';
import '../../l10n/l10n.dart';
import '../../models/calculator_models.dart';
import '../../utils/currency_util.dart';
import '../common/action_sheet.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/form_sheet.dart';
import '../common/sensitive_text.dart';
import '../records/record_empty_state.dart';
import '../records/record_list.dart';
import 'stock_detail_row.dart';
import 'holding_summary_row.dart';

/// 每笔持仓对应一个账户。只排序副本，保留账户内各派息币种的原币与折算值。
Future<void> showHoldingDividendsSheet(
  BuildContext context, {
  required HoldingDividends dividends,
  required String currency,
  required double marketValue,
  double closedDividends = 0,
  VoidCallback? onClosedHistory,
}) {
  final items = dividends.items.toList()
    ..sort((a, b) {
      final x = a.amount, y = b.amount;
      if (x.isFinite != y.isFinite) return x.isFinite ? -1 : 1;
      final order = y.compareTo(x);
      return order != 0
          ? order
          : a.stock.positionKey.compareTo(b.stock.positionKey);
    });
  final summary = Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      HoldingSummaryRow(
        first: (
          StockConfig.recordsDivLabel,
          CurrencyUtil.formatMoney(dividends.total, currency, compact: true),
        ),
        last: (
          L10n.t('holdingMarketYield'),
          _percent(dividends.marketYield(marketValue)),
        ),
        firstValueColor: AppColors.warningText,
        lastValueColor: AppColors.warningText,
      ),
      HoldingCumulativeRow(
        key: const ValueKey('cumulative-summary'),
        currency: currency,
        dividends: true,
        closed: closedDividends,
        cumulative: dividends.total + closedDividends,
        openHistory: onClosedHistory,
      ),
    ],
  );
  return showAppBottomSheet<void>(
    context: context,
    builder: (context) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      child: AppFormSheet(
        title: StockConfig.assetTotalDividends,
        onClose: () => Navigator.pop(context),
        child: items.isEmpty
            ? SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        12,
                        AppLayout.sectionGap,
                        12,
                        0,
                      ),
                      child: summary,
                    ),
                    RecordEmptyState(
                      icon: Icons.payments_outlined,
                      title: L10n.t('dividendOverviewEmpty'),
                    ),
                  ],
                ),
              ).withScrollEdges()
            : RecordList(
                itemCount: items.length + 1,
                note: StockConfig.assetTotalDividendsHelp,
                itemBuilder: (context, index) {
                  if (index == 0) return summary;
                  final item = items[index - 1];
                  return HoldingStockCard(
                    stock: item.stock,
                    trailing: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      spacing: AppLayout.listItemGap,
                      children: [
                        for (final entry in item.byCurrency.entries)
                          _DividendAmount(
                            currency: entry.key,
                            displayCurrency: currency,
                            amounts: entry.value,
                          ),
                        SensitiveText(
                          _percent(item.marketYield),
                          fitWidth: true,
                          textAlign: TextAlign.end,
                          style: TextStyles.caption.copyWith(
                            color: AppColors.warningText,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    ),
  );
}

String _percent(double value) =>
    value.isFinite ? '${CurrencyUtil.formatDecimal(value)}%' : '—';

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
      spacing: AppLayout.listItemGap,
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
