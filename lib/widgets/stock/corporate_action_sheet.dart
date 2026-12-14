import 'position_adjustment_sheet.dart' show PositionChangedException;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../l10n/l10n.dart';
import '../../models/corporate_action.dart';
import '../../models/stock_model.dart';
import '../../utils/corporate_action_policy.dart';
import '../../utils/currency_util.dart';
import '../../utils/date_time_util.dart';
import '../../utils/stock_calculator.dart';
import '../../utils/center_toast.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/form_sheet.dart';
import '../common/sensitive_text.dart';
import 'stock_entry_header.dart';

String corporateActionLabel(CorporateAction event) =>
    L10n.t(event.isReverse ? 'corporateReverseSplit' : 'corporateSplit');
String corporateActionRatio(CorporateAction event) {
  String number(double value) => CurrencyUtil.formatDecimal(
    value,
    digits: value == value.truncateToDouble() ? 0 : 4,
  );
  return '\u2066${number(event.denominator)} → ${number(event.numerator)}\u2069';
}

/// Remains visible on collapsed cards, without changing the card's main tap area.
class CorporateActionNotice extends StatelessWidget {
  final CorporateAction event;
  final VoidCallback onTap;
  final DateTime? now;
  const CorporateActionNotice({
    super.key,
    required this.event,
    required this.onTap,
    this.now,
  });
  @override
  Widget build(BuildContext context) {
    final due = event.isDue(now ?? DateTime.now());
    final color = due ? AppColors.warningText : AppColors.accent;
    return Padding(
      padding: const EdgeInsets.only(top: AppLayout.listItemGap),
      child: Material(
        color: color.withValues(alpha: AppColors.isDark ? .10 : .07),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Icon(Icons.call_split_rounded, size: 18, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${corporateActionLabel(event)} · ${corporateActionRatio(event)}',
                        style: TextStyles.body13.copyWith(
                          color: color,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${L10n.t(due ? 'corporateDue' : 'corporateUpcoming')} · ${AppDateTime.date(event.date)}',
                        style: TextStyles.caption,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.chevron_right, size: 18, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CorporateActionSheet extends StatefulWidget {
  final StockModel stock;
  final List<OperationRecord> records;
  final CorporateAction event;
  final Future<void> Function(bool applied) onResolve;
  final DateTime? now;
  final bool readOnly;
  final bool sourceConflict;
  final bool handled;
  final DateTime? recordedAt;
  const CorporateActionSheet({
    super.key,
    required this.stock,
    required this.records,
    required this.event,
    required this.onResolve,
    this.now,
    this.readOnly = false,
    this.sourceConflict = false,
    this.handled = false,
    this.recordedAt,
  });
  @override
  State<CorporateActionSheet> createState() => _CorporateActionSheetState();
}

class _CorporateActionSheetState extends State<CorporateActionSheet> {
  bool _handled = false;
  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final due = event.isDue(widget.now ?? DateTime.now());
    final stats = StockCalculator.calculateRecordStats(widget.records);
    final after = CorporateActionPolicy.projectedShares(widget.records, event);
    final review =
        widget.sourceConflict ||
        CorporateActionPolicy.needsReview(
          widget.stock,
          widget.records,
          event,
        ) ||
        after <= 0 ||
        !after.isFinite;
    final fields = <Widget>[
      StockEntryHeader(stock: widget.stock),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(corporateActionLabel(event), style: TextStyles.subtitle),
            const SizedBox(height: 8),
            Text(
              corporateActionRatio(event),
              style: TextStyles.valueSmall.copyWith(
                color: due ? AppColors.warningText : AppColors.accent,
              ),
            ),
            const SizedBox(height: 12),
            _row(
              L10n.t('corporateEffectiveDate'),
              AppDateTime.date(event.date),
            ),
            const SizedBox(height: 8),
            _row(L10n.t('analysisSource'), event.source),
            const SizedBox(height: 8),
            Text(
              L10n.t(
                widget.readOnly
                    ? (widget.handled
                          ? 'corporateHandled'
                          : 'operationCompleted')
                    : due
                    ? 'corporateDue'
                    : 'corporateUpcoming',
              ),
              style: TextStyles.caption,
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      if (!widget.readOnly && !_handled && !review) ...[
        _row(
          L10n.t('recordsDivShares'),
          '${CurrencyUtil.formatRate(widget.stock.shares)} → ${CurrencyUtil.formatRate(after)}',
          sensitive: true,
        ),
        const SizedBox(height: 12),
        _row(
          L10n.t('positionTotalCost'),
          CurrencyUtil.formatMoney(stats.netCost, widget.stock.currency),
          sensitive: true,
        ),
        const SizedBox(height: 16),
      ],
      Text(
        L10n.t(
          _handled || widget.handled ? 'corporateHandledHint' : 'corporateHint',
        ),
        style: TextStyles.body13Grey,
      ),
      if (review && !widget.readOnly) ...[
        const SizedBox(height: 12),
        Text(
          L10n.t(
            widget.stock.hasTradeConflict
                ? 'syncTradeConflict'
                : widget.sourceConflict
                ? 'corporateSourceConflict'
                : 'corporateReview',
          ),
          style: TextStyles.body13.copyWith(color: AppColors.warningText),
        ),
      ],
      const SizedBox(height: 8),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: () async {
            try {
              if (!await launchUrl(
                Uri.parse(event.sourceUrl),
                mode: LaunchMode.externalApplication,
              )) {
                throw StateError('Source unavailable');
              }
            } catch (error) {
              if (context.mounted) CenterToast.failure(context, error);
            }
          },
          icon: const Icon(Icons.open_in_new, size: 16),
          label: Text(L10n.t('analysisViewSource')),
        ),
      ),
    ];
    if (!widget.readOnly) {
      fields.add(
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          children: [
            if (due && !widget.stock.hasTradeConflict)
              TextButton(
                onPressed: () => setState(() => _handled = !_handled),
                child: Text(
                  L10n.t(_handled ? 'corporateApply' : 'corporateHandled'),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(L10n.t('corporateLater')),
            ),
          ],
        ),
      );
    }
    if (widget.recordedAt != null) {
      fields.add(
        Text(
          AppDateTime.timestamp(widget.recordedAt!),
          textAlign: TextAlign.center,
          style: TextStyles.caption,
        ),
      );
    }
    return AppSheetForm(
      title: L10n.t('corporateActions'),
      fields: fields,
      confirmText: L10n.t(
        widget.readOnly
            ? 'btnClose'
            : _handled
            ? 'corporateHandled'
            : 'corporateApply',
      ),
      confirmEnabled:
          widget.readOnly ||
          (due && !widget.stock.hasTradeConflict && (_handled || !review)),
      onConfirm: () async {
        if (widget.readOnly) {
          Navigator.pop(context);
          return;
        }
        try {
          await widget.onResolve(!_handled);
        } catch (error) {
          if (error is PositionChangedException && context.mounted) {
            CenterToast.error(context, L10n.t('positionAdjustmentStale'));
            return;
          }
          rethrow;
        }
        if (context.mounted) {
          CenterToast.saved(context, message: L10n.t('operationCompleted'));
          Navigator.pop(context);
        }
      },
    );
  }

  Widget _row(String label, String value, {bool sensitive = false}) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: Text(label, style: TextStyles.body13Grey)),
      const SizedBox(width: 12),
      Expanded(
        child: sensitive
            ? SensitiveText(
                value,
                textAlign: TextAlign.end,
                style: TextStyles.body13,
              )
            : Text(value, textAlign: TextAlign.end, style: TextStyles.body13),
      ),
    ],
  );
}
