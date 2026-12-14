import '../common/demo_scope.dart';
import 'dart:async';
import '../common/sensitive_text.dart';
import 'package:flutter/material.dart';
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
import '../common/form_sheet.dart';
import 'dividend_estimate_sheet.dart';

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
  ValueChanged<DividendEstimateOverride>? onEstimateChanged,
}) async {
  final demo = DemoScope.read(context);
  var current = initialEstimate;
  while (context.mounted) {
    final estimate = ValueNotifier<DividendEstimateOverride?>(current);
    var open = true, adjust = false;
    // Open immediately; both entry points hydrate from the same saved estimates.
    if (demo != null) {
      estimate.value = demo.estimates[row.id];
    } else {
      unawaited(
        SettingsService.getDividendEstimates().then<void>(
          (values) {
            if (open) estimate.value = values[row.id];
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
        initial: current,
        onSave: (value) async {
          if (demo != null) {
            demo.estimates[row.id] = value;
          } else {
            await SettingsService.setDividendEstimate(row.id, value);
          }
          current = value;
          onEstimateChanged?.call(value);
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
  @override
  Widget build(BuildContext context) {
    final shares = dividendReferenceShares(stock, records, row, estimate);
    final gross = shares == null || !row.hasCashAmount
        ? null
        : shares * row.amount!;
    String date(DateTime? value) =>
        value == null ? L10n.t('analysisDateUnknown') : AppDateTime.date(value);
    String number(double value) => CurrencyUtil.formatDecimal(value, digits: 4);
    String money(double value) =>
        CurrencyUtil.formatMoney(value, row.currency ?? currency);
    return CompanyActionForm(
      title: L10n.t('analysisDetails'),
      stock: stock,
      currency: row.currency ?? '—',
      confirmText: L10n.t(recorded ? 'analysisRecorded' : 'analysisRegister'),
      confirmEnabled: !recorded,
      onConfirm: () async => onRegister(
        DividendRecord(
          date: row.paymentDate ?? DateTime.now(),
          amount: row.amount ?? 0,
          shares: shares ?? stock.shares,
          taxRate: estimate?.taxRate ?? 0,
          currency: row.currency ?? stock.currency,
          announcementId: row.id,
        ),
      ),
      fields: [
        CompanyActionPanel(
          children: [
            Text(L10n.t('dividendAmountLabel'), style: TextStyles.subtitle),
            SensitiveText(
              row.hasCashAmount
                  ? '${CurrencyUtil.formatMoney(row.amount!, row.currency!, digits: 4)} ${row.currency}'
                  : L10n.t('analysisAmountUnknown'),
              style: TextStyles.valueSmall.copyWith(color: AppColors.accent),
            ),
            if (!row.announcementConfirmed)
              Text(
                L10n.t('analysisUnverified'),
                style: TextStyles.body13.copyWith(color: AppColors.warningText),
              ),
            CompanyActionRow(L10n.t('analysisExDate'), date(row.exDate)),
            CompanyActionRow(
              L10n.t('analysisPaymentDate'),
              date(row.paymentDate),
            ),
            CompanyActionRow(
              L10n.t('analysisDeclaredDate'),
              date(row.declaredDate),
            ),
            CompanyActionRow(
              L10n.t('analysisEstimatedShares'),
              shares == null ? L10n.t('analysisSharesUnknown') : number(shares),
              sensitive: true,
            ),
            CompanyActionRow(
              L10n.t('dividendTaxRateLabel'),
              estimate == null
                  ? L10n.t('analysisTaxUnknown')
                  : '${CurrencyUtil.formatDecimal(estimate!.taxRate * 100)}%',
            ),
            CompanyActionRow(
              L10n.t('analysisBeforeTax'),
              gross == null ? '—' : money(gross),
              sensitive: true,
              color: AppColors.accent,
            ),
            if (gross != null && estimate != null)
              CompanyActionRow(
                L10n.t('analysisAfterTax'),
                money(gross * (1 - estimate!.taxRate)),
                sensitive: true,
                color: AppColors.accent,
              ),
          ],
        ),
        const SizedBox(height: AppFormSpacing.field),
        Text(L10n.t('analysisEstimateHelp'), style: TextStyles.body13Grey),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(
            onPressed: onAdjust,
            child: Text(L10n.t('analysisAdjust')),
          ),
        ),
        const SizedBox(height: AppFormSpacing.field),
        CompanyActionPanel(
          children: [
            CompanyActionRow(L10n.t('analysisSource'), row.source),
            CompanyActionRow(
              L10n.t('analysisRetrieved'),
              AppDateTime.timestamp(row.fetchedAt),
            ),
            if (row.description != null)
              Text(row.description!, style: TextStyles.body13Grey),
            if (DemoScope.read(context) == null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () async {
                    try {
                      final uri = Uri.tryParse(row.sourceUrl);
                      if (uri == null ||
                          uri.scheme != 'https' ||
                          uri.host.isEmpty) {
                        throw StateError('Source unavailable');
                      }
                      if (!await launchUrl(
                        uri,
                        mode: LaunchMode.externalApplication,
                      )) {
                        throw StateError('Source unavailable');
                      }
                    } catch (error) {
                      if (context.mounted) {
                        CenterToast.failure(
                          context,
                          error,
                          message: L10n.t('proLinkError'),
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: Text(L10n.t('analysisViewSource')),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppFormSpacing.field),
        Text(
          L10n.t('analysisConfirmReceipt'),
          style: TextStyles.body13Grey,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
