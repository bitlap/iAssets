import 'package:flutter/material.dart';
import '../../config/app_config.dart';
import '../../utils/market_util.dart';
import '../common/app_ui.dart';
import '../stock/stock_style.dart';

/// 全局股息页筛选 + 排序行
class DividendFilterRow extends StatelessWidget {
  final String? filterMarket;
  final String sortKey;
  final bool sortAscending;
  final bool showYields;
  final ValueChanged<String?> onFilterChanged;
  final ValueChanged<String> onSortChanged;

  const DividendFilterRow({
    super.key,
    required this.filterMarket,
    required this.sortKey,
    required this.sortAscending,
    this.showYields = true,
    required this.onFilterChanged,
    required this.onSortChanged,
  });

  @override
  Widget build(BuildContext context) {
    final markets = <String?>[null, ...MarketUtil.holdingMarkets];
    final marketLabels = [
      for (final market in markets)
        market == null
            ? StockConfig.dividendAllMarkets
            : MarketUtil.marketLabel(market),
    ];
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
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: List.generate(marketLabels.length, (i) {
                final selected = filterMarket == markets[i];
                return Padding(
                  padding: EdgeInsetsDirectional.only(
                    end: i < marketLabels.length - 1 ? 8 : 0,
                  ),
                  child: FilterPill(
                    label: marketLabels[i],
                    selected: selected,
                    onTap: () => onFilterChanged(markets[i]),
                    color: markets[i] != null
                        ? StockStyle.marketColor(markets[i])
                        : null,
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 8),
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
