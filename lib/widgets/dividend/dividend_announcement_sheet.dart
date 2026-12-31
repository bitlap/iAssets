import '../common/demo_scope.dart';
import '../common/app_popup_menu.dart';
import '../common/app_menu_layout.dart';

import 'dart:async';

import '../common/detail_panel.dart';
import '../common/sensitive_text.dart';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/l10n.dart';
import '../../models/dividend_announcement.dart';
import '../../models/stock_model.dart';
import '../../services/settings_service.dart';
import '../../utils/currency_util.dart';
import '../../utils/date_time_util.dart';
import '../../utils/dividend_analysis.dart';
import '../../utils/center_toast.dart';
import '../common/action_sheet.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/company_action_form.dart';
import 'dividend_estimate_sheet.dart';
import 'dividend_announcement_fields.dart';
import 'dividend_amount_comparison.dart';

/// Both the calendar and stock carousel open this exact detail flow.
Future<void> showDividendAnnouncementDetails(
  BuildContext context, {
  required StockModel stock,
  required DividendAnnouncement row,
  required List<OperationRecord> records,
  required List<DividendRecord> dividends,
  required String currency,
  required void Function(StockModel, DividendRecord?) onRegister,
  DividendEstimateOverride? initialEstimate,
}) async {
  final demo = DemoScope.read(context);
  var current = initialEstimate;
  while (context.mounted) {
    final estimate = ValueNotifier<DividendEstimateOverride?>(current);
    var open = true, adjust = false;
    // Open immediately; both entry points hydrate from the same saved estimates.
    if (demo != null) {
      estimate.value = row.estimateIn(
        demo.estimates,
        positionId: stock.positionId,
      );
    } else {
      unawaited(
        SettingsService.getDividendEstimates().then<void>(
          (values) {
            if (open) {
              estimate.value = row.estimateIn(
                values,
                positionId: stock.positionId,
              );
            }
          },
          onError: (Object error) {
            if (open && context.mounted) CenterToast.failure(context, error);
          },
        ),
      );
    }
    if (!context.mounted) {
      open = false;
      estimate.dispose();
      return;
    }
    try {
      await showAppBottomSheet<void>(
        context: context,
        builder: (ctx) => ValueListenableBuilder<DividendEstimateOverride?>(
          valueListenable: estimate,
          builder: (_, value, _) => DividendAnnouncementSheet(
            stock: stock,
            row: row,
            records: records,
            estimate: value,
            currency: currency,
            recorded: dividendAlreadyRecorded(row, dividends),
            onAdjust: () {
              adjust = true;
              Navigator.pop(ctx);
            },
            onRegister: (record) {
              Navigator.pop(ctx);
              onRegister(stock, record);
            },
          ),
        ),
      );
      current = estimate.value;
    } finally {
      open = false;
      estimate.dispose();
    }
    if (!adjust || !context.mounted) return;
    await showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => DividendEstimateSheet(
        row: row,
        stockCurrency: stock.currency,
        referenceShares: dividendReferenceShares(stock, records, row, null),
        initial: current,
        onSave: (value) async {
          if (demo != null) {
            demo.estimates.remove(row.previousEstimateKey(stock.positionId));
            if (value.isEmpty) {
              demo.estimates.remove(row.estimateKey(stock.positionId));
            } else {
              demo.estimates[row.estimateKey(stock.positionId)] = value;
            }
            demo.dividendEstimatesRevision.value++;
          } else {
            await SettingsService.setDividendEstimate(
              row.estimateKey(stock.positionId),
              value,
              previousId: row.previousEstimateKey(stock.positionId),
            );
          }
          current = value.isEmpty ? null : value;
          if (ctx.mounted) {
            CenterToast.saved(ctx);
            Navigator.pop(ctx);
          }
        },
      ),
    );
  }
}

class DividendAnnouncementSheet extends StatelessWidget {
  final StockModel stock;
  final DividendAnnouncement row;
  final List<OperationRecord> records;
  final DividendEstimateOverride? estimate;
  final String currency;
  final bool recorded;
  final VoidCallback onAdjust;
  final ValueChanged<DividendRecord> onRegister;
  const DividendAnnouncementSheet({
    super.key,
    required this.stock,
    required this.row,
    required this.records,
    required this.estimate,
    required this.currency,
    required this.recorded,
    required this.onAdjust,
    required this.onRegister,
  });

