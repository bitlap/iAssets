import '../../config/institution.dart';
import 'institution_picker.dart';
import '../common/record_card_frame.dart';

import 'package:material_ui/material_ui.dart';

import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';
import 'asset_style.dart';

class AssetCardFrame extends StatelessWidget {
  final Institution? institution;
  final String name;
  final String colorSeed;
  final String currency;
  final String amount;
  final String? amountCaption;
  final String? detail;
  final int? detailMaxLines;
  final bool fitDetailLines;
  final bool selected;
  final Color? detailColor;
  final Color? categoryColor;
  final VoidCallback? onTap;
  final Widget? leading;
  final Widget? trailing;

  const AssetCardFrame({
    super.key,
    this.institution,
    required this.name,
    required this.colorSeed,
    required this.currency,
    required this.amount,
    this.amountCaption,
    this.detail,
    this.detailMaxLines = 2,
    this.fitDetailLines = false,
    this.selected = false,
    this.detailColor,
    this.categoryColor,
    this.onTap,
    this.leading,
    this.trailing,
  });

  Widget _title(Institution? bank) {
    final title = Text(
      name,
      maxLines: bank == null ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: RecordCardFrame.titleStyle.copyWith(height: 20 / 13),
    );
    if (bank == null) return title;

    // 名称只占所需宽度，空白留在银行名和操作菜单之间。
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Flexible(child: title),
          SizedBox(
            height: 14,
            child: VerticalDivider(
              width: 17,
              thickness: 1,
              color: AppColors.textSecondary.withValues(alpha: .32),
            ),
          ),
          InstitutionIcon(bank, size: 21),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth * .46),
            child: Text(
              bank.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyles.body13.copyWith(color: AppColors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bank = institution;
    final color = categoryColor ?? AssetStyle.nameColor(colorSeed);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: RecordCardFrame(
        logo:
            leading ??
            Icon(Icons.account_balance_wallet_outlined, color: color, size: 21),
        accent: leading == null ? color : null,
        bottomGap: 0,
        selected: selected,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(child: _title(bank)),
                if (bank == null) ...[
                  const SizedBox(width: 8),
                  Text(
                    currency,
                    style: TextStyles.label.copyWith(
                      color: AppColors.textSecondary,
                      height: 20 / 10,
                    ),
                  ),
                ] else if (trailing != null)
                  const SizedBox(width: 8),
                ?trailing,
              ],
            ),
            const SizedBox(height: AppLayout.listItemGap),
            LayoutBuilder(
              builder: (context, constraints) {
                final stacked =
                    !fitDetailLines &&
                    (constraints.maxWidth < 278 ||
                        MediaQuery.textScalerOf(context).scale(1) > 1.2);
                final amountValue = FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: SensitiveText(
                    amount,
                    style: RecordCardFrame.summaryStyle(AppColors.textPrimary),
                  ),
                );
                final amountText = amountCaption == null
                    ? amountValue
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: AppLayout.listItemGap,
                        children: [
                          amountValue,
                          SensitiveText(
                            amountCaption!,
                            style: TextStyles.caption,
                          ),
                        ],
                      );
                if (detail == null) return amountText;
                final detailText = SensitiveText(
                  detail!,
                  maxLines: detailMaxLines,
                  softWrap: !fitDetailLines,
                  overflow: detailMaxLines == null
                      ? TextOverflow.visible
                      : TextOverflow.ellipsis,
                  textAlign: stacked ? TextAlign.start : TextAlign.end,
                  style: TextStyles.caption.copyWith(
                    color: detailColor ?? AppColors.textSecondary,
                  ),
                );
                if (stacked) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      amountText,
                      const SizedBox(height: AppLayout.listItemGap),
                      detailText,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(flex: 3, child: amountText),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: fitDetailLines
                          ? FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerEnd,
                              child: detailText,
                            )
                          : detailText,
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
