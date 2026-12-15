import 'package:flutter/material.dart';
import '../../models/dividend_announcement.dart';
import '../../l10n/l10n.dart';
import '../../config/app_config.dart';
import '../../utils/currency_util.dart';
import '../../utils/center_toast.dart';
import '../common/form_sheet.dart';
import '../common/app_number_field.dart';
import '../common/app_ui.dart';
import '../common/detail_panel.dart';

class DividendEstimateSheet extends StatefulWidget {
  final DividendEstimateOverride? initial;
  final Future<void> Function(DividendEstimateOverride) onSave;
  const DividendEstimateSheet({
    super.key,
    required this.initial,
    required this.onSave,
  });
  @override
  State<DividendEstimateSheet> createState() => _DividendEstimateSheetState();
}

class _DividendEstimateSheetState extends State<DividendEstimateSheet> {
  String? _saveError;
  late final shares = TextEditingController(
    text: widget.initial == null
        ? ''
        : CurrencyUtil.formatInput(widget.initial!.shares),
  );
  late final tax = TextEditingController(
    text: widget.initial == null
        ? ''
        : CurrencyUtil.formatInput(widget.initial!.taxRate * 100),
  );
  @override
  void initState() {
    super.initState();
    shares.addListener(_changed);
    tax.addListener(_changed);
  }

  void _changed() => setState(() {});
  @override
  void dispose() {
    shares.dispose();
    tax.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = CurrencyUtil.parseInput(shares.text),
        t = CurrencyUtil.parseInput(tax.text);
    final valid =
        q != null &&
        q >= 0 &&
        t != null &&
        t >= 0 &&
        t <= 100 &&
        (q != widget.initial?.shares || t / 100 != widget.initial?.taxRate);
    return AppSheetForm(
      title: L10n.t('analysisAdjust'),
      confirmText: AppConfig.btnSave,
      confirmEnabled: valid,
      errorText: _saveError,
      fields: [
        AppNumberField(
          controller: shares,
          hintText: L10n.t('analysisEstimatedShares'),
          label: L10n.t('analysisEstimatedShares'),
        ),
        const SizedBox(height: AppFormSpacing.field),
        AppNumberField(
          controller: tax,
          hintText: '0–100',
          label: '${L10n.t('dividendTaxRateLabel')} (%)',
        ),
        const SizedBox(height: AppLayout.sectionGap),
        DetailNote(L10n.t('analysisEstimateHelp')),
      ],
      onConfirm: () async {
        try {
          await widget.onSave(
            DividendEstimateOverride(shares: q!, taxRate: t! / 100),
          );
        } catch (error) {
          if (context.mounted) CenterToast.failure(context, error);
          if (mounted) setState(() => _saveError = L10n.t('assetSaveFailed'));
        }
      },
    );
  }
}
