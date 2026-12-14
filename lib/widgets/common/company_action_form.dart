import 'package:flutter/material.dart';
import '../../models/stock_model.dart';
import 'app_colors.dart';
import 'app_ui.dart';
import 'form_sheet.dart';
import 'sensitive_text.dart';
import '../stock/stock_entry_header.dart';

/// Split, reverse split and dividend details share one header, form and footer.
class CompanyActionForm extends StatelessWidget {
  final String title, confirmText;
  final StockModel stock;
  final String? currency;
  final List<Widget> fields;
  final Future<void> Function() onConfirm;
  final bool confirmEnabled;
  const CompanyActionForm({
    super.key,
    required this.title,
    required this.stock,
    required this.fields,
    required this.confirmText,
    required this.onConfirm,
    this.currency,
    this.confirmEnabled = true,
  });
  @override
  Widget build(BuildContext context) => AppSheetForm(
    title: title,
    fields: [
      StockEntryHeader(stock: stock, currency: currency),
      const SizedBox(height: AppFormSpacing.field),
      ...fields,
    ],
    confirmText: confirmText,
    confirmEnabled: confirmEnabled,
    onConfirm: onConfirm,
  );
}

class CompanyActionPanel extends StatelessWidget {
  final List<Widget> children;
  const CompanyActionPanel({super.key, required this.children});
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(AppFormSpacing.field),
    decoration: BoxDecoration(
      color: AppColors.surfaceMuted,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: children,
    ),
  );
}

class CompanyActionRow extends StatelessWidget {
  final String label, value;
  final bool sensitive;
  final Color? color;
  const CompanyActionRow(
    this.label,
    this.value, {
    super.key,
    this.sensitive = false,
    this.color,
  });
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: Text(label, style: TextStyles.body13Grey)),
      const SizedBox(width: 12),
      Expanded(
        child: sensitive
            ? SensitiveText(
                value,
                textAlign: TextAlign.end,
                style: TextStyles.body13.copyWith(color: color),
              )
            : Text(
                value,
                textAlign: TextAlign.end,
                style: TextStyles.body13.copyWith(color: color),
              ),
      ),
    ],
  );
}
