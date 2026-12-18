import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../utils/income_review.dart';
import '../common/action_sheet.dart';
import '../common/detail_list_sheet.dart';
import '../common/empty_state_widget.dart';
import 'income_filters.dart';

export '../../utils/income_review.dart' show IncomeRange;
export 'income_filters.dart' show IncomeSource, IncomeRangeLabel;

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
  IncomeRange range = IncomeRange.initial;

  @override
  Widget build(BuildContext context) {
    final rows = widget.items
        .where(
          (item) =>
              (source == IncomeSource.all || source == item.source) &&
              range.includesPast(item.date, widget.today),
        )
        .toList();
    return DetailListSheet(
      title: L10n.t('incomeReviewTitle'),
      // 日期和收入菜单行已自带上下留白，与日历上方的筛选栏一致。
      headerGap: 0,
      header: IncomeRangeFilters(
        key: const ValueKey('income-review-range'),
        today: widget.today,
        range: range,
        onChanged: (value) => setState(() => range = value),
        past: true,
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
