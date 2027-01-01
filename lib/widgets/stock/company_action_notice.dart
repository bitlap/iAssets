import '../common/app_press_motion.dart';

import 'package:material_ui/material_ui.dart';

import '../../models/corporate_action.dart';
import '../../models/dividend_announcement.dart';
import '../../l10n/l10n.dart';
import '../../utils/currency_util.dart';
import '../../utils/date_time_util.dart';
import '../../utils/dividend_analysis.dart';
import '../common/app_colors.dart';
import '../dividend/dividend_announcement_fields.dart';
import '../common/app_ui.dart';

String corporateActionLabel(CorporateAction event) =>
    L10n.t(event.isReverse ? 'corporateReverseSplit' : 'corporateSplit');
String corporateActionRatio(CorporateAction event) {
  String number(double value) => CurrencyUtil.formatQuantity(value);
  return '\u2066${number(event.denominator)} → ${number(event.numerator)}\u2069';
}

class CompanyActionItem {
  final String id, title, subtitle;
  final bool compactDividend, manuallyAdjusted;
  final String? shortTitle;
  final DateTime date;
  final IconData icon;
  final Color color;
  final VoidCallback? onDismiss;
  final VoidCallback onTap;
  final CorporateAction? split;
  const CompanyActionItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.date,
    required this.icon,
    required this.color,
    required this.onTap,
    this.shortTitle,
    this.compactDividend = false,
    this.manuallyAdjusted = false,
    this.onDismiss,
    this.split,
  });
  factory CompanyActionItem.forSplit(
    CorporateAction event,
    VoidCallback onTap, {
    DateTime? now,
  }) => CompanyActionItem(
    id: event.id,
    title: '${corporateActionLabel(event)} · ${corporateActionRatio(event)}',
    subtitle:
        '${L10n.t(event.isDue(now ?? DateTime.now()) ? 'corporateDue' : 'corporateUpcoming')} · ${AppDateTime.date(event.date)}',
    date: event.date,
    icon: Icons.call_split_rounded,
    color: event.isDue(now ?? DateTime.now())
        ? AppColors.warningText
        : AppColors.accent,
    onTap: onTap,
    split: event,
  );
  factory CompanyActionItem.forDividend(
    DividendAnnouncement event,
    VoidCallback onTap, {
    DividendEstimateOverride? estimate,
    bool review = false,
  }) {
    final projection = DividendProjection(event, estimate);
    final price = projection.perShareText();
    final compactPrice = price == null
        ? null
        : "${L10n.t('recordsDivAmountPerShare')} $price";
    return CompanyActionItem(
      id: 'dividend/${event.id}',
      compactDividend: true,
      manuallyAdjusted: projection.manual,
      title: review
          ? "${L10n.t('incomeReview')} · ${compactPrice ?? L10n.t('opDividend')}"
          : price != null
          ? '${L10n.t('dividendAmountLabel')} · $price'
          : projection.needsAmountReview
          ? "${L10n.t('opDividend')} · ${L10n.t('analysisAmountReview')}"
          : projection.amountNotice!,
      shortTitle: review ? null : compactPrice,
      subtitle:
          "${L10n.t(switch (event) {
            DividendAnnouncement(paymentDate: != null) => 'analysisPaymentDate',
            DividendAnnouncement(exDate: != null) => 'analysisExDate',
            DividendAnnouncement(declaredDate: != null) => 'analysisDeclaredDate',
            _ => 'analysisRecordDate',
          })} · ${AppDateTime.date(event.noticeDate!)}",
      date: event.noticeDate!,
      icon: Icons.payments_outlined,
      color: review || price == null ? AppColors.warningText : AppColors.accent,
      onTap: onTap,
    );
  }
}

class CompanyActionNotice extends StatelessWidget {
  final CompanyActionItem item;
  final String? compactTitle;

  // 横滑容器也使用这些尺寸测量文字，给日期换行和手动校正标记留足空间。
  static const dividendPadding = EdgeInsets.symmetric(
    horizontal: 8,
    vertical: 6,
  );
  static const editSize = 14.0, arrowSize = 16.0;
  static TextStyle get dividendStyle =>
      TextStyles.caption.copyWith(fontWeight: FontWeight.w600);

  const CompanyActionNotice({super.key, required this.item, this.compactTitle});
  @override
  Widget build(BuildContext context) => Material(
    color: item.color.withValues(alpha: AppColors.isDark ? .10 : .07),
    borderRadius: BorderRadius.circular(10),
    child: appPressTile(
      borderRadius: BorderRadius.circular(10),
      onTap: item.onTap,
      child: item.compactDividend
          ? ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: dividendPadding,
                child: Row(
                  children: [
                    if (item.manuallyAdjusted)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          end: AppLayout.listItemGap,
                        ),
                        child: Icon(
                          Icons.edit_outlined,
                          size: editSize,
                          color: item.color,
                          semanticLabel: L10n.t('analysisManuallyAdjusted'),
                        ),
                      ),
                    Expanded(
                      child: Wrap(
                        spacing: AppLayout.sectionGap,
                        runSpacing: AppLayout.listItemGap,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            compactTitle ?? item.title,
                            semanticsLabel: item.title,
                            style: dividendStyle.copyWith(color: item.color),
                          ),
                          Text(item.subtitle, style: TextStyles.caption),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right,
                      size: arrowSize,
                      color: item.color,
                    ),
                  ],
                ),
              ),
            )
          : item.split != null
          ? ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: AppLayout.sectionGap,
                        runSpacing: AppLayout.listItemGap,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            item.title,
                            style: TextStyles.body13.copyWith(
                              color: item.color,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(item.subtitle, style: TextStyles.caption),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (item.onDismiss != null)
                      IconButton(
                        onPressed: item.onDismiss,
                        tooltip: MaterialLocalizations.of(context)
                            .closeButtonTooltip,
                        icon: Icon(Icons.close, size: 18, color: item.color),
                      )
                    else
                      Icon(Icons.chevron_right, size: 18, color: item.color),
                  ],
                ),
              ),
            )
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  Icon(item.icon, size: 18, color: item.color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item.title,
                          style: TextStyles.body13.copyWith(
                            color: item.color,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(item.subtitle, style: TextStyles.caption),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (item.onDismiss != null)
                    IconButton(
                      onPressed: item.onDismiss,
                      tooltip: MaterialLocalizations.of(context)
                          .closeButtonTooltip,
                      icon: Icon(Icons.close, size: 18, color: item.color),
                    )
                  else
                    Icon(Icons.chevron_right, size: 18, color: item.color),
                ],
              ),
            ),
    ),
  );
}

class CorporateActionNotice extends StatelessWidget {
  final CorporateAction event;
  final VoidCallback onTap;
  final DateTime? now;
  final CompanyActionItem? presentation;
  const CorporateActionNotice({
    super.key,
    required this.event,
    required this.onTap,
    this.now,
    this.presentation,
  });
  @override
  Widget build(BuildContext context) => CompanyActionNotice(
    item: presentation ?? CompanyActionItem.forSplit(event, onTap, now: now),
  );
}
