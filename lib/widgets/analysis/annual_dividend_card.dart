import 'analysis_amount.dart';

import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../../services/privacy_service.dart';
import '../../utils/annual_dividend_contribution.dart';
import '../../utils/annual_income.dart';
import '../../utils/currency_util.dart';
import '../common/app_borders.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';
import '../dividend/dividend_accounts.dart';
import '../dividend/dividend_receipt_card.dart';
import '../stock/stock_card_identity.dart';

/// 年度展示贡献和账户汇总；逐笔到账留在股息记录，避免重复两份流水。
class AnnualDividendCard extends StatefulWidget {
  const AnnualDividendCard({
    super.key,
    required this.contribution,
    required this.currency,
    required this.onViewRecords,
  });
  final AnnualDividendContribution contribution;
  final String currency;
  final VoidCallback onViewRecords;

  StockModel get stock => contribution.stock;
  int get recordCount => contribution.recordCount;

  @override
  State<AnnualDividendCard> createState() => _AnnualDividendCardState();
}

class _AnnualDividendCardState extends State<AnnualDividendCard> {
  bool _expanded = false;
  String total(ConvertedTotal value) => value.missing > 0 && value.counted == 0
      ? '—'
      : CurrencyUtil.formatMoney(value.amount, widget.currency);
  String count(int n) {
    final label = L10n.t('incomeEntryCount');
    return label == '{n}'
        ? '$n ${L10n.counted('dividendRecordCount', n)}'
        : label.replaceAll('{n}', NumberFormat('0', L10n.intlLocale).format(n));
  }

  String percent(double? ratio) => ratio == null
      ? '—'
      : (NumberFormat.percentPattern(L10n.intlLocale)
              ..minimumFractionDigits = 1
              ..maximumFractionDigits = 1)
            .format(ratio);

  @override
  Widget build(BuildContext context) {
    final item = widget.contribution;
    final change = item.changePercent;
    final yoy = change == null ? '—' : signedPercent(change);
    final share = percent(item.share);
    final radius = BorderRadius.circular(AppLayout.cardRadius);
    final accounts = dividendReceiptAccounts(
      item.entries,
      (rows) => total(
        convertedTotal(
          rows.map((r) => (r.afterTaxAmount, r.currency)),
          widget.currency,
        ),
      ),
    );
    final summary = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        SensitiveText(
          total(item.total),
          style: TextStyles.subtitle.copyWith(color: AppColors.warningText),
          fitWidth: true,
          textAlign: TextAlign.end,
        ),
        SensitiveText(
          '${L10n.t('incomeYoY')} $yoy',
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
            child: InkWell(
              key: ValueKey('annual-contribution-toggle-${item.key}'),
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
                        Text(L10n.t('incomeShare'), style: TextStyles.caption),
                        Text(
                          count(item.recordCount),
                          style: TextStyles.caption,
                        ),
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
                              value: item.share!.clamp(0, 1),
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
                  _line(
                    L10n.t('priorPeriod'),
                    item.previous.counted == 0 ? '—' : total(item.previous),
                  ),
                  for (final account in accounts)
                    DividendAccountRow(
                      institutionId: account.institutionId,
                      trailing: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SensitiveText(
                            account.total,
                            style: TextStyles.body13Bold,
                            textAlign: TextAlign.end,
                            fitWidth: true,
                          ),
                          Text(
                            count(account.entries.length),
                            style: TextStyles.caption,
                          ),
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
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      key: const ValueKey('annual-view-dividend-records'),
                      onPressed: widget.onViewRecords,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(44, 0),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: TextStyles.body13Bold,
                      ),
                      child: Text(L10n.t('dividendOverviewTitle')),
                    ),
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