  Future<void> _viewSource(BuildContext context) async {
    final sources = row.sources;
    final menuStyle = DefaultTextStyle.of(context).style
        .merge(TextStyles.bodyRegular);
    const iconSize = 16.0;
    const iconGap = AppLayout.sectionGap;
    final url = sources.length == 1
        ? sources.values.single
        : await showAppMenu<String>(
            context: context,
            preferAbove: true,
            menuPadding: const EdgeInsets.symmetric(vertical: 4),
            constraints: appTextMenuConstraints(
              context,
              sources.keys,
              menuStyle,
              trailingWidth: iconGap + iconSize,
            ),
            items: [
              for (final entry in sources.entries)
                PopupMenuItem<String>(
                  value: entry.value,
                  height: 48,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(child: Text(entry.key, style: menuStyle)),
                      const SizedBox(width: iconGap),
                      Icon(
                        Icons.open_in_new,
                        size: iconSize,
                        color: AppColors.textSecondary,
                      ),
                    ],
                  ),
                ),
            ],
          );
    if (url == null || !context.mounted) return;
    try {
      final uri = Uri.tryParse(url);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        throw StateError('Source unavailable');
      }
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw StateError('Source unavailable');
      }
    } catch (error) {
      if (context.mounted) {
        CenterToast.failure(context, error, message: L10n.t('proLinkError'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final missing = L10n.t('profitNoData');
    final shares = dividendReferenceShares(stock, records, row, estimate);
    final projection = DividendProjection(row, estimate);
    final gross = projection.gross(shares), net = projection.net(shares);
    String money(double value) =>
        '${projection.approximate ? '≈ ' : ''}${CurrencyUtil.formatMoney(value, projection.currency ?? stock.currency)}';
    return CompanyActionForm(
      title: L10n.t('analysisDetails'),
      stock: stock,
      confirmText: L10n.t(recorded ? 'analysisRecorded' : 'analysisRegister'),
      confirmEnabled: !recorded,
      onConfirm: () async => onRegister(
        DividendRegistrationDraft(
          approximate: projection.approximate,
          date: row.paymentDate ?? DateTime.now(),
          amount: projection.amount ?? 0,
          shares: shares ?? stock.shares,
          taxRate: estimate?.taxRate ?? 0,
          currency: projection.currency ?? stock.currency,
          announcementId: row.id,
        ),
      ),
      fields: [
        CompanyActionPanel(
          children: [
            if (projection.amount == null && !row.hasMultipleAmounts)
              CompanyActionRow(
                L10n.t('dividendAmountLabel'),
                L10n.t('analysisNoDividendAmount'),
                color: AppColors.warningText,
              )
            else if (projection.amount != null)
              DetailAmount(
                projection.manual
                    ? "${L10n.t('dividendAmountLabel')} · ${L10n.t('analysisManuallyAdjusted')}"
                    : L10n.t('dividendAmountLabel'),
                projection.perShareText(exact: true)!,
              ),
            if (row.hasMultipleAmounts)
              DividendAmountComparison(
                components: row.components,
                showSourceLabel: projection.manual,
              )
            else if (projection.manual)
              CompanyActionRow(
                L10n.t('analysisSourceAmount'),
                dividendPerShareText(row, exact: true) ??
                    L10n.t('analysisNoSourceAmount'),
                color: row.displayAmount == null ? AppColors.warningText : null,
                sensitive: row.displayAmount != null,
              ),
            if (row.isEstimate)
              Text(
                L10n.t('analysisReferenceOnly'),
                style: TextStyles.bodySmall.copyWith(
                  color: AppColors.warningText,
                ),
              ),
            const AppDivider(height: 1),
            ...row.scheduleRows,
            row.declarationRow,
            if (row.calendarDate == null &&
                row.declaredDate == null &&
                row.recordDate != null)
              CompanyActionRow(
                L10n.t('analysisRecordDate'),
                AppDateTime.date(row.recordDate!),
              ),
            CompanyActionRow(
              L10n.t('analysisEstimatedShares'),
              shares == null ? missing : CurrencyUtil.formatQuantity(shares),
              sensitive: shares != null,
            ),
            CompanyActionRow(
              L10n.t('dividendTaxRateLabel'),
              estimate?.taxRate == null
                  ? missing
                  : '${CurrencyUtil.formatExactDecimal(estimate!.taxRate!, asPercent: true)}%',
            ),
            CompanyActionRow(
              L10n.t('analysisBeforeTax'),
              gross == null ? missing : money(gross),
              sensitive: gross != null,
              color: gross == null ? null : AppColors.accent,
            ),
            CompanyActionRow(
              L10n.t('analysisAfterTax'),
              net == null ? missing : money(net),
              sensitive: net != null,
              color: net == null ? null : AppColors.accent,
            ),
          ],
        ),
        const SizedBox(height: AppLayout.sectionGap),
        DetailNote(
          L10n.t(
            projection.approximate
                ? 'analysisReferenceHelp'
                : 'analysisEstimateHelp',
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(
            onPressed: onAdjust,
            child: Text(L10n.t('analysisAdjust')),
          ),
        ),
        const SizedBox(height: AppLayout.sectionGap),
        CompanyActionPanel(
          children: [
            CompanyActionRow(L10n.t('analysisSource'), row.sourceLabel),
            CompanyActionRow(
              L10n.t('analysisRetrieved'),
              AppDateTime.timestamp(row.fetchedAt),
            ),
            // 方案原文也可能包含派息金额。
            if (row.description != null)
              SensitiveText(row.description!, style: TextStyles.bodySmall),
            if (DemoScope.read(context) == null)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Builder(
                  builder: (buttonContext) => TextButton.icon(
                    onPressed: () => _viewSource(buttonContext),
                    iconAlignment: IconAlignment.end,
                    icon: Icon(
                      row.sources.length > 1
                          ? Icons.expand_more
                          : Icons.open_in_new,
                      size: 16,
                    ),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(L10n.t('analysisViewSource'), maxLines: 1),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppLayout.sectionGap),
        DetailNote(L10n.t('analysisConfirmReceipt')),
      ],
    );
  }
}
