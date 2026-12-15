import '../common/demo_scope.dart';
import 'company_action_notice.dart';
export 'company_action_notice.dart'
    show corporateActionLabel, corporateActionRatio, CorporateActionNotice;
import '../common/company_action_form.dart';
import '../common/detail_panel.dart';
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
      CompanyActionPanel(
        children: [
          DetailAmount(
            corporateActionLabel(event),
            corporateActionRatio(event),
            color: due ? AppColors.warningText : AppColors.accent,
            sensitive: false,
          ),
          const AppDivider(height: 1),
          _row(L10n.t('corporateEffectiveDate'), AppDateTime.date(event.date)),
          _row(L10n.t('analysisSource'), event.source),
          Text(
            L10n.t(
              widget.readOnly
                  ? (widget.handled ? 'corporateHandled' : 'operationCompleted')
                  : due
                  ? 'corporateDue'
                  : 'corporateUpcoming',
            ),
            style: TextStyles.caption,
          ),
        ],
      ),
      const SizedBox(height: AppLayout.sectionGap),
      if (!widget.readOnly && !_handled && !review) ...[
        DetailPanel(
          children: [
            _row(
              L10n.t('recordsDivShares'),
              '${CurrencyUtil.formatRate(widget.stock.shares)} → ${CurrencyUtil.formatRate(after)}',
              sensitive: true,
            ),
            _row(
              L10n.t('positionTotalCost'),
              CurrencyUtil.formatMoney(stats.netCost, widget.stock.currency),
              sensitive: true,
            ),
          ],
        ),
        const SizedBox(height: AppLayout.sectionGap),
      ],
      DetailNote(
        L10n.t(
          _handled || widget.handled ? 'corporateHandledHint' : 'corporateHint',
        ),
      ),
      if (review && !widget.readOnly) ...[
        const SizedBox(height: AppLayout.sectionGap),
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
      if (DemoScope.read(context) == null)
        Align(
          alignment: AlignmentDirectional.centerEnd,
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
    return CompanyActionForm(
      stock: widget.stock,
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

  Widget _row(String label, String value, {bool sensitive = false}) =>
      CompanyActionRow(label, value, sensitive: sensitive);
}
