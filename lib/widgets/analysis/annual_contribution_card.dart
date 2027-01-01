import '../common/app_press_motion.dart';
import 'analysis_amount.dart';

import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../../services/privacy_service.dart';
import '../common/app_borders.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';
import '../dividend/dividend_accounts.dart';
import '../stock/stock_card_identity.dart';

typedef ContributionAccount = ({String? id, String amount, String count});

/// Shared layout for annual earnings by security and trading account.
class AnnualContributionCard extends StatefulWidget {
  const AnnualContributionCard({
    super.key,
    required this.stock,
    required this.toggleKey,
    required this.amount,
    required this.color,
    required this.change,
    required this.share,
    this.shareScale = 1,
    required this.shareLabel,
    required this.count,
    required this.previous,
    required this.accounts,
    required this.months,
    this.action,
  });
  final StockModel stock;
  final Key toggleKey;
  final String amount, shareLabel, count, previous;
  final Color color;
  final double? change, share;
  final double shareScale;
  final List<ContributionAccount> accounts;
  final List<int> months;
  final Widget? action;
  @override
  State<AnnualContributionCard> createState() => _AnnualContributionCardState();
}

class _AnnualContributionCardState extends State<AnnualContributionCard> {
  bool _expanded = false;
  String percent(double? ratio) => ratio == null
      ? '—'
      : (NumberFormat.percentPattern(L10n.intlLocale)
              ..minimumFractionDigits = 1
              ..maximumFractionDigits = 1)
            .format(ratio);

  @override
  Widget build(BuildContext context) {
    final item = widget;
    final change = item.change;
    final yoy = change == null ? '—' : signedPercent(change);
    final share = percent(item.share);
    final radius = BorderRadius.circular(AppLayout.cardRadius);
    final summary = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        SensitiveText(
          item.amount,
          style: TextStyles.subtitle.copyWith(color: item.color),
          fitWidth: true,
          textAlign: TextAlign.end,
        ),
        SensitiveText(
          '${L10n.t('incomeYoY')} $yoy',
          fitWidth: true,
          style: TextStyles.caption.copyWith(
            color: change == null
                ? AppColors.textSecondary
                : change >= 0
                ? AppColors.rise
                : AppColors.fall,
          ),
          textAlign: TextAlign.end,
        ),
      ],
    );
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: radius,
        border: Border.fromBorderSide(AppBorders.side()),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            expanded: _expanded,
            child: appPressTile(
              key: item.toggleKey,
              borderRadius: radius,
              onTap: () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final identity = StockCardIdentity(
                            stock: item.stock,
                            subtitle: StockCardIdentity.symbolAndMarket(
                              item.stock,
                            ),
                          );
                          return box.maxWidth <
                                  MediaQuery.textScalerOf(context).scale(240)
                              ? Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  spacing: 8,
                                  children: [identity, summary],
                                )
                              : Row(
                                  spacing: 12,
                                  children: [
                                    Expanded(flex: 5, child: identity),
                                    Expanded(flex: 4, child: summary),
                                  ],
                                );
                        },
                      ),
                    ),
                    Icon(
                      _expanded ? Icons.expand_less : Icons.expand_more,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppLayout.listItemGap,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  runSpacing: 2,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      children: [
                        Text(item.shareLabel, style: TextStyles.caption),
                        Text(item.count, style: TextStyles.caption),
                      ],
                    ),
                    SensitiveText(share, style: TextStyles.caption),
                  ],
                ),
                // 比例图同样隐藏，不能通过图形或语义推断已隐藏的金额。
                ValueListenableBuilder<bool>(
                  valueListenable: PrivacyService.instance.hideAmounts,
                  builder: (context, hidden, _) => hidden || item.share == null
                      ? const SizedBox.shrink()
                      : ExcludeSemantics(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value: (item.share!.abs() / item.shareScale)
                                  .clamp(0, 1),
                              minHeight: 3,
                              color: AppColors.accent,
                              backgroundColor: AppColors.surfaceMuted,
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  _line(L10n.t('priorPeriod'), item.previous),
                  for (final account in item.accounts)
                    DividendAccountRow(
                      institutionId: account.id,
                      trailing: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SensitiveText(
                            account.amount,
                            style: TextStyles.body13Bold,
                            textAlign: TextAlign.end,
                            fitWidth: true,
                          ),
                          Text(account.count, style: TextStyles.caption),
                        ],
                      ),
                    ),
                  _line(
                    L10n.t('analysisMonthly'),
                    item.months
                        .map(
                          (m) =>
                              DateFormat.MMM(L10n.intlLocale)
                                  .format(DateTime(2000, m)),
                        )
                        .join(' · '),
                    sensitive: false,
                  ),
                  if (widget.action != null)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: widget.action!,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _line(String label, String value, {bool sensitive = true}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        Expanded(child: Text(label, style: TextStyles.caption)),
        Expanded(
          child: sensitive
              ? SensitiveText(
                  value,
                  style: TextStyles.body13,
                  textAlign: TextAlign.end,
                )
              : Text(
                  value,
                  style: TextStyles.caption,
                  textAlign: TextAlign.end,
                ),
        ),
      ],
    ),
  );
}
