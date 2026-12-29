import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';

import '../../ai/models/model_calls.dart';
import '../../l10n/l10n.dart';
import '../common/app_colors.dart';
import '../common/app_tap_surface.dart';
import '../common/app_ui.dart';
import '../common/detail_panel.dart';

String formatModelCount(
  int value, {
  bool exact = false,
  bool lowerBound = false,
}) {
  if (exact || value < 10000) {
    return NumberFormat.decimalPattern(L10n.intlLocale).format(value);
  }
  const units = ['K', 'M', 'B', 'T'];
  var scale = 1000;
  for (final unit in units) {
    // Avoid overflowing a 64-bit counter. Never round a lower bound up.
    final hundredths =
        value ~/ (scale ~/ 100) +
        (!lowerBound && value % (scale ~/ 100) >= scale ~/ 200 ? 1 : 0);
    if (hundredths < 100000 || unit == units.last) {
      return '${NumberFormat('#,##0.##', L10n.intlLocale).format(hundredths / 100)}$unit';
    }
    scale *= 1000;
  }
  throw StateError('Missing model count unit');
}

class ModelUsagePanel extends StatefulWidget {
  const ModelUsagePanel(this.usage, {super.key});
  final ModelUsage usage;
  @override
  State<ModelUsagePanel> createState() => _ModelUsagePanelState();
}

class _ModelUsagePanelState extends State<ModelUsagePanel> {
  bool exact = false;

  @override
  Widget build(BuildContext context) {
    final usage = widget.usage;
    final today = usage.todayTokens, total = usage.totalTokens;
    final compact = [
      usage.today,
      usage.total,
      today.input,
      today.output,
      total.input,
      total.output,
    ].any((n) => n >= 10000);
    final expanded = compact && exact;
    String count(int value) => formatModelCount(value, exact: expanded);
    String tokens(int value, int reported, int calls) {
      if (calls == 0) return count(0);
      if (reported == 0) return '—';
      final partial = reported < calls;
      return '${partial ? "≥ " : ""}${formatModelCount(value, exact: expanded, lowerBound: partial)}';
    }

    final periods = [L10n.t('profitRangeToday'), L10n.t('callstotal')];
    final rows = [
      [L10n.t('modelCalls'), count(usage.today), count(usage.total)],
      [
        L10n.t('modelInputTokens'),
        tokens(today.input, today.reported, usage.today),
        tokens(total.input, total.reported, usage.total),
      ],
      [
        L10n.t('modelOutputTokens'),
        tokens(today.output, today.reported, usage.today),
        tokens(total.output, total.reported, usage.total),
      ],
    ];
    Widget cell(String text, {bool label = false, bool header = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppLayout.listItemGap),
          child: Text(
            text,
            textAlign: label ? TextAlign.start : TextAlign.end,
            style: label || header
                ? TextStyles.body13Grey
                : TextStyles.bodyMedium,
          ),
        );
    final arrow = Align(
      alignment: AlignmentDirectional.centerStart,
      child: Icon(
        expanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
        size: 20,
        color: AppColors.accent,
      ),
    );
    final content = expanded
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, title) in periods.indexed) ...[
                if (i > 0) const AppDivider(height: 1),
                Row(
                  children: [
                    Expanded(child: Text(title, style: TextStyles.bodyMedium)),
                    if (i == 0) arrow,
                  ],
                ),
                for (final row in rows)
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: AppLayout.sectionGap,
                    children: [cell(row.first, label: true), cell(row[i + 1])],
                  ),
              ],
            ],
          )
        : Table(
            columnWidths: const {0: FlexColumnWidth(1.2)},
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              TableRow(
                children: [
                  if (compact) arrow else const SizedBox.shrink(),
                  for (final title in periods) cell(title, header: true),
                ],
              ),
              for (final row in rows)
                TableRow(
                  children: [
                    for (final (i, value) in row.indexed)
                      cell(value, label: i == 0),
                  ],
                ),
            ],
          );
    return DetailPanel(
      children: [
        if (compact)
          Semantics(
            expanded: expanded,
            child: AppTapSurface(
              onTap: () => setState(() => exact = !exact),
              child: content,
            ),
          )
        else
          content,
      ],
    );
  }
}
