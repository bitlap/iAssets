import '../../l10n/l10n.dart';
import '../common/portfolio_section_heading.dart';
import '../common/app_tap_surface.dart';
import 'package:flutter/material.dart';
import '../common/app_colors.dart';
import '../../config/app_config.dart';
import '../common/app_ui.dart';
import '../common/sort_indicator.dart';
import '../../utils/market_util.dart';
import 'stock_columns.dart';
import 'stock_style.dart';

class StockListHeader extends StatelessWidget {
  final String sortColumn;
  final bool sortAscending;
  final ValueChanged<String> onColumnTap;
  final String? filterMarket;
  final ValueChanged<String?> onMarketChanged;
  final VoidCallback? onHistory;
  final int stockCount;

  const StockListHeader({
    super.key,
    required this.sortColumn,
    required this.sortAscending,
    required this.onColumnTap,
    required this.filterMarket,
    required this.onMarketChanged,
    this.onHistory,
    this.stockCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final markets = <String?>[null, ...MarketUtil.holdingMarkets];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PortfolioSectionHeading(
            action: onHistory == null
                ? null
                : LayoutBuilder(
                    builder: (context, size) {
                      final label = L10n.t('closedPositions');
                      final style = TextStyles.sectionTitle.copyWith(
                        color: AppColors.accent,
                      );
                      final text = TextPainter(
                        text: TextSpan(text: label, style: style),
                        textScaler: MediaQuery.textScalerOf(context),
                        textDirection: Directionality.of(context),
                      )..layout();
                      final compact = text.width + 26 > size.maxWidth;
                      text.dispose();
                      return Tooltip(
                        message: label,
                        child: TextButton(
                          key: const ValueKey('closed-positions'),
                          style: TextButton.styleFrom(
                            alignment: AlignmentDirectional.centerEnd,
                            foregroundColor: AppColors.accent,
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(44, 0),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: onHistory,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 6,
                            children: [
                              const Icon(Icons.history, size: 18),
                              if (!compact)
                                Flexible(child: Text(label, style: style)),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
            title: Text(
              StockConfig.stockMarketTitle,
              style: TextStyles.sectionTitle,
            ),
          ),
          const SizedBox(height: AppLayout.sectionGap),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < markets.length; i++)
                  Padding(
                    padding: EdgeInsetsDirectional.only(
                      end: i < markets.length - 1 ? 8 : 0,
                    ),
                    child: FilterPill(
                      label: MarketUtil.marketLabel(
                        markets[i] ?? MarketUtil.searchAll,
                      ),
                      selected: filterMarket == markets[i],
                      color: markets[i] == null
                          ? null
                          : StockStyle.marketColor(markets[i]),
                      onTap: () => onMarketChanged(markets[i]),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppLayout.sectionGap),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10.5),
            child: StockColumns(
              name: AppTapSurface(
                minimumSize: const Size(44, 0),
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
                      if (stockCount > 0)
                        Text(
                          '($stockCount)',
                          style: TextStyles.body13.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      SortIndicator(
                        isActive: sortColumn == 'name',
                        isAscending: sortAscending,
                      ),
                    ],
                  ),
                ),
              ),
              holdings: AppTapSurface(
                minimumSize: const Size(44, 0),
                onTap: () => onColumnTap('holdings'),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        StockConfig.homeHoldingHeader,
                        style: TextStyles.subtitleRegular.copyWith(
                          fontWeight: FontWeight.bold,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      SortIndicator(
                        isActive: sortColumn == 'holdings',
                        isAscending: sortAscending,
                      ),
                    ],
                  ),
                ),
              ),
              profit: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: AppTapSurface(
                  minimumSize: const Size(44, 0),
                  onTap: () => onColumnTap('profit'),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SortIndicator(
                        isActive: sortColumn == 'profit',
                        isAscending: sortAscending,
                      ),
                      Text(
                        StockConfig.homeProfitHeader,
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
      ),
    );
  }
}
