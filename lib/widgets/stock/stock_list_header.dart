import '../../l10n/l10n.dart';
import '../common/app_tap_surface.dart';

import 'package:material_ui/material_ui.dart';

import '../common/app_colors.dart';
import '../../config/app_config.dart';
import '../common/app_ui.dart';
import '../common/sort_indicator.dart';
import '../../utils/market_util.dart';
import 'stock_columns.dart';
import 'stock_style.dart';

class StockListHeader extends StatelessWidget {
  final Widget? accountFilter;
  final String sortColumn;
  final bool sortAscending;
  final ValueChanged<String> onColumnTap;
  final String? filterMarket;
  final ValueChanged<String?> onMarketChanged;
  final VoidCallback? onHistory;
  final bool emptyPortfolio;
  final int stockCount;
  final Set<String> heldMarkets;

  const StockListHeader({
    super.key,
    this.accountFilter,
    required this.sortColumn,
    required this.sortAscending,
    required this.onColumnTap,
    required this.filterMarket,
    required this.onMarketChanged,
    this.onHistory,
    this.emptyPortfolio = false,
    this.stockCount = 0,
    this.heldMarkets = const {},
  });

  @override
  Widget build(BuildContext context) {
    final history = onHistory == null
        ? null
        : portfolioActionButton(
            key: const ValueKey('closed-positions'),
            tooltip: L10n.t('closedPositions'),
            icon: Icons.history,
            onPressed: onHistory!,
          );
    if (emptyPortfolio) {
      return EmptyAccountHeader(L10n.t('cryptoAll'), history: history);
    }
    final markets = <String?>{
      null,
      ...MarketUtil.holdingMarkets.where(heldMarkets.contains),
      ...heldMarkets,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (accountFilter != null) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Semantics(
              label: StockConfig.stockMarketTitle,
              child: accountFilter!,
            ),
          ),
          const SizedBox(height: AppLayout.portfolioControlGap),
        ],
        Padding(
          padding: EdgeInsetsDirectional.only(
            start: 16,
            end: onHistory == null ? 16 : AppLayout.portfolioActionInset,
          ),
          child: Row(
            spacing: AppLayout.sectionGap,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: AppLayout.sectionGap,
                    children: [
                      for (final market in markets)
                        FilterPill(
                          label: MarketUtil.marketLabel(
                            market ?? MarketUtil.searchAll,
                          ),
                          selected: filterMarket == market,
                          color: market == null
                              ? null
                              : StockStyle.marketColor(market),
                          onTap: () => onMarketChanged(market),
                        ),
                    ],
                  ),
                ),
              ),
              ?history,
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16 + 10.5),
          child: StockColumns(
            name: AppTapSurface(
              onTap: () => onColumnTap('name'),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.start,
                  children: [
                    Text(
                      StockConfig.homeStockHeader,
                      style: TextStyles.body13.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (stockCount > 0) ...[
                      const SizedBox(width: 4),
                      Text(
                        '($stockCount)',
                        style: TextStyles.body13.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                    SortIndicator(
                      isActive: sortColumn == 'name',
                      isAscending: sortAscending,
                    ),
                  ],
                ),
              ),
            ),
            holdings: AppTapSurface(
              onTap: () => onColumnTap('holdings'),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SortIndicator(
                      isActive: sortColumn == 'holdings',
                      isAscending: sortAscending,
                    ),
                    Text(
                      StockConfig.homeHoldingHeader,
                      style: TextStyles.body13.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
