import 'package:material_ui/material_ui.dart';

import '../../config/stock_config.dart';
import '../../l10n/l10n.dart';
import '../../models/calculator_models.dart';
import '../../utils/currency_util.dart';
import '../common/action_sheet.dart';
import '../common/app_borders.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/form_sheet.dart';
import '../common/sensitive_text.dart';
import '../records/record_empty_state.dart';
import '../records/record_list.dart';
import 'stock_detail_row.dart';
import '../../utils/dividend_groups.dart';

/// 持仓股息弹窗只汇总，不再按账户拆分：同一只股票各账户的原币与折算值
/// 直接相加，行内不再列出账户名或提供展开入口。
Future<void> showHoldingDividendsSheet(
  BuildContext context, {
  required HoldingDividends dividends,
  required String currency,
}) {
  final groups = HoldingDividendGroup.from(dividends);
  Widget amounts(HoldingDividendGroup group) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    spacing: AppLayout.listItemGap,
    children: [
      for (final entry in group.amounts.entries)
        _DividendAmount(
          currency: entry.key,
          displayCurrency: currency,
          amounts: entry.value,
        ),
    ],
  );
  return showAppBottomSheet<void>(
    context: context,
    builder: (context) => _HoldingDividendsSheet(
      groups: groups,
      currency: currency,
      amounts: amounts,
    ),
  );
}

class _HoldingDividendsSheet extends StatelessWidget {
  const _HoldingDividendsSheet({
    required this.groups,
    required this.currency,
    required this.amounts,
  });

  final List<HoldingDividendGroup> groups;
  final String currency;
  final Widget Function(HoldingDividendGroup) amounts;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * .85,
    ),
    child: AppFormSheet(
      title: StockConfig.assetTotalDividends,
      onClose: () => Navigator.pop(context),
      child: groups.isEmpty
          ? RecordEmptyState(
              icon: Icons.payments_outlined,
              title: L10n.t('dividendOverviewEmpty'),
            )
          : RecordList(
              itemCount: groups.length,
              note: StockConfig.assetTotalDividendsHelp,
              itemBuilder: (context, index) => _HoldingDividendCard(
                group: groups[index],
                amounts: amounts(groups[index]),
              ),
            ),
    ),
  );
}

/// 与交易记录、股息记录弹窗共用卡片外观、列表留白和跟随列表的说明。
class _HoldingDividendCard extends StatelessWidget {
  const _HoldingDividendCard({required this.group, required this.amounts});

  final HoldingDividendGroup group;
  final Widget amounts;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: AppLayout.listItemGap),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppLayout.cardRadius),
      border: Border.all(color: AppColors.border, width: AppBorders.width),
    ),
    child: StockDetailRow(stock: group.stock, trailing: amounts),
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
