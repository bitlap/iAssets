import 'analysis_amount.dart';

import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../utils/currency_util.dart';
import '../../utils/monthly_stock_income.dart';
import '../../utils/profit_util.dart';
import '../common/app_borders.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';
import '../stock/stock_card_identity.dart';
import '../stock/trading_account.dart';

class StockIncomeDetails extends StatelessWidget {
  const StockIncomeDetails({
    super.key,
    required this.months,
    this.showSectionTitle = true,
    required this.currency,
  });
  final List<StockMonth> months;
  final bool showSectionTitle;

  static Widget cutoff(DateTime day) => Text(
    L10n.t('incomeThrough')
        .replaceAll('{date}', DateFormat.yMMMd(L10n.intlLocale).format(day)),
    textAlign: TextAlign.end,
    style: TextStyles.caption,
  );
  final String currency;

  @override
  Widget build(BuildContext context) {
    final missing = months.where((m) => m.accounts == null);
    final groups = stockIncomeGroups(months);
    final date = DateFormat.yMMMd(L10n.intlLocale);
    return Column(
      key: const ValueKey('annual-stock-months'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppLayout.listItemGap,
      children: [
        if (showSectionTitle)
          Padding(
            padding: const EdgeInsets.only(bottom: AppLayout.listItemGap),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(L10n.t('incomeStock'), style: TextStyles.body13Bold),
                cutoff(months.first.through),
              ],
            ),
          ),
        for (final group in groups)
          _SecurityResult(
            key: ValueKey(group.stock.securityKey),
            group: group,
            currency: currency,
          ),
        if (missing.isNotEmpty) ...[
          Text(L10n.t('stockBreakdownMissing'), style: TextStyles.caption),
          for (final month in missing)
            Row(
              children: [
                Expanded(
                  child: Text(
                    date.format(month.through),
                    style: TextStyles.body13Grey,
                  ),
                ),
                Flexible(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: _amount(month.amount, currency),
                  ),
                ),
              ],
            ),
        ],
      ],
    );
  }
}

Widget _amount(double value, String currency) => SensitiveText(
  CurrencyUtil.formatMoney(
    visibleAmount(value),
    currency,
    showPositiveSign: true,
  ),
  fitWidth: true,
  textAlign: TextAlign.end,
  style: TextStyles.subtitle.copyWith(
    color: ProfitUtil.colorOf(visibleAmount(value)),
  ),
);

class _SecurityResult extends StatefulWidget {
  const _SecurityResult({
    super.key,
    required this.group,
    required this.currency,
  });
  final StockIncomeGroup group;
  final String currency;
  @override
  State<_SecurityResult> createState() => _SecurityResultState();
}

class _SecurityResultState extends State<_SecurityResult> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final group = widget.group;
    final radius = BorderRadius.circular(AppLayout.cardRadius);
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: radius,
        border: Border.fromBorderSide(AppBorders.side()),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            expanded: expanded,
            child: InkWell(
              key: ValueKey('stock-income-toggle-${group.stock.securityKey}'),
              borderRadius: radius,
              onTap: () => setState(() => expanded = !expanded),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final identity = StockCardIdentity(
                            stock: group.stock,
                            subtitle: StockCardIdentity.symbolAndMarket(
                              group.stock,
                            ),
                          );
                          final amount = _amount(group.total, widget.currency);
                          return box.maxWidth <
                                  MediaQuery.textScalerOf(context).scale(240)
                              ? Column(
                                  spacing: 4,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [identity, amount],
                                )
                              : Row(
                                  spacing: 8,
                                  children: [
                                    Expanded(flex: 5, child: identity),
                                    Flexible(
                                      flex: 4,
                                      child: Align(
                                        alignment:
                                            AlignmentDirectional.centerEnd,
                                        child: amount,
                                      ),
                                    ),
                                  ],
                                );
                        },
                      ),
                    ),
                    Icon(
                      expanded ? Icons.expand_less : Icons.expand_more,
                      color: AppColors.textSecondary,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                spacing: AppLayout.sectionGap,
                children: [
                  const AppDivider(height: 1),
                  for (final entry in group.accounts.entries)
                    Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: TradingAccountLabel(
                            entry.key,
                            size: 17,
                            style: TextStyles.body13Bold,
                          ),
                        ),
                        Flexible(
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: _amount(entry.value, widget.currency),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
