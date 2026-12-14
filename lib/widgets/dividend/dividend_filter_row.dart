import 'package:flutter/material.dart';
import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../../utils/market_util.dart';
import '../common/app_filter_dropdown.dart';
import '../common/app_ui.dart';

enum PositionScope {
  all('marketAll'),
  held('heldScope'),
  closed('closedScope');

  final String key;
  const PositionScope(this.key);
  String get label => L10n.t(key);
  bool includes(StockModel stock) =>
      this == all || (this == held) == (stock.shares > 0);
}

/// 年度统计和股息记录共用。没有平仓记录时，年份或市场筛选占满整行。
class DividendScopeRow extends StatelessWidget {
  final Widget primary;
  final PositionScope scope;
  final ValueChanged<PositionScope>? onScopeChanged;

  const DividendScopeRow({
    super.key,
    required this.primary,
    required this.scope,
    required this.onScopeChanged,
  });

  @override
  Widget build(BuildContext context) => Row(
    spacing: AppLayout.sectionGap,
    children: [
      Expanded(child: primary),
      if (onScopeChanged case final change?)
        Expanded(
          child: AppFilterDropdown<PositionScope>(
            value: scope,
            items: [
              for (final item in PositionScope.values)
                DropdownMenuItem(value: item, child: Text(item.label)),
            ],
            onChanged: (value) => change(value ?? PositionScope.all),
          ),
        ),
    ],
  );
}

/// 股息记录的市场、持仓状态和排序。
class DividendFilterRow extends StatelessWidget {
  final String? filterMarket;
  final PositionScope scope;
  final ValueChanged<PositionScope>? onScopeChanged;
  final String sortKey;
  final bool sortAscending;
  final bool showYields;
  final ValueChanged<String?> onFilterChanged;
  final ValueChanged<String> onSortChanged;

  const DividendFilterRow({
    super.key,
    required this.filterMarket,
    this.scope = PositionScope.all,
    this.onScopeChanged,
    required this.sortKey,
    required this.sortAscending,
    this.showYields = true,
    required this.onFilterChanged,
    required this.onSortChanged,
  });

  @override
  Widget build(BuildContext context) {
    final options = [
      if (showYields) ('marketYield', StockConfig.dividendSortYield),
      if (showYields) ('costYield', StockConfig.dividendSortCostYield),
      ('totalAmount', StockConfig.dividendSortAmount),
      ('latestDate', StockConfig.dividendSortDate),
      ('name', StockConfig.dividendSortName),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DividendScopeRow(
            primary: AppFilterDropdown<String>(
              value: filterMarket,
              items: [
                DropdownMenuItem(child: Text(StockConfig.dividendAllMarkets)),
                for (final market in MarketUtil.holdingMarkets)
                  DropdownMenuItem(
                    value: market,
                    child: Text(MarketUtil.marketLabel(market)),
                  ),
              ],
              onChanged: onFilterChanged,
            ),
            scope: scope,
            onScopeChanged: onScopeChanged,
          ),
          const SizedBox(height: AppLayout.sectionGap),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: List.generate(options.length, (i) {
                final selected = sortKey == options[i].$1;
                final icon = selected
                    ? (sortAscending
                          ? Icons.arrow_upward
                          : Icons.arrow_downward)
                    : null;
                return Padding(
                  padding: EdgeInsetsDirectional.only(
                    end: i < options.length - 1 ? 8 : 0,
                  ),
                  child: FilterPill(
                    label: options[i].$2,
                    selected: selected,
                    onTap: () => onSortChanged(options[i].$1),
                    trailingIcon: icon,
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }
}
