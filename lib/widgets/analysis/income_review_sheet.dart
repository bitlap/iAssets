import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../l10n/l10n.dart';
import '../common/action_sheet.dart';
import '../common/app_filter_dropdown.dart';
import '../common/detail_list_sheet.dart';
import '../common/empty_state_widget.dart';
import 'income_filters.dart';

export 'income_filters.dart' show IncomeSource;

enum IncomeReviewRange {
  days30(30),
  days180(180),
  days365(365);

  const IncomeReviewRange(this.days);
  final int days;

  String get label => L10n.t(
    'incomeReviewDays',
  ).replaceAll('{days}', NumberFormat('0', L10n.intlLocale).format(days));

  // 派息日和到期日是自然日，跨夏令时也不要按 24 小时折算。
  bool includes(DateTime date, DateTime today) {
    final day = DateUtils.dateOnly(date);
    return day.isBefore(today) &&
        !day.isBefore(DateUtils.addDaysToDate(today, -days));
  }
}

typedef IncomeReviewItem = ({
  DateTime date,
  IncomeSource source,
  WidgetBuilder row,
  VoidCallback open,
});

Future<void> showIncomeReview(
  BuildContext context,
  List<IncomeReviewItem> items,
  DateTime today,
) async {
  final selected = await showAppBottomSheet<IncomeReviewItem>(
    context: context,
    builder: (_) => _ReviewSheet(items, today),
  );
  if (context.mounted) selected?.open();
}

class _ReviewSheet extends StatefulWidget {
  final List<IncomeReviewItem> items;
  final DateTime today;
  const _ReviewSheet(this.items, this.today);

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  IncomeSource source = IncomeSource.all;
  IncomeReviewRange range = IncomeReviewRange.days30;

  @override
  Widget build(BuildContext context) {
    final rows = widget.items
        .where(
          (item) =>
              (source == IncomeSource.all || source == item.source) &&
              range.includes(item.date, widget.today),
        )
        .toList();
    return DetailListSheet(
      title: L10n.t('incomeReviewTitle'),
      header: IncomeFilters(
        timeLabel: range.label,
        timeField: AppFilterDropdown<IncomeReviewRange>(
          key: const ValueKey('income-review-range'),
          value: range,
          wrapSelectedLabel: true,
          items: [
            for (final option in IncomeReviewRange.values)
              DropdownMenuItem(value: option, child: Text(option.label)),
          ],
          onChanged: (value) {
            if (value != null) setState(() => range = value);
          },
        ),
        sourceKey: const ValueKey('income-review-source'),
        source: source,
        onSourceChanged: (value) => setState(() => source = value),
      ),
      note: L10n.t('incomeReviewHint'),
      empty: EmptyStateWidget(
        icon: Icons.event_available_outlined,
        title: L10n.t('incomeReviewEmpty'),
      ),
      listKey: ValueKey((source, range)),
      itemCount: rows.length,
      itemBuilder: (context, index) => rows[index].row(context),
      onItemTap: (index) => Navigator.pop(context, rows[index]),
    );
  }
}
