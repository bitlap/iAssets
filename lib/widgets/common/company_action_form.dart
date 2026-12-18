import 'package:flutter/material.dart';
import '../../models/stock_model.dart';
import 'app_ui.dart';
import 'form_sheet.dart';
import 'detail_panel.dart';
import '../stock/stock_entry_header.dart';

/// Split, reverse split and dividend details share one header, form and footer.
class CompanyActionForm extends StatelessWidget {
  final String title, confirmText;
  final StockModel stock;
  final String? currency;
  final Color? currencyColor;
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
    this.currencyColor,
    this.confirmEnabled = true,
  });
  @override
  Widget build(BuildContext context) => AppSheetForm(
    title: title,
    fields: [
      StockEntryHeader(
        stock: stock,
        currency: currency,
        currencyColor: currencyColor,
      ),
      const SizedBox(height: AppLayout.sectionGap),
      ...fields,
    ],
    confirmText: confirmText,
    confirmEnabled: confirmEnabled,
    onConfirm: onConfirm,
  );
}

typedef CompanyActionPanel = DetailPanel;
typedef CompanyActionRow = DetailRow;
