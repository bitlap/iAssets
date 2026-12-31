import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../utils/income_review.dart';
import '../common/action_sheet.dart';
import '../common/detail_list_sheet.dart';
import '../common/empty_state_widget.dart';
import 'income_filters.dart';

export '../../utils/income_review.dart' show IncomeRange;
export 'income_filters.dart' show IncomeSource, IncomeRangeLabel;

typedef IncomeReviewItem = ({
  DateTime? date,
  IncomeSource source,
  WidgetBuilder row,
  Future<void> Function() open,
});

Future<void> showIncomeReview(
  BuildContext context,
  List<IncomeReviewItem> Function() items,
  DateTime today,
) => showAppBottomSheet<void>(
  context: context,
  builder: (_) => _ReviewSheet(items, today),
);

class _ReviewSheet extends StatefulWidget {
  final List<IncomeReviewItem> Function() items;
  final DateTime today;
  const _ReviewSheet(this.items, this.today);

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  IncomeSource source = IncomeSource.all;
  IncomeRange range = IncomeRange.initial;
  bool undated = false;

  Future<void> _open(IncomeReviewItem item) async {
    await item.open();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items();
    final hasUndated = items.any((item) => item.date == null);
    final showUndated = undated && hasUndated;
    final rows = items
        .where(
          (item) =>
              (source == IncomeSource.all || source == item.source) &&
              (showUndated
                  ? item.date == null
                  : range.includesPast(item.date, widget.today)),
        )
        .toList();
    return DetailListSheet(
      title: L10n.t('incomeReviewTitle'),
      // 日期和收益菜单行已自带上下留白，与日历上方的筛选栏一致。
      headerGap: 0,
      header: IncomeRangeFilters(
        key: const ValueKey('income-review-range'),
        today: widget.today,
        range: range,
        onChanged: (value) => setState(() {
          range = value;
          undated = false;
        }),
        undated: showUndated,
        onUndated: hasUndated && source != IncomeSource.interest
            ? () => setState(() => undated = true)
            : null,
        showPeriod: !showUndated,
        past: true,
        source: source,
        onSourceChanged: (value) => setState(() {
          source = value;
          if (value == IncomeSource.interest) undated = false;
        }),
      ),
      note: L10n.t(
        showUndated ? 'incomeReviewUndatedHint' : 'incomeReviewHint',
      ),
      empty: EmptyStateWidget(
        icon: Icons.fact_check_outlined,
        title: L10n.t('incomeReviewEmpty'),
      ),
      listKey: ValueKey((source, range, showUndated)),
      itemCount: rows.length,
      itemBuilder: (context, index) => rows[index].row(context),
      // 打开详情后保留待核对弹窗，便于返回后继续点开其他记录。
      onItemTap: (index) => _open(rows[index]),
    );
  }
}
