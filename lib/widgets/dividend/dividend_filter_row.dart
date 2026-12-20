import 'package:material_ui/material_ui.dart';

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

/// 年度统计和股息记录共用。持仓状态始终与年份或市场并排显示。
class DividendScopeRow extends StatelessWidget {
  final Widget primary;
  final PositionScope scope;
  final ValueChanged<PositionScope> onScopeChanged;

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
      Expanded(
        child: AppFilterDropdown<PositionScope>(
          value: scope,
          items: [
            for (final item in PositionScope.values)
              DropdownMenuItem(value: item, child: Text(item.label)),
          ],
          onChanged: (value) => onScopeChanged(value ?? PositionScope.all),
        ),
      ),
    ],
  );
}

/// 市场和持仓状态同时限定汇总与列表。
class DividendFilterRow extends StatelessWidget {
  final String? filterMarket;
  final PositionScope scope;
  final ValueChanged<PositionScope> onScopeChanged;
  final ValueChanged<String?> onFilterChanged;

  const DividendFilterRow({
    super.key,
    required this.filterMarket,
    this.scope = PositionScope.all,
    required this.onScopeChanged,
    required this.onFilterChanged,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: DividendScopeRow(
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
  );
}
