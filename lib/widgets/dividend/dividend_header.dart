import '../common/app_press_motion.dart';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../l10n/l10n.dart';
import '../../models/calculator_models.dart';
import '../../utils/dividend_groups.dart';
import '../common/app_colors.dart';
import '../common/app_filter_dropdown.dart';
import '../common/app_ui.dart';
import 'dividend_filter_row.dart';

/// 默认只显示标题和股票数。点标题切换年份、市场或持仓范围。
class DividendHeader extends StatefulWidget {
  final GlobalDividendOverview overview;
  final int? year;
  final List<int> years;
  final String? market;
  final PositionScope scope;
  final void Function(int?, String?, PositionScope) onFilter;
  const DividendHeader({
    super.key,
    required this.overview,
    required this.year,
    required this.years,
    required this.market,
    required this.scope,
    required this.onFilter,
  });
  @override
  State<DividendHeader> createState() => _DividendHeaderState();
}

class _DividendHeaderState extends State<DividendHeader> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final year = widget.year;
    final format = DateFormat.y(L10n.intlLocale);
    final title = year == DateTime.now().year
        ? L10n.t('dividendThisYear')
        : year == null
        ? L10n.t('activityAllTime')
        : format.format(DateTime(year));
    final filters = [if (widget.scope != PositionScope.all) widget.scope.label];
    final count = widget.overview.items
        .map((i) => DividendGroup.keyOf(i.stock))
        .toSet()
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppLayout.listItemGap,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Semantics(
            expanded: expanded,
            button: true,
            child: appPressTile(
              effect: AppPress.choice,
              key: const ValueKey('dividend-filters'),
              onTap: () => setState(() => expanded = !expanded),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                alignment: AlignmentDirectional.centerStart,
                padding: const EdgeInsets.symmetric(
                  vertical: AppLayout.listItemGap,
                ),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      flex: 3,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  title,
                                  style: TextStyles.sectionTitle,
                                ),
                              ),
                              Icon(
                                expanded
                                    ? Icons.arrow_drop_up
                                    : Icons.arrow_drop_down,
                                color: AppColors.accent,
                                size: 20,
                              ),
                            ],
                          ),
                          if (!expanded && filters.isNotEmpty)
                            Text(
                              filters.join(' · '),
                              style: TextStyles.caption,
                            ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Text(
                          L10n.t('dividendStockCount')
                              .replaceAll('{n}', '$count'),
                          textAlign: TextAlign.end,
                          style: TextStyles.bodySmall,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (expanded) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AppFilterDropdown<int>(
              key: const ValueKey('dividend-year'),
              value: year,
              items: [
                DropdownMenuItem(child: Text(L10n.t('activityAllTime'))),
                for (final y in widget.years)
                  DropdownMenuItem(
                    value: y,
                    child: Text(format.format(DateTime(y))),
                  ),
              ],
              onChanged: (y) => widget.onFilter(y, widget.market, widget.scope),
            ),
          ),
          DividendFilterRow(
            filterMarket: widget.market,
            scope: widget.scope,
            onScopeChanged: (v) => widget.onFilter(year, widget.market, v),
            onFilterChanged: (v) => widget.onFilter(year, v, widget.scope),
          ),
        ],
      ],
    );
  }
}
