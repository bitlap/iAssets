import 'package:material_ui/material_ui.dart';

import '../../config/stock_config.dart';
import '../../l10n/l10n.dart';
import '../../models/calculator_models.dart';
import '../../utils/currency_util.dart';
import '../../utils/profit_util.dart';
import '../common/action_sheet.dart';
import '../common/app_ui.dart';
import '../common/form_sheet.dart';
import '../common/sensitive_text.dart';
import '../common/sheet_mode_swipe.dart';
import '../records/record_empty_state.dart';
import '../records/record_list.dart';
import 'stock_detail_row.dart';
import 'holding_summary_row.dart';

Future<void> showHoldingProfitSheet(
  BuildContext context, {
  required String currency,
  double closedProfit = 0,
  double closedWithDividends = 0,
  VoidCallback? onClosedHistory,
  required List<HoldingProfitItem> positions,
  required HoldingProfit total,
  required bool included,
  required ValueChanged<bool> onChanged,
}) {
  return showAppBottomSheet<void>(
    context: context,
    builder: (_) => _HoldingProfitSheet(
      currency: currency,
      closedProfit: closedProfit,
      closedWithDividends: closedWithDividends,
      onClosedHistory: onClosedHistory,
      positions: positions,
      total: total,
      included: included,
      onChanged: onChanged,
    ),
  );
}

enum _Mode { included, excluded }

class _HoldingProfitSheet extends StatefulWidget {
  const _HoldingProfitSheet({
    required this.currency,
    required this.closedProfit,
    required this.closedWithDividends,
    required this.onClosedHistory,
    required this.positions,
    required this.total,
    required this.included,
    required this.onChanged,
  });
  final String currency;
  final double closedProfit, closedWithDividends;
  final VoidCallback? onClosedHistory;
  final List<HoldingProfitItem> positions;
  final HoldingProfit total;
  final bool included;
  final ValueChanged<bool> onChanged;
  @override
  State<_HoldingProfitSheet> createState() => _HoldingProfitSheetState();
}

class _HoldingProfitSheetState extends State<_HoldingProfitSheet>
    with SheetModeSwipe<_HoldingProfitSheet, _Mode> {
  @override
  List<_Mode> get modes => _Mode.values;
  @override
  late _Mode selectedMode = widget.included ? _Mode.included : _Mode.excluded;
  bool get included => selectedMode == _Mode.included;
  @override
  String get modeKeyPrefix => 'holding-profit';
  @override
  String modeLabel(_Mode mode) => L10n.t(
    mode == _Mode.included ? 'profitWithDividends' : 'profitWithoutDividends',
  );
  @override
  void changeMode(_Mode mode) {
    setState(() => selectedMode = mode);
    widget.onChanged(included);
  }

  Widget _values(HoldingProfit values, bool included) {
    final amount = values.amount(included);
    final color = ProfitUtil.colorOf(amount);
    Widget line(String text, TextStyle style) => Directionality(
      textDirection: TextDirection.ltr,
      child: SensitiveText(
        text,
        fitWidth: true,
        textAlign: TextAlign.end,
        style: style.copyWith(color: color),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: AppLayout.listItemGap,
      children: [
        line(
          CurrencyUtil.formatMoney(
            amount,
            widget.currency,
            showPositiveSign: true,
          ),
          TextStyles.subtitle,
        ),
        line(ProfitUtil.percent(values.percent(included)), TextStyles.caption),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return withModeSwipe(
      AppFormSheet(
        title: StockConfig.assetTotalProfit,
        onClose: () => Navigator.pop(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                12,
                AppFormSpacing.action,
                12,
                0,
              ),
              child: modeTabs(),
            ),
            Flexible(child: modePages(_pageFor)),
          ],
        ),
      ),
    );
  }

  Widget _cumulativeSummary(bool included) {
    final cumulative =
        widget.total.amount(included) +
        (included ? widget.closedWithDividends : widget.closedProfit);
    return HoldingCumulativeRow(
      key: const ValueKey('cumulative-summary'),
      currency: widget.currency,
      closed: widget.closedProfit,
      cumulative: cumulative,
      openHistory: widget.onClosedHistory,
    );
  }

  Widget _pageFor(_Mode mode) {
    final included = mode == _Mode.included;
    final positions = widget.positions.toList()
      ..sort((a, b) {
        final x = a.values.amount(included), y = b.values.amount(included);
        if (x.isFinite != y.isFinite) return x.isFinite ? -1 : 1;
        final order = y.compareTo(x);
        return order != 0
            ? order
            : a.stock.positionKey.compareTo(b.stock.positionKey);
      });
    return RecordList(
      itemCount: positions.isEmpty ? 3 : positions.length + 2,
      note: L10n.t('holdingProfitScope'),
      itemBuilder: (context, index) {
        if (index == 0) {
          final amount = widget.total.amount(included);
          return HoldingSummaryRow(
            first: (
              StockConfig.homeProfitHeader,
              CurrencyUtil.formatMoney(
                amount,
                widget.currency,
                compact: true,
                showPositiveSign: true,
              ),
            ),
            last: (
              L10n.t('holdingProfitRate'),
              ProfitUtil.percent(widget.total.percent(included)),
            ),
            firstValueColor: ProfitUtil.colorOf(amount),
            lastValueColor: ProfitUtil.colorOf(amount),
          );
        }
        if (index == 1) return _cumulativeSummary(included);
        if (positions.isEmpty) {
          return RecordEmptyState(
            icon: Icons.trending_up,
            title: L10n.t('homeEmptyTitle'),
          );
        }
        final item = positions[index - 2];
        return HoldingStockCard(
          stock: item.stock,
          trailing: _values(item.values, included),
        );
      },
    );
  }
}
