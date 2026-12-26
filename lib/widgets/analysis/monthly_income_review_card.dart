import 'analysis_amount.dart';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../l10n/l10n.dart';
import '../../utils/currency_util.dart';
import '../../utils/monthly_income_review.dart';
import '../common/app_colors.dart';
import '../common/app_borders.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';

class MonthlyIncomeReviewCard extends StatelessWidget {
  const MonthlyIncomeReviewCard({
    super.key,
    required this.review,
    this.onClose,
  });
  final MonthlyIncomeReview review;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final month = DateFormat.yMMM(L10n.intlLocale)
        .format(DateTime(review.year, review.month));
    final driver = review.driver;
    final baseline = review.lastYear;
    final hasBaseline =
        review.complete && baseline.missing == 0 && baseline.counted > 0;
    final hasChange =
        hasBaseline && review.total.missing == 0 && review.total.counted > 0;
    final delta = review.total.amount - baseline.amount;
    Widget detail(String label, String value) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label, style: TextStyles.body13Grey)),
        const SizedBox(width: 8),
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.topEnd,
            child: SensitiveText(
              value,
              fitWidth: true,
              style: TextStyles.body13,
              textAlign: TextAlign.end,
            ),
          ),
        ),
      ],
    );
    Widget change(String label, double? value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(label, style: TextStyles.caption),
          SensitiveText(
            value == null ? '—' : signedPercent(value),
            style: TextStyles.body13Bold.copyWith(
              color: value == null || value.abs() < .005
                  ? AppColors.textSecondary
                  : value >= 0
                  ? AppColors.rise
                  : AppColors.fall,
            ),
          ),
        ],
      ),
    );
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppLayout.cardRadius),
        border: Border.fromBorderSide(AppBorders.side()),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppLayout.sectionGap,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppLayout.listItemGap,
                  children: [
                    Text(
                      L10n.t('monthlyReviewTitle').replaceAll('{month}', month),
                      style: TextStyles.body13Bold,
                    ),
                    if (review.current &&
                        (!review.stockOnly || review.stockThrough != null))
                      Text(
                        L10n.t('incomeThrough').replaceAll(
                          '{date}',
                          DateFormat.MMMd(L10n.intlLocale)
                              .format(review.stockThrough ?? review.today),
                        ),
                        style: TextStyles.caption,
                      ),
                    SensitiveText(
                      (review.stockOnly || review.total.missing > 0) &&
                              review.total.counted == 0
                          ? '—'
                          : CurrencyUtil.formatMoney(
                                  visibleAmount(review.total.amount),
                                  review.currency,
                                ) +
                                (review.total.missing > 0 || !review.complete
                                    ? ' *'
                                    : ''),
                      style: TextStyles.headline.copyWith(
                        color: review.total.amount.abs() < .005
                            ? AppColors.textSecondary
                            : AppColors.warningText,
                      ),
                      fitWidth: true,
                    ),
                  ],
                ),
              ),
              if (onClose != null)
                IconButton(
                  onPressed: onClose,
                  tooltip: L10n.t('incomeFullYear'),
                  style: IconButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 44),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.close, size: 18),
                ),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              change(L10n.t('incomeMoM'), review.monthChange),
              const SizedBox(width: 12),
              change(L10n.t('incomeYoY'), review.yearChange),
            ],
          ),
          const AppDivider(height: 1),
          Column(
            spacing: AppLayout.listItemGap,
            children: [
              detail(
                L10n.t('priorPeriod'),
                hasBaseline
                    ? CurrencyUtil.formatMoney(baseline.amount, review.currency)
                    : '—',
              ),
              detail(
                L10n.t('incomeYoYChange'),
                hasChange
                    ? CurrencyUtil.formatMoney(
                        visibleAmount(delta),
                        review.currency,
                        showPositiveSign: true,
                      )
                    : '—',
              ),
            ],
          ),
          if (driver != null) ...[
            const AppDivider(height: 1),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppLayout.listItemGap,
              children: [
                Text(L10n.t('incomeMonthlyDriver'), style: TextStyles.caption),
                SensitiveText(
                  '${driver.name}  ${driver.amount > 0 ? '+' : ''}${CurrencyUtil.formatMoney(driver.amount, review.currency)}',
                  style: TextStyles.body13,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
