import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../models/dividend_announcement.dart';
import '../../services/privacy_service.dart';
import '../../utils/currency_util.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';

/// 详情只做对照。校正时点按填入草稿，保存仍由表单统一处理。
class DividendAmountComparison extends StatelessWidget {
  final List<DividendComponent> components;
  final bool showSourceLabel;
  final DividendComponent? selected;
  final ValueChanged<DividendComponent>? onSelect;
  const DividendAmountComparison({
    super.key,
    required this.components,
    this.showSourceLabel = false,
    this.selected,
    this.onSelect,
  });

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: PrivacyService.instance.hideAmounts,
    builder: (context, hidden, _) {
      final editable = onSelect != null && !hidden;
      final mixed = components.map((c) => c.currency).toSet().length > 1;
      String display(DividendComponent c) {
        if (hidden) return '••••';
        final digits = CurrencyUtil.formatExactDecimal(
          c.amount,
          grouped: false,
        );
        // 不同币种可能共用同一个货币符号，选择时须能明确区分。
        if (mixed) {
          return '${c.currency} ${CurrencyUtil.localizeNumericText(digits, grouped: true)}';
        }
        return CurrencyUtil.moneyFromNumericText(digits, c.currency);
      }

      final style = SensitiveText.numberStyle(TextStyles.sectionTitle);
      final warning = AppColors.warningText;
      final border = BorderRadius.circular(10);
      Widget amount(DividendComponent c) {
        final chosen = editable && selected == c;
        final label = Text(
          display(c),
          textAlign: TextAlign.center,
          style: style.copyWith(
            color: chosen ? AppColors.accent : AppColors.textPrimary,
          ),
        );
        if (!editable) return label;
        return Semantics(
          button: true,
          selected: chosen,
          child: Material(
            shape: RoundedRectangleBorder(
              borderRadius: border,
              side: BorderSide(
                color: chosen ? AppColors.accent : AppColors.controlBorder,
              ),
            ),
            color: chosen
                ? AppColors.accent.withValues(alpha: .10)
                : AppColors.surface,
            child: InkWell(
              borderRadius: border,
              onTap: () => onSelect!(c),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 4,
                    children: [
                      if (chosen)
                        Icon(
                          Icons.check_rounded,
                          size: 16,
                          color: AppColors.accent,
                        ),
                      Flexible(child: label),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppLayout.sectionGap,
        children: [
          Wrap(
            spacing: AppLayout.sectionGap,
            runSpacing: AppLayout.listItemGap,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                L10n.t(
                  showSourceLabel
                      ? 'analysisSourceAmount'
                      : 'dividendAmountLabel',
                ),
                style: TextStyles.body13Grey,
              ),
              if (editable)
                Text(L10n.t('analysisTapToFill'), style: TextStyles.bodySmall)
              else if (!showSourceLabel)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 4,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 14,
                          color: warning,
                        ),
                        Flexible(
                          child: Text(
                            L10n.t('analysisAmountReview'),
                            style: TextStyles.filterLabel.copyWith(
                              color: warning,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          Container(
            decoration: editable
                ? null
                : BoxDecoration(
                    color: AppColors.textPrimary.withValues(
                      alpha: AppColors.isDark ? .07 : .04,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
            padding: editable
                ? null
                : const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: LayoutBuilder(
              builder: (context, box) {
                // 按完整金额和选中勾预留宽度，点击切换时不改变排列方向。
                final gap = editable ? 8.0 : 17.0;
                final width =
                    (box.maxWidth - (components.length - 1) * gap) /
                    components.length;
                final horizontal =
                    components.length <= 3 &&
                    components.every((c) {
                      final painter = TextPainter(
                        text: TextSpan(text: display(c), style: style),
                        textDirection: Directionality.of(context),
                        textScaler: MediaQuery.textScalerOf(context),
                      )..layout();
                      final fits =
                          painter.width.ceil() + (editable ? 36 : 0) <= width;
                      painter.dispose();
                      return fits;
                    });
                if (!horizontal) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppLayout.sectionGap,
                    children: [
                      for (final (index, c) in components.indexed) ...[
                        if (index != 0 && !editable)
                          const AppDivider(height: 1),
                        amount(c),
                      ],
                    ],
                  );
                }
                return Row(
                  spacing: editable ? gap : 0,
                  children: [
                    for (final (index, c) in components.indexed) ...[
                      if (index != 0 && !editable)
                        SizedBox(
                          height: MediaQuery.textScalerOf(context).scale(18),
                          child: VerticalDivider(
                            width: gap,
                            thickness: 1,
                            color: AppColors.separator,
                          ),
                        ),
                      Expanded(child: amount(c)),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      );
    },
  );
}
