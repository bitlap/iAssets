import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../common/app_filter_dropdown.dart';
import '../common/app_ui.dart';

enum IncomeSource {
  all('incomeAll'),
  dividend('incomeDividends'),
  interest('incomeTermInterest');

  const IncomeSource(this.key);
  final String key;
  String get label => L10n.t(key);
}

/// 年度统计和待核对收入共用。时间和收入类型等宽并排，长译文或大字放不下时整行排列。
class IncomeFilters extends StatelessWidget {
  final Widget timeField;
  final String timeLabel;
  final Key sourceKey;
  final IncomeSource source;
  final ValueChanged<IncomeSource> onSourceChanged;
  final ({String label, Widget field})? scope;

  const IncomeFilters({
    super.key,
    required this.timeField,
    required this.timeLabel,
    required this.sourceKey,
    required this.source,
    required this.onSourceChanged,
    this.scope,
  });

  @override
  Widget build(BuildContext context) {
    final fields = [
      timeField,
      AppFilterDropdown<IncomeSource>(
        key: sourceKey,
        wrapSelectedLabel: true,
        value: source,
        items: [
          for (final item in IncomeSource.values)
            DropdownMenuItem(value: item, child: Text(item.label)),
        ],
        onChanged: (value) {
          if (value != null) onSourceChanged(value);
        },
      ),
      ?scope?.field,
    ];
    return LayoutBuilder(
      builder: (context, box) {
        const gap = AppLayout.sectionGap;
        final width =
            (box.maxWidth - gap * (fields.length - 1)) / fields.length;
        final labels = [timeLabel, source.label, ?scope?.label];
        final style = Theme.of(
          context,
        ).textTheme.bodyMedium!.merge(TextStyles.body13);
        // 为下拉箭头及输入框左右内边距预留空间。
        final fits = labels.every(
          (label) =>
              TextPainter.computeWidth(
                    text: TextSpan(text: label, style: style),
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context),
                    locale: Localizations.maybeLocaleOf(context),
                  ) +
                  54 <=
              width,
        );
        if (!fits) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            spacing: gap,
            children: fields,
          );
        }
        return Row(
          spacing: gap,
          children: [for (final field in fields) Expanded(child: field)],
        );
      },
    );
  }
}
