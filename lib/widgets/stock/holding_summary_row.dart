import '../../l10n/l10n.dart';
import '../../utils/currency_util.dart';
import '../../utils/profit_util.dart';
import '../common/app_tap_surface.dart';

import 'package:material_ui/material_ui.dart';

import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';

/// 交易记录、持仓盈亏与持仓股息共用。标题与数值分行布局，长译文换行时各列数字仍对齐。
class HoldingSummaryRow extends StatelessWidget {
  const HoldingSummaryRow({
    super.key,
    required this.first,
    this.middle,
    required this.last,
    this.highlight,
    this.firstValueColor,
    this.middleValueColor,
    this.lastValueColor,
  });

  final (String, String) first, last;
  final (String, String)? middle;
  final Color? highlight, firstValueColor, middleValueColor, lastValueColor;

  @override
  Widget build(BuildContext context) {
    final color = highlight ?? AppColors.textPrimary;
    final columns = [
      (
        first.$1,
        first.$2,
        TextAlign.start,
        AlignmentDirectional.centerStart,
        firstValueColor ?? AppColors.textPrimary,
      ),
      if (middle case final center?)
        (
          center.$1,
          center.$2,
          TextAlign.center,
          AlignmentDirectional.center,
          middleValueColor ?? color,
        ),
      (
        last.$1,
        last.$2,
        TextAlign.end,
        AlignmentDirectional.centerEnd,
        lastValueColor ?? color,
      ),
    ];
    Widget row({required bool numbers}) => Row(
      spacing: AppLayout.sectionGap,
      children: [
        for (final (label, value, align, position, tint) in columns)
          Expanded(
            child: Align(
              alignment: position,
              child: numbers
                  ? SensitiveText(
                      value,
                      fitWidth: true,
                      textAlign: align,
                      style: TextStyles.subtitle.copyWith(color: tint),
                    )
                  : Text(label, style: TextStyles.caption, textAlign: align),
            ),
          ),
      ],
    );
    return Padding(
      // 上方间距由 RecordList 或空状态容器提供。
      padding: const EdgeInsets.fromLTRB(4, 0, 4, AppLayout.sectionGap),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: AppLayout.listItemGap,
        children: [row(numbers: false), row(numbers: true)],
      ),
    );
  }
}

/// Both sheets keep the archive link and the total aligned with the upper row.
class HoldingCumulativeRow extends StatelessWidget {
  const HoldingCumulativeRow({
    super.key,
    required this.currency,
    required this.closed,
    required this.cumulative,
    this.openHistory,
    this.dividends = false,
  });
  final String currency;
  final double closed, cumulative;
  final VoidCallback? openHistory;
  final bool dividends;

  @override
  Widget build(BuildContext context) {
    final openHistory = this.openHistory;
    Widget metric(String key, double value, {bool history = false}) {
      final link = history && openHistory != null;
      final label = Text(
        L10n.t(key),
        style: TextStyles.caption,
        textAlign: history ? TextAlign.start : TextAlign.end,
      );
      final content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: history
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.end,
        spacing: AppLayout.listItemGap,
        children: [
          if (link)
            Row(
              children: [
                Flexible(child: label),
                Icon(
                  Icons.chevron_right,
                  size: 15,
                  color: AppColors.textSecondary,
                ),
              ],
            )
          else
            label,
          SensitiveText(
            CurrencyUtil.formatMoney(
              value,
              currency,
              showPositiveSign: !dividends,
            ),
            fitWidth: true,
            textAlign: history ? TextAlign.start : TextAlign.end,
            style: TextStyles.subtitle.copyWith(
              color: value.isFinite
                  ? (dividends
                        ? AppColors.warningText
                        : ProfitUtil.colorOf(value))
                  : AppColors.textSecondary,
            ),
          ),
        ],
      );
      return Expanded(
        child: link
            ? AppTapSurface(
                onTap: () {
                  Navigator.pop(context);
                  openHistory();
                },
                child: Align(
                  alignment: AlignmentDirectional.bottomStart,
                  heightFactor: 1,
                  child: content,
                ),
              )
            : content,
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, AppLayout.sectionGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const HoldingSummaryDivider(),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: AppLayout.sectionGap,
            children: [
              metric(
                dividends ? 'closedDividends' : 'closedCumulative',
                closed,
                history: true,
              ),
              metric(
                dividends ? 'cumulativeDividends' : 'profitCumulative',
                cumulative,
              ),
            ],
          ),
          if (!dividends && !cumulative.isFinite)
            Padding(
              padding: const EdgeInsets.only(top: AppLayout.listItemGap),
              child: Text(
                L10n.t('profitIncomplete'),
                style: TextStyles.caption,
              ),
            ),
        ],
      ),
    );
  }
}

class HoldingSummaryDivider extends StatelessWidget {
  const HoldingSummaryDivider({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppLayout.listItemGap),
    child: Divider(
      height: 1,
      thickness: .5,
      color: AppColors.separator.withValues(alpha: .55),
    ),
  );
}
