import 'package:flutter/material.dart';
import '../../models/corporate_action.dart';
import '../../models/dividend_announcement.dart';
import '../../l10n/l10n.dart';
import '../../utils/currency_util.dart';
import '../../utils/date_time_util.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';

String corporateActionLabel(CorporateAction event) =>
    L10n.t(event.isReverse ? 'corporateReverseSplit' : 'corporateSplit');
String corporateActionRatio(CorporateAction event) {
  String number(double value) => CurrencyUtil.formatDecimal(
    value,
    digits: value == value.truncateToDouble() ? 0 : 4,
  );
  return '\u2066${number(event.denominator)} → ${number(event.numerator)}\u2069';
}

class CompanyActionItem {
  final String id, title, subtitle;
  final bool compactDividend;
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
    this.compactDividend = false,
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
    VoidCallback onTap,
  ) => CompanyActionItem(
    id: 'dividend/${event.id}',
    compactDividend: event.announcementConfirmed && event.hasCashAmount,
    title: event.hasCashAmount
        ? '${L10n.t('dividendAmountLabel')} · ${CurrencyUtil.formatMoney(event.amount!, event.currency!, digits: 4)} ${event.currency}'
        : L10n.t('opDividend'),
    subtitle:
        '${L10n.t(event.paymentDate != null ? 'analysisPaymentDate' : 'analysisExDate')} · ${AppDateTime.date(event.calendarDate!)}${event.announcementConfirmed ? '' : ' · ${L10n.t('analysisUnverified')}'}',
    date: event.calendarDate!,
    icon: Icons.payments_outlined,
    color: AppColors.accent,
    onTap: onTap,
  );
}

class CompanyActionNotice extends StatelessWidget {
  final CompanyActionItem item;
  final bool compact;
  const CompanyActionNotice({
    super.key,
    required this.item,
    this.compact = false,
  });
  @override
  Widget build(BuildContext context) => Material(
    color: item.color.withValues(alpha: AppColors.isDark ? .10 : .07),
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: item.onTap,
      child: compact
          ? ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 2,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            item.title,
                            style: TextStyles.caption.copyWith(
                              color: item.color,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(item.subtitle, style: TextStyles.caption),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, size: 16, color: item.color),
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
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).closeButtonTooltip,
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
