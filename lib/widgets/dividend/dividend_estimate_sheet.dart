import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/dividend_announcement.dart';
import '../../l10n/l10n.dart';
import '../../config/app_config.dart';
import '../../utils/currency_util.dart';
import '../../utils/center_toast.dart';
import '../../utils/dividend_analysis.dart';
import '../common/form_sheet.dart';
import '../common/app_number_field.dart';
import '../common/detail_panel.dart';
import 'dividend_amount_comparison.dart';

class DividendEstimateSheet extends StatefulWidget {
  final DividendAnnouncement row;
  final String stockCurrency;
  final double? referenceShares;
  final DividendEstimateOverride? initial;
  final Future<void> Function(DividendEstimateOverride) onSave;
  const DividendEstimateSheet({
    super.key,
    required this.row,
    required this.stockCurrency,
    required this.referenceShares,
    required this.initial,
    required this.onSave,
  });
  @override
  State<DividendEstimateSheet> createState() => _DividendEstimateSheetState();
}

class _DividendEstimateSheetState extends State<DividendEstimateSheet> {
  bool _restored = false;
  String? _saveError;
  late final source = DividendProjection(widget.row, null);
  late final sourceCurrency = widget.row.currency ?? widget.stockCurrency;
  late String currency = widget.initial?.currency ?? sourceCurrency;
  static String input(double? value) =>
      value == null ? '' : CurrencyUtil.formatInput(value);
  late final amount = TextEditingController(
    text: input(widget.initial?.amount ?? source.registerAmount),
  );
  late final shares = TextEditingController(
    text: input(widget.initial?.shares ?? widget.referenceShares),
  );
  late final initialTax = widget.initial?.taxRate == null
      ? ''
      : Decimal.parse(widget.initial!.taxRate.toString()).shift(2).toString();
  late final tax = TextEditingController(text: initialTax);
  @override
  void initState() {
    super.initState();
    for (final field in [amount, shares, tax]) {
      field.addListener(_changed);
    }
  }

  void _fillAmount(DividendComponent component) {
    final text = input(component.amount);
    setState(() {
      _restored = false;
      currency = component.currency;
      amount.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    });
  }

  void _changed() => setState(() => _saveError = null);
  @override
  void dispose() {
    amount.dispose();
    shares.dispose();
    tax.dispose();
    super.dispose();
  }

  // 保存和登记复用同一数值类型，避免超长输入在转为 double 时被静默舍入。
  double? _parse(String text, {int shift = 0}) {
    if (text.isEmpty) return null;
    final decimal = Decimal.tryParse(text)?.shift(shift);
    final value = decimal?.toDouble();
    if (value == null ||
        !value.isFinite ||
        Decimal.parse(value.toString()) != decimal) {
      return null;
    }
    return value;
  }

  @override
  Widget build(BuildContext context) {
    final initial = widget.initial;
    final price = _parse(amount.text);
    final q = _parse(shares.text);
    final rate = _parse(tax.text, shift: -2);
    final badAmount = amount.text.isNotEmpty && (price == null || price <= 0);
    final badShares = shares.text.isNotEmpty && (q == null || q < 0);
    final badRate =
        tax.text.isNotEmpty && (rate == null || rate < 0 || rate > 1);
    // 未修改的回填值保持自动更新；已保存的校正不因来源后来恰好相同而丢失。
    final manual =
        price != null &&
        (price != source.registerAmount ||
            currency != sourceCurrency ||
            (price == initial?.amount && !_restored));
    final value = DividendEstimateOverride(
      amount: manual ? price : null,
      currency: manual ? currency : null,
      shares: q == widget.referenceShares && initial?.shares == null ? null : q,
      taxRate: rate,
    );
    final changed =
        value.amount != initial?.amount ||
        value.currency != initial?.currency ||
        value.shares != initial?.shares ||
        value.taxRate != initial?.taxRate;
    final error = badAmount
        ? 'dividendInvalidAmount'
        : badShares
        ? 'toastInvalidShares'
        : badRate
        ? 'toastInvalidRate'
        : null;
    return AppSheetForm(
      title: L10n.t('analysisAdjust'),
      confirmText: AppConfig.btnSave,
      confirmEnabled: error == null && changed && value.isValid,
      errorText: error == null ? _saveError : L10n.t(error),
      fields: [
        if (widget.row.hasMultipleAmounts) ...[
          DividendAmountComparison(
            components: widget.row.components,
            showSourceLabel: true,
            selected: price == null
                ? null
                : (amount: price, currency: currency),
            onSelect: _fillAmount,
          ),
          const SizedBox(height: AppFormSpacing.inputField),
        ],
        AppNumberField(
          key: const ValueKey('estimate-amount'),
          controller: amount,
          hintText: source.approximate
              ? source.perShareText(exact: true)!
              : L10n.t('dividendAmountHint'),
          label: "${L10n.t('dividendAmountLabel')} ($currency)",
        ),
        const SizedBox(height: AppFormSpacing.inputField),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton.icon(
            onPressed: !manual && !badAmount && price == source.registerAmount
                ? null
                : () {
                    setState(() {
                      _restored = true;
                      currency = sourceCurrency;
                      amount.text = input(source.registerAmount);
                    });
                  },
            icon: const Icon(Icons.restore, size: 16),
            label: Text(
              L10n.t('analysisRestoreSource'),
              textAlign: TextAlign.end,
            ),
          ),
        ),
        AppNumberField(
          key: const ValueKey('estimate-shares'),
          controller: shares,
          hintText: input(widget.referenceShares).isEmpty
              ? L10n.t('analysisEstimatedShares')
              : input(widget.referenceShares),
          label: L10n.t('analysisEstimatedShares'),
        ),
        const SizedBox(height: AppFormSpacing.inputField),
        AppNumberField(
          key: const ValueKey('estimate-tax'),
          controller: tax,
          hintText: '0–100',
          label: '${L10n.t('dividendTaxRateLabel')} (%)',
        ),
        const SizedBox(height: AppFormSpacing.inputField),
        DetailNote(L10n.t('analysisEstimateHelp')),
      ],
      onConfirm: () async {
        try {
          await widget.onSave(value);
        } catch (error) {
          if (context.mounted) CenterToast.failure(context, error);
          if (mounted) setState(() => _saveError = L10n.t('assetSaveFailed'));
        }
      },
    );
  }
}
